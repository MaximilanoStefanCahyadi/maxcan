import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/doc_models.dart';
import '../flow.dart';
import '../scanner/filters.dart';
import '../scanner/pipeline.dart';
import '../scanner/quad.dart';
import '../theme.dart';

enum _Stage { crop, enhance }

/// Two steps in one screen: 1) adjust the 4 crop corners, 2) pick a filter and rotate.
/// Pops with the saved page path, or null if the user backs out.
class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.captured,
    required this.outPath,
    this.initialFilter = ScanFilter.magic,
    this.initialTurns = 0,
    this.initialAdjustments = const PageAdjustments(),
  });
  final Captured captured;
  final String outPath;
  final ScanFilter initialFilter;
  final int initialTurns;
  final PageAdjustments initialAdjustments;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late List<double> _q = List.of(widget.captured.quad);
  _Stage _stage = _Stage.crop;
  int? _drag;

  String? _warped;
  List<Uint8List>? _thumbs;
  Uint8List? _preview;
  late int _filter = widget.initialFilter.index;
  late int _turns = widget.initialTurns;
  late PageAdjustments _adjustments = widget.initialAdjustments;
  int _seq = 0;
  bool _busy = false;
  Timer? _previewDebounce;

  Rect _imgRect = Rect.zero;

  int? _nearest(Offset p) {
    int? best;
    var bestD = 56.0;
    for (var i = 0; i < 4; i++) {
      final h = Offset(
        _imgRect.left + _q[i * 2] * _imgRect.width,
        _imgRect.top + _q[i * 2 + 1] * _imgRect.height,
      );
      final d = (h - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  Future<void> _next() async {
    setState(() => _busy = true);
    try {
      final tmp = await getTemporaryDirectory();
      final warped = await warpToFile(
        widget.captured.path,
        _q,
        '${tmp.path}/warp_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      final thumbs = await renderThumbs(warped);
      if (!mounted) return;
      final previousWarped = _warped;
      setState(() {
        _warped = warped;
        _thumbs = thumbs;
        _preview = null;
        _stage = _Stage.enhance;
      });
      if (previousWarped != null) unawaited(_deleteFile(previousWarped));
      await _refreshPreview();
    } catch (e) {
      if (mounted) ScanFlow.toast(context, 'Could not flatten the page: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshPreview() async {
    final w = _warped;
    if (w == null) return;
    final seq = ++_seq;
    final bytes = await renderPreview(
      w,
      _filter,
      _turns,
      1400,
      _adjustmentValues,
    );
    if (!mounted || seq != _seq) return; // a newer request superseded this one
    setState(() => _preview = bytes);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final out = await finalizePage(
        _warped!,
        _filter,
        _turns,
        widget.outPath,
        _adjustmentValues,
      );
      if (mounted) {
        Navigator.of(context).pop(
          PageEditResult(
            renderedPath: out,
            quad: _q,
            filter: ScanFilter.values[_filter].name,
            turns: _turns,
            adjust: _adjustments,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScanFlow.toast(context, 'Save failed: $e');
      }
    }
  }

  List<double> get _adjustmentValues => [
        _adjustments.brightness,
        _adjustments.contrast,
        _adjustments.sharpness,
      ];

  void _schedulePreview() {
    _previewDebounce?.cancel();
    _previewDebounce = Timer(
      const Duration(milliseconds: 150),
      _refreshPreview,
    );
  }

  void _setAdjustments({
    double? brightness,
    double? contrast,
    double? sharpness,
  }) {
    setState(() {
      _adjustments = PageAdjustments(
        brightness: brightness ?? _adjustments.brightness,
        contrast: contrast ?? _adjustments.contrast,
        sharpness: sharpness ?? _adjustments.sharpness,
      );
    });
    _schedulePreview();
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    final warped = _warped;
    if (warped != null) unawaited(_deleteFile(warped));
    super.dispose();
  }

  Future<void> _deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Widget build(BuildContext context) {
    final crop = _stage == _Stage.crop;
    return PopScope(
      canPop: crop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _stage = _Stage.crop);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            crop ? 'Adjust crop' : 'Enhance',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          actions: [
            if (!crop)
              IconButton(
                tooltip: 'Rotate',
                icon: const Icon(Icons.rotate_right_rounded),
                onPressed: () {
                  setState(() => _turns = (_turns + 1) % 4);
                  _refreshPreview();
                },
              ),
          ],
        ),
        body: Stack(
          children: [
            crop ? _cropStage() : _enhanceStage(),
            if (_busy)
              const Positioned.fill(
                child: ColoredBox(
                  color: Colors.black54,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _cropStage() {
    final c = widget.captured;
    return Column(
      children: [
        if (!c.detected)
          Container(
            width: double.infinity,
            color: AppColors.orange.withAlpha(40),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: const Text(
              "Couldn't find the page edges automatically. Drag the corners onto the page.",
              style: TextStyle(fontSize: 12.5),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final fitted = applyBoxFit(
                BoxFit.contain,
                Size(c.w.toDouble(), c.h.toDouble()),
                Size(box.maxWidth - 32, box.maxHeight - 32),
              ).destination;
              final rect = Rect.fromLTWH(
                (box.maxWidth - fitted.width) / 2,
                (box.maxHeight - fitted.height) / 2,
                fitted.width,
                fitted.height,
              );
              _imgRect = rect;
              const loupeSize = 116.0;
              final active = _drag;
              final activePoint = active == null
                  ? null
                  : Offset(
                      rect.left + _q[active * 2] * rect.width,
                      rect.top + _q[active * 2 + 1] * rect.height,
                    );
              final loupeLeft = activePoint == null
                  ? 0.0
                  : (activePoint.dx - loupeSize / 2)
                      .clamp(0.0, box.maxWidth - loupeSize);
              final loupeTop = activePoint == null
                  ? 0.0
                  : (activePoint.dy > loupeSize + 20
                          ? activePoint.dy - loupeSize - 18
                          : activePoint.dy + 18)
                      .clamp(0.0, box.maxHeight - loupeSize);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => setState(
                  () => _drag = _nearest(d.localPosition),
                ),
                onPanUpdate: (d) {
                  final i = _drag;
                  if (i == null) return;
                  setState(() {
                    _q[i * 2] = ((d.localPosition.dx - rect.left) / rect.width)
                        .clamp(0.0, 1.0);
                    _q[i * 2 + 1] =
                        ((d.localPosition.dy - rect.top) / rect.height)
                            .clamp(0.0, 1.0);
                  });
                },
                onPanEnd: (_) => setState(() => _drag = null),
                onPanCancel: () => setState(() => _drag = null),
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      rect: rect,
                      child: Image.file(
                        File(c.path),
                        fit: BoxFit.fill,
                        cacheWidth: 1400,
                      ),
                    ),
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _CropPainter(_q, rect, _drag),
                      ),
                    ),
                    if (active != null && activePoint != null)
                      Positioned(
                        left: loupeLeft,
                        top: loupeTop,
                        child: _CropLoupe(
                          path: c.path,
                          imageSize: rect.size,
                          focus: Offset(
                            _q[active * 2] * rect.width,
                            _q[active * 2 + 1] * rect.height,
                          ),
                          diameter: loupeSize,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        _bar([
          TextButton.icon(
            onPressed: () => setState(() => _q = List.of(widget.captured.quad)),
            icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
            label: const Text('Auto'),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _q = fullQuad()),
            icon: const Icon(Icons.crop_free_rounded, size: 18),
            label: const Text('Full'),
          ),
          const Spacer(),
          FilledButton(
            onPressed: _busy ? null : _next,
            style: _tealButton,
            child: const Text('Next'),
          ),
        ]),
      ],
    );
  }

  Widget _enhanceStage() {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: _preview == null
                  ? const CircularProgressIndicator()
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: InteractiveViewer(
                        maxScale: 5,
                        child: Image.memory(
                          _preview!,
                          gaplessPlayback: true,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
            ),
          ),
        ),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: ScanFilter.values.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final sel = i == _filter;
              final f = ScanFilter.values[i];
              return GestureDetector(
                onTap: () {
                  setState(() => _filter = i);
                  _refreshPreview();
                },
                child: Column(
                  children: [
                    Container(
                      width: 66,
                      height: 80,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: sel ? AppColors.teal : Colors.transparent,
                          width: 2.4,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: _thumbs == null
                            ? const ColoredBox(color: AppColors.card)
                            : Image.memory(
                                _thumbs![i],
                                fit: BoxFit.cover,
                                width: 66,
                                height: 80,
                              ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      filterLabels[f]!,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: sel ? AppColors.teal : Colors.white70,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            children: [
              _adjustmentSlider(
                'Brightness',
                _adjustments.brightness,
                -0.4,
                0.4,
                (value) => _setAdjustments(brightness: value),
              ),
              _adjustmentSlider(
                'Contrast',
                _adjustments.contrast,
                0.5,
                1.8,
                (value) => _setAdjustments(contrast: value),
              ),
              _adjustmentSlider(
                'Sharpness',
                _adjustments.sharpness,
                0,
                1,
                (value) => _setAdjustments(sharpness: value),
              ),
            ],
          ),
        ),
        _bar([
          TextButton.icon(
            onPressed: () => setState(() => _stage = _Stage.crop),
            icon: const Icon(Icons.crop_rounded, size: 18),
            label: const Text('Re-crop'),
          ),
          const Spacer(),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: _tealButton,
            child: const Text('Save page'),
          ),
        ]),
      ],
    );
  }

  static final _tealButton = FilledButton.styleFrom(
    backgroundColor: AppColors.teal,
    foregroundColor: Colors.white,
    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _bar(List<Widget> children) => Container(
        color: AppColors.panel,
        padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
        child: SafeArea(top: false, child: Row(children: children)),
      );

  Widget _adjustmentSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) =>
      SizedBox(
        height: 48,
        child: Row(
          children: [
            SizedBox(
                width: 82,
                child: Text(label, style: const TextStyle(fontSize: 12))),
            Expanded(
              child: Slider(
                value: value,
                min: min,
                max: max,
                onChanged: _busy ? null : onChanged,
              ),
            ),
          ],
        ),
      );
}

class _CropLoupe extends StatelessWidget {
  const _CropLoupe({
    required this.path,
    required this.imageSize,
    required this.focus,
    required this.diameter,
  });

  final String path;
  final Size imageSize;
  final Offset focus;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    const zoom = 2.4;
    const inset = 4.0;
    final viewportSize = diameter - inset * 2;
    final imageWidth = imageSize.width * zoom;
    final imageHeight = imageSize.height * zoom;
    return Container(
      key: const Key('crop-loupe'),
      width: diameter,
      height: diameter,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: AppColors.teal, width: 3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipOval(
        child: Stack(
          children: [
            Positioned(
              left: viewportSize / 2 - focus.dx * zoom,
              top: viewportSize / 2 - focus.dy * zoom,
              width: imageWidth,
              height: imageHeight,
              child: Image.file(
                File(path),
                key: const Key('crop-loupe-image'),
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _LoupeCenterMark()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoupeCenterMark extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final mark = Paint()
      ..color = Colors.white
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(center.dx - 8, center.dy),
      Offset(center.dx + 8, center.dy),
      mark,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 8),
      Offset(center.dx, center.dy + 8),
      mark,
    );
    canvas.drawCircle(
      center,
      3,
      Paint()
        ..color = AppColors.teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_LoupeCenterMark oldDelegate) => false;
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.q, this.rect, this.active);
  final List<double> q;
  final Rect rect;
  final int? active;

  Offset _pt(int i) => Offset(
        rect.left + q[i * 2] * rect.width,
        rect.top + q[i * 2 + 1] * rect.height,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final poly = Path()..addPolygon([_pt(0), _pt(1), _pt(2), _pt(3)], true);
    final dim = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      poly,
    );
    canvas.drawPath(dim, Paint()..color = Colors.black.withAlpha(120));
    canvas.drawPath(
      poly,
      Paint()
        ..color = AppColors.teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < 4; i++) {
      final p = _pt(i);
      canvas.drawCircle(
        p,
        active == i ? 17 : 13,
        Paint()..color = AppColors.teal.withAlpha(60),
      );
      canvas.drawCircle(p, 9, Paint()..color = Colors.white);
      canvas.drawCircle(
        p,
        9,
        Paint()
          ..color = AppColors.teal
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}
