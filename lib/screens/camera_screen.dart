import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/doc_repository.dart';
import '../data/doc_repository_provider.dart';
import '../flow.dart';
import '../polaroid/polaroid_editor_screen.dart';
import '../scanner/quad.dart';
import '../scanner/raster.dart';
import '../theme.dart';
import 'document_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.doc});

  /// When set, scanned pages are appended to this document.
  final ScanDoc? doc;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

enum _CameraMenuAction { autoCapture, batchCapture }

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _c;
  CameraDescription? _desc;
  String? _error;

  late final ScanDoc _doc =
      widget.doc ?? DocRepositoryProvider.instance.create();
  int _added = 0;

  List<double>? _quad; // smoothed, normalised, portrait space
  int _stable = 0;
  int _misses = 0;
  int _frame = 0;
  bool _analysing = false;
  bool _shooting = false;
  bool _torch = false;
  bool _polaroidMode = false;
  bool _autoCapture = false;
  bool _autoCaptureConsumed = false;
  bool _batchCapture = false;
  bool _processingBatch = false;
  DateTime? _stableSince;
  Offset? _focusPoint;
  final List<String> _batchPhotos = [];
  final Set<String> _ownedBatchPhotos = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    unawaited(_discardBatchPhotos());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (state == AppLifecycleState.inactive) {
      if (c != null) {
        _c = null;
        c.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed &&
        _c == null &&
        _error == null) {
      _init();
    }
  }

  Future<void> _init() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => _error = 'No camera found on this device.');
        return;
      }
      final cam = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      _desc = cam;
      final c = CameraController(
        cam,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      await c.initialize();
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
      await c.setFlashMode(FlashMode.off);
      if (!mounted) {
        await c.dispose();
        return;
      }
      _c = c;
      _torch = false;
      await c.startImageStream(_onFrame);
      setState(() {});
    } on CameraException catch (e) {
      if (mounted) {
        setState(
          () => _error = e.code.contains('Access')
              ? 'Camera permission denied. Enable it in system settings.'
              : 'Camera error: ${e.description ?? e.code}',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Camera error: $e');
    }
  }

  // ---- live edge detection --------------------------------------------------

  void _onFrame(CameraImage im) {
    if (_analysing || _shooting || _polaroidMode) return;
    if (++_frame % 4 != 0) return;
    _analysing = true;
    try {
      final g = _lumaGrid(im);
      final detected = detectQuad(g);
      if (!mounted) return;
      var shouldAutoCapture = false;
      setState(() {
        _track(detected);
        shouldAutoCapture = _autoCaptureReady;
      });
      if (shouldAutoCapture) unawaited(_shoot());
    } catch (_) {
      // a bad frame is not worth surfacing
    } finally {
      _analysing = false;
    }
  }

  /// Samples the frame down to ~160 px wide luma and rotates it to portrait.
  GrayImg _lumaGrid(CameraImage im) {
    final plane = im.planes[0];
    final step = math.max(1, im.width ~/ 160);
    final gw = im.width ~/ step, gh = im.height ~/ step;
    final out = Uint8List(gw * gh);
    final bytes = plane.bytes, stride = plane.bytesPerRow;
    if (Platform.isIOS) {
      // BGRA8888
      for (var y = 0; y < gh; y++) {
        final row = y * step * stride;
        for (var x = 0; x < gw; x++) {
          final i = row + x * step * 4;
          out[y * gw + x] = (bytes[i] + 2 * bytes[i + 1] + bytes[i + 2]) >> 2;
        }
      }
    } else {
      // YUV420: plane 0 is luma
      for (var y = 0; y < gh; y++) {
        final row = y * step * stride;
        for (var x = 0; x < gw; x++) {
          out[y * gw + x] = bytes[row + x * step];
        }
      }
    }
    return rotateGray(out, gw, gh, _desc?.sensorOrientation ?? 90);
  }

  void _track(List<double>? d) {
    if (d == null) {
      if (++_misses > 3) {
        _quad = null;
        _stable = 0;
        _stableSince = null;
        _autoCaptureConsumed = false;
      }
      return;
    }
    _misses = 0;
    final q = _quad;
    if (q == null) {
      _quad = d;
      _stable = 0;
      _stableSince = null;
      return;
    }
    var delta = 0.0;
    for (var i = 0; i < 8; i++) {
      delta = math.max(delta, (q[i] - d[i]).abs());
    }
    if (delta > 0.12) {
      _quad = d;
      _stable = 0;
      _stableSince = null;
      _autoCaptureConsumed = false;
    } else {
      _quad = [for (var i = 0; i < 8; i++) q[i] * 0.55 + d[i] * 0.45];
      if (delta < 0.02) {
        _stable++;
        if (_stable >= 4) _stableSince ??= DateTime.now();
      } else {
        _stable = 0;
        _stableSince = null;
      }
    }
  }

  bool get _autoCaptureReady {
    final since = _stableSince;
    return _autoCapture &&
        !_autoCaptureConsumed &&
        !_polaroidMode &&
        _misses == 0 &&
        since != null &&
        DateTime.now().difference(since) >= const Duration(seconds: 1);
  }

  // ---- capture --------------------------------------------------------------

  Future<void> _shoot() async {
    final c = _c;
    if (c == null || _shooting) return;
    setState(() => _shooting = true);
    String? capturedPath;
    var keepForBatch = false;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final file = await c.takePicture();
      capturedPath = file.path;
      if (!mounted) return;
      if (_batchCapture && !_polaroidMode) {
        setState(() {
          _batchPhotos.add(file.path);
          _ownedBatchPhotos.add(file.path);
        });
        keepForBatch = true;
      } else if (_polaroidMode) {
        await PolaroidEditorScreen.open(context, sourcePath: file.path);
      } else {
        if (await ScanFlow.editAndAdd(context, _doc, file.path)) {
          if (mounted) setState(() => _added++);
        }
      }
    } catch (e) {
      if (mounted) ScanFlow.toast(context, 'Capture failed: $e');
    } finally {
      if (capturedPath != null && !keepForBatch) {
        final file = File(capturedPath);
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException catch (error) {
          if (mounted) {
            ScanFlow.toast(context, 'Could not clean up capture: $error');
          }
        }
      }
      if (mounted && _c != null) {
        try {
          await _c!.startImageStream(_onFrame);
        } catch (_) {}
        setState(() {
          _shooting = false;
          _quad = null;
          _stable = 0;
          _stableSince = null;
          if (_autoCapture) _autoCaptureConsumed = true;
        });
      }
    }
  }

  Future<void> _toggleTorch() async {
    final c = _c;
    if (c == null) return;
    _torch = !_torch;
    await c.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
    if (mounted) setState(() {});
  }

  Future<void> _gallery() async {
    final c = _c;
    if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    if (!mounted) return;
    try {
      if (_batchCapture && !_polaroidMode) {
        final picked = await ImagePicker().pickMultiImage();
        if (mounted && picked.isNotEmpty) {
          setState(
              () => _batchPhotos.addAll(picked.map((photo) => photo.path)));
        }
      } else if (_polaroidMode) {
        final picked =
            await ImagePicker().pickImage(source: ImageSource.gallery);
        if (picked != null && mounted) {
          await PolaroidEditorScreen.open(context, sourcePath: picked.path);
        }
      } else {
        final before = _doc.pages.length;
        await ScanFlow.importImages(context, doc: _doc);
        if (mounted) setState(() => _added += _doc.pages.length - before);
      }
    } catch (error) {
      if (mounted) ScanFlow.toast(context, 'Could not open gallery: $error');
    } finally {
      if (mounted && _c != null) {
        try {
          await _c!.startImageStream(_onFrame);
        } catch (_) {}
      }
    }
  }

  Future<void> _done() async {
    if (_processingBatch) return;
    if (_batchPhotos.isNotEmpty) {
      final photos = List<String>.of(_batchPhotos);
      setState(() {
        _batchPhotos.clear();
        _processingBatch = true;
      });
      for (final path in photos) {
        try {
          if (!mounted) continue;
          final added = await ScanFlow.editAndAdd(context, _doc, path);
          if (mounted && added) setState(() => _added++);
        } catch (error) {
          if (mounted) ScanFlow.toast(context, 'Could not edit photo: $error');
        } finally {
          if (_ownedBatchPhotos.remove(path)) {
            final file = File(path);
            try {
              if (await file.exists()) await file.delete();
            } on FileSystemException catch (error) {
              if (mounted) {
                ScanFlow.toast(context, 'Could not clean up capture: $error');
              }
            }
          }
        }
      }
      if (mounted) setState(() => _processingBatch = false);
    }
    if (!mounted) return;
    if (_added == 0) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => DocumentScreen(doc: _doc)),
    );
  }

  Future<void> _focusAt(Offset position, Size size) async {
    final controller = _c;
    if (controller == null || size.isEmpty) return;
    final point = Offset(
      (position.dx / size.width).clamp(0.0, 1.0),
      (position.dy / size.height).clamp(0.0, 1.0),
    );
    try {
      await controller.setFocusMode(FocusMode.auto);
      await controller.setFocusPoint(point);
      await controller.setExposureMode(ExposureMode.auto);
      await controller.setExposurePoint(point);
      if (mounted) setState(() => _focusPoint = point);
    } on CameraException catch (error) {
      if (mounted) {
        ScanFlow.toast(
          context,
          'Could not focus or set exposure at that point: ${error.description ?? error.code}',
        );
      }
    }
  }

  Future<void> _discardBatchPhotos() async {
    for (final path in _ownedBatchPhotos.toList()) {
      _ownedBatchPhotos.remove(path);
      final file = File(path);
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (error) {
        debugPrint('Could not clean up pending capture: $error');
      }
    }
  }

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final locked = _polaroidMode || (_quad != null && _stable >= 4);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _done,
                    icon: const Icon(Icons.close_rounded, size: 26),
                  ),
                  const Spacer(),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      foregroundColor:
                          WidgetStateProperty.resolveWith<Color?>((states) {
                        if (states.contains(WidgetState.selected)) {
                          return Colors.white;
                        }
                        return Colors.white70;
                      }),
                      backgroundColor:
                          WidgetStateProperty.resolveWith<Color?>((states) {
                        if (states.contains(WidgetState.selected)) {
                          return AppColors.primaryDeep;
                        }
                        return const Color(0x1FFFFFFF);
                      }),
                      side: WidgetStateProperty.all(
                        const BorderSide(color: Colors.white54),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Scan')),
                      ButtonSegment(value: true, label: Text('Polaroid')),
                    ],
                    selected: {_polaroidMode},
                    onSelectionChanged: (selection) => setState(() {
                      _polaroidMode = selection.single;
                      _quad = null;
                      _stable = 0;
                    }),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _toggleTorch,
                    icon: Icon(
                      _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      color: _torch ? AppColors.gold : Colors.white,
                      size: 26,
                    ),
                  ),
                  PopupMenuButton<_CameraMenuAction>(
                    tooltip: 'Capture options',
                    onSelected: (action) => setState(() {
                      if (action == _CameraMenuAction.autoCapture) {
                        _autoCapture = !_autoCapture;
                        _autoCaptureConsumed = false;
                        _stableSince = null;
                      } else if (!_polaroidMode) {
                        _batchCapture = !_batchCapture;
                      }
                    }),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: _CameraMenuAction.autoCapture,
                        child: Text(
                          _autoCapture
                              ? 'Auto-capture: on'
                              : 'Auto-capture: off',
                        ),
                      ),
                      PopupMenuItem(
                        value: _CameraMenuAction.batchCapture,
                        enabled: !_polaroidMode,
                        child: Text(
                          _batchCapture
                              ? 'Batch capture: on'
                              : 'Batch capture: off',
                        ),
                      ),
                    ],
                    icon: Icon(
                      _autoCapture || _batchCapture
                          ? Icons.tune_rounded
                          : Icons.more_vert_rounded,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : (c == null || !c.value.isInitialized)
                        ? const CircularProgressIndicator()
                        : AspectRatio(
                            aspectRatio: 1 / c.value.aspectRatio,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) =>
                                      GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: (details) => unawaited(
                                      _focusAt(
                                        details.localPosition,
                                        Size(
                                          constraints.maxWidth,
                                          constraints.maxHeight,
                                        ),
                                      ),
                                    ),
                                    child: CameraPreview(c),
                                  ),
                                ),
                                IgnorePointer(
                                  child: CustomPaint(
                                    painter: _LiveQuadPainter(_quad, locked),
                                  ),
                                ),
                                if (_focusPoint != null)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: LayoutBuilder(
                                        builder: (context, constraints) =>
                                            Stack(
                                          children: [
                                            Positioned(
                                              left: _focusPoint!.dx *
                                                      constraints.maxWidth -
                                                  18,
                                              top: _focusPoint!.dy *
                                                      constraints.maxHeight -
                                                  18,
                                              child: const Icon(
                                                Icons.center_focus_strong,
                                                color: Colors.white,
                                                size: 36,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 14,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        _polaroidMode
                                            ? 'Photo mode. Tap to capture'
                                            : locked
                                                ? 'Page found. Tap to capture'
                                                : (_quad != null
                                                    ? 'Hold steady…'
                                                    : 'Point at a page, receipt or card'),
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SizedBox(
                    width: 64,
                    child: IconButton(
                      onPressed: _gallery,
                      icon: const Icon(Icons.photo_library_outlined, size: 28),
                    ),
                  ),
                  GestureDetector(
                    onTap: _shoot,
                    child: Container(
                      width: 76,
                      height: 76,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: locked ? AppColors.teal : Colors.white,
                          width: 4,
                        ),
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _shooting
                              ? Colors.grey
                              : (locked ? AppColors.teal : Colors.white),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 76,
                    child: _added + _batchPhotos.length == 0
                        ? null
                        : FilledButton(
                            onPressed: _processingBatch ? null : _done,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.teal,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 12,
                              ),
                            ),
                            child: Text(
                              _batchPhotos.isEmpty
                                  ? 'Done $_added'
                                  : 'Edit ${_batchPhotos.length}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveQuadPainter extends CustomPainter {
  _LiveQuadPainter(this.q, this.locked);
  final List<double>? q;
  final bool locked;

  @override
  void paint(Canvas canvas, Size size) {
    final q = this.q;
    if (q == null) return;
    final path = Path()
      ..moveTo(q[0] * size.width, q[1] * size.height)
      ..lineTo(q[2] * size.width, q[3] * size.height)
      ..lineTo(q[4] * size.width, q[5] * size.height)
      ..lineTo(q[6] * size.width, q[7] * size.height)
      ..close();
    final color = locked ? AppColors.teal : Colors.white;
    canvas.drawPath(path, Paint()..color = color.withAlpha(locked ? 60 : 36));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        Offset(q[i * 2] * size.width, q[i * 2 + 1] * size.height),
        6,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_LiveQuadPainter old) =>
      old.q != q || old.locked != locked;
}
