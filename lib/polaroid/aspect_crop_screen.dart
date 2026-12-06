import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../data/doc_models.dart';
import '../theme.dart';

class AspectCropScreen extends StatefulWidget {
  const AspectCropScreen({
    super.key,
    required this.sourcePath,
    required this.aspectRatio,
    this.title = 'Crop photo',
  }) : assert(aspectRatio > 0);

  final String sourcePath;
  final double aspectRatio;
  final String title;

  @override
  State<AspectCropScreen> createState() => _AspectCropScreenState();
}

class _AspectCropScreenState extends State<AspectCropScreen> {
  final TransformationController _transform = TransformationController();
  final Set<String> _temporaryPaths = {};
  String? _imagePath;
  String? _returnedPath;
  Size? _imageSize;
  Size? _displaySize;
  Size? _viewportSize;
  Rect? _cropWindow;
  String? _transformSignature;
  double _minScale = 1;
  double _maxScale = 6;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_constrainPhotoToFrame);
    unawaited(_prepareImage());
  }

  Future<void> _prepareImage() async {
    try {
      final directory = await getTemporaryDirectory();
      final path = _tempPath(directory.path, 'crop_source');
      final size = await compute(_normalizeImage, [widget.sourcePath, path]);
      if (!mounted) {
        await File(path).delete();
        return;
      }
      _temporaryPaths.add(path);
      setState(() {
        _imagePath = path;
        _imageSize = Size(size[0].toDouble(), size[1].toDouble());
        _busy = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not open this photo: $error';
          _busy = false;
        });
      }
    }
  }

  Future<void> _rotate() async {
    final path = _imagePath;
    if (path == null || _busy) return;
    setState(() => _busy = true);
    try {
      final directory = await getTemporaryDirectory();
      final rotatedPath = _tempPath(directory.path, 'crop_rotated');
      final size = await compute(_rotateImage, [path, rotatedPath]);
      if (!mounted) {
        await File(rotatedPath).delete();
        return;
      }
      _temporaryPaths.add(rotatedPath);
      setState(() {
        _imagePath = rotatedPath;
        _imageSize = Size(size[0].toDouble(), size[1].toDouble());
        _transformSignature = null;
        _busy = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage('Could not rotate this photo: $error');
      }
    }
  }

  void _constrainPhotoToFrame() {
    if (_isConstrainingTransform) return;
    final display = _displaySize;
    final frame = _cropWindow;
    if (display == null || frame == null) return;

    final matrix = _transform.value;
    final imageRect = MatrixUtils.transformRect(
      matrix,
      Offset.zero & display,
    );
    if (imageRect.isEmpty) return;
    final snappedRect = snapImageRectToFrame(imageRect, frame);
    if ((snappedRect.left - imageRect.left).abs() < 0.01 &&
        (snappedRect.top - imageRect.top).abs() < 0.01 &&
        (snappedRect.width - imageRect.width).abs() < 0.01) {
      return;
    }
    final scale =
        matrix.getMaxScaleOnAxis() * (snappedRect.width / imageRect.width);
    _isConstrainingTransform = true;
    try {
      _transform.value = Matrix4.identity()
        ..translateByDouble(snappedRect.left, snappedRect.top, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    } finally {
      _isConstrainingTransform = false;
    }
  }

  bool _isConstrainingTransform = false;

  Future<void> _useCrop() async {
    final path = _imagePath;
    final imageSize = _imageSize;
    final displaySize = _displaySize;
    final window = _cropWindow;
    final viewport = _viewportSize;
    if (path == null ||
        imageSize == null ||
        displaySize == null ||
        window == null ||
        viewport == null ||
        _busy) {
      return;
    }

    final inverse = Matrix4.copy(_transform.value)..invert();
    final start = MatrixUtils.transformPoint(inverse, window.topLeft);
    final end = MatrixUtils.transformPoint(inverse, window.bottomRight);
    final left = start.dx * imageSize.width / displaySize.width;
    final top = start.dy * imageSize.height / displaySize.height;
    final right = end.dx * imageSize.width / displaySize.width;
    final bottom = end.dy * imageSize.height / displaySize.height;
    final cropRect = clampCropRectToImage(
      Rect.fromLTRB(left, top, right, bottom),
      imageSize,
    );
    if (cropRect == null) {
      _showMessage('Move the photo until it fully covers the crop frame.');
      return;
    }

    final x = cropRect.left.floor();
    final y = cropRect.top.floor();
    final width = cropRect.right.ceil() - x;
    final height = cropRect.bottom.ceil() - y;
    if (width < 1 || height < 1) {
      _showMessage('Choose a larger crop area.');
      return;
    }
    setState(() => _busy = true);
    try {
      final directory = await getTemporaryDirectory();
      final output = _tempPath(directory.path, 'crop_output');
      await compute(_cropImage, [path, output, x, y, width, height]);
      if (!mounted) {
        await File(output).delete();
        return;
      }
      _temporaryPaths.add(output);
      _returnedPath = output;
      Navigator.of(context).pop(output);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage('Could not crop this photo: $error');
      }
    }
  }

  String _tempPath(String directory, String prefix) =>
      '$directory${Platform.pathSeparator}${prefix}_${newStableId()}.jpg';

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _transform.removeListener(_constrainPhotoToFrame);
    _transform.dispose();
    unawaited(_cleanupTemporaryFiles());
    super.dispose();
  }

  Future<void> _cleanupTemporaryFiles() async {
    for (final path in _temporaryPaths) {
      if (path == _returnedPath) continue;
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _imagePath;
    final size = _imageSize;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Rotate 90 degrees',
            onPressed: path == null || _busy ? null : _rotate,
            icon: const Icon(Icons.rotate_right_rounded),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center),
            ))
          : _busy || path == null || size == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 6, 20, 12),
                      child: Text(
                        'Pinch to zoom and drag to position the photo. '
                        'It stays aligned with the frame as you move it.',
                        style: TextStyle(color: AppColors.dim),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final viewport = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final display = applyBoxFit(
                            BoxFit.contain,
                            size,
                            viewport,
                          ).destination;
                          final cropWidth = math.min(
                            viewport.width - 32,
                            (viewport.height - 32) * widget.aspectRatio,
                          );
                          final cropHeight = cropWidth / widget.aspectRatio;
                          final window = Rect.fromCenter(
                            center: viewport.center(Offset.zero),
                            width: cropWidth,
                            height: cropHeight,
                          );
                          _displaySize = display;
                          _viewportSize = viewport;
                          _cropWindow = window;
                          _initializeTransform(viewport, display, window);
                          final signature =
                              '${viewport.width}:${viewport.height}:'
                              '${size.width}:${size.height}:$window';
                          _transformSignature = signature;
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              InteractiveViewer(
                                transformationController: _transform,
                                onInteractionUpdate: (_) =>
                                    _constrainPhotoToFrame(),
                                onInteractionEnd: (_) =>
                                    _constrainPhotoToFrame(),
                                interactionEndFrictionCoefficient: 0.000001,
                                minScale: _minScale,
                                maxScale: _maxScale,
                                panEnabled: true,
                                scaleEnabled: true,
                                constrained: false,
                                boundaryMargin: EdgeInsets.all(
                                  viewport.longestSide * 2,
                                ),
                                child: SizedBox(
                                  width: display.width,
                                  height: display.height,
                                  child:
                                      Image.file(File(path), fit: BoxFit.fill),
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _AspectCropPainter(window),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                        child: Row(
                          children: [
                            TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Cancel'),
                            ),
                            const Spacer(),
                            FilledButton.icon(
                              onPressed: _busy ? null : _useCrop,
                              icon: const Icon(Icons.check_rounded),
                              label: const Text('Use photo'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_busy)
                      const LinearProgressIndicator(minHeight: 2)
                    else
                      const SizedBox(height: 2),
                  ],
                ),
    );
  }

  void _initializeTransform(Size viewport, Size display, Rect window) {
    final signature = '${viewport.width}:${viewport.height}:'
        '${_imageSize?.width}:${_imageSize?.height}:$window';
    if (_transformSignature == signature) return;
    final scale = math.max(
      window.width / display.width,
      window.height / display.height,
    );
    _minScale = scale;
    _maxScale = scale * 6;
    final offsetX = viewport.width / 2 - display.width * scale / 2;
    final offsetY = viewport.height / 2 - display.height * scale / 2;
    _transform.value = Matrix4.identity()
      ..translateByDouble(offsetX, offsetY, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    _transformSignature = signature;
  }
}

Rect? clampCropRectToImage(Rect cropRect, Size imageSize) {
  const edgeTolerance = 1.0;
  if (cropRect.left < -edgeTolerance ||
      cropRect.top < -edgeTolerance ||
      cropRect.right > imageSize.width + edgeTolerance ||
      cropRect.bottom > imageSize.height + edgeTolerance) {
    return null;
  }
  return Rect.fromLTRB(
    cropRect.left.clamp(0.0, imageSize.width).toDouble(),
    cropRect.top.clamp(0.0, imageSize.height).toDouble(),
    cropRect.right.clamp(0.0, imageSize.width).toDouble(),
    cropRect.bottom.clamp(0.0, imageSize.height).toDouble(),
  );
}

Rect snapImageRectToFrame(Rect imageRect, Rect frameRect) {
  if (imageRect.isEmpty || frameRect.isEmpty) return imageRect;
  final scale = math.max(
    1.0,
    math.max(
      frameRect.width / imageRect.width,
      frameRect.height / imageRect.height,
    ),
  );
  final width = imageRect.width * scale;
  final height = imageRect.height * scale;
  double snapAxis(
      double start, double extent, double frameStart, double frameExtent) {
    if (start > frameStart) return frameStart;
    if (start + extent < frameStart + frameExtent) {
      return frameStart + frameExtent - extent;
    }
    return start;
  }

  return Rect.fromLTWH(
    snapAxis(imageRect.left, width, frameRect.left, frameRect.width),
    snapAxis(imageRect.top, height, frameRect.top, frameRect.height),
    width,
    height,
  );
}

List<int> _normalizeImage(List<String> args) {
  final decoded = img.decodeImage(File(args[0]).readAsBytesSync());
  if (decoded == null) throw const FormatException('Unsupported image file.');
  final oriented = img.bakeOrientation(decoded);
  File(args[1]).writeAsBytesSync(img.encodeJpg(oriented, quality: 95));
  return [oriented.width, oriented.height];
}

List<int> _rotateImage(List<String> args) {
  final decoded = img.decodeImage(File(args[0]).readAsBytesSync());
  if (decoded == null) throw const FormatException('Unsupported image file.');
  final rotated = img.copyRotate(decoded, angle: 90);
  File(args[1]).writeAsBytesSync(img.encodeJpg(rotated, quality: 95));
  return [rotated.width, rotated.height];
}

String _cropImage(List<Object> args) {
  final decoded = img.decodeImage(File(args[0] as String).readAsBytesSync());
  if (decoded == null) throw const FormatException('Unsupported image file.');
  final cropped = img.copyCrop(
    decoded,
    x: args[2] as int,
    y: args[3] as int,
    width: args[4] as int,
    height: args[5] as int,
  );
  File(args[1] as String).writeAsBytesSync(img.encodeJpg(cropped, quality: 95));
  return args[1] as String;
}

class _AspectCropPainter extends CustomPainter {
  const _AspectCropPainter(this.window);

  final Rect window;

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRect(window),
    );
    canvas.drawPath(outside, Paint()..color = Colors.black.withAlpha(145));
    canvas.drawRect(
      window,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final thirdW = window.width / 3;
    final thirdH = window.height / 3;
    final grid = Paint()..color = Colors.white.withAlpha(105);
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(
        Offset(window.left + thirdW * i, window.top),
        Offset(window.left + thirdW * i, window.bottom),
        grid,
      );
      canvas.drawLine(
        Offset(window.left, window.top + thirdH * i),
        Offset(window.right, window.top + thirdH * i),
        grid,
      );
    }
  }

  @override
  bool shouldRepaint(_AspectCropPainter oldDelegate) =>
      oldDelegate.window != window;
}
