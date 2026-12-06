import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/doc_models.dart';
import '../data/doc_repository.dart';
import '../data/doc_repository_provider.dart';
import '../scanner/export.dart';
import '../profiles.dart';
import '../theme.dart';
import '../screens/document_screen.dart';
import 'aspect_crop_screen.dart';
import 'film_renderer.dart';
import 'frame.dart';
import 'polaroid_canvas.dart';

class PolaroidEditorScreen extends StatefulWidget {
  const PolaroidEditorScreen({
    super.key,
    required this.photoPath,
    required this.rawPhotoPath,
  });

  final String photoPath;
  final String rawPhotoPath;

  static Future<void> open(BuildContext context, {String? sourcePath}) async {
    var rawPhotoPath = sourcePath;
    if (rawPhotoPath == null) {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
      if (source == null || !context.mounted) return;
      final picked = await ImagePicker().pickImage(source: source);
      if (picked == null || !context.mounted) return;
      rawPhotoPath = picked.path;
    }

    final cropPath = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AspectCropScreen(
          sourcePath: rawPhotoPath!,
          aspectRatio: 1,
          title: 'Crop Polaroid photo',
        ),
      ),
    );
    if (cropPath == null) return;
    if (!context.mounted) {
      await File(cropPath).delete();
      return;
    }
    final savedDoc = await Navigator.of(context).push<ScanDoc>(
      MaterialPageRoute(
        builder: (_) => PolaroidEditorScreen(
          photoPath: cropPath,
          rawPhotoPath: rawPhotoPath!,
        ),
      ),
    );
    if (savedDoc != null && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => DocumentScreen(doc: savedDoc)),
      );
    }
  }

  @override
  State<PolaroidEditorScreen> createState() => _PolaroidEditorScreenState();
}

class _PolaroidEditorScreenState extends State<PolaroidEditorScreen> {
  final GlobalKey _canvasKey = GlobalKey();
  final TextEditingController _captionController = TextEditingController();
  final Set<String> _temporaryPaths = {};
  final Set<String> _cropPaths = {};
  List<PolaroidFrame> _frames = [];
  PolaroidFrame? _frame;
  late String _photoPath;
  double _cropAspectRatio = 1;
  String _filmId = 'polaroid600';
  double _intensity = 0.85;
  bool _dateStamp = false;
  Uint8List? _preview;
  ImageProvider<Object>? _canvasPhoto;
  String? _fullResolutionPath;
  String? _error;
  int _previewSequence = 0;
  bool _busy = false;
  Timer? _previewDebounce;

  @override
  void initState() {
    super.initState();
    _photoPath = widget.photoPath;
    _cropPaths.add(widget.photoPath);
    unawaited(_loadFrames());
    unawaited(_refreshPreview());
  }

  Future<void> _loadFrames() async {
    try {
      final source = await rootBundle.loadString('assets/frames.json');
      final frames = PolaroidFrame.decodeCatalog(source);
      if (!mounted) return;
      setState(() {
        _frames = frames;
        _frame = frames.firstWhere(
          (frame) => frame.id == 'classic600',
          orElse: () => frames.first,
        );
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not load frames: $error');
    }
  }

  Future<void> _refreshPreview() async {
    final sequence = ++_previewSequence;
    try {
      final preview = await renderFilmPreview(
        _photoPath,
        _filmId,
        _intensity,
      );
      if (!mounted || sequence != _previewSequence) return;
      setState(() {
        _preview = preview;
        _canvasPhoto = MemoryImage(preview);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not apply the film look: $error');
      }
    }
  }

  void _schedulePreview() {
    _previewDebounce?.cancel();
    _previewDebounce = Timer(
      const Duration(milliseconds: 180),
      _refreshPreview,
    );
  }

  Future<void> _selectFrame(PolaroidFrame candidate) async {
    if (_busy) return;
    if (candidate.photoAspectRatio == _cropAspectRatio) {
      setState(() => _frame = candidate);
      return;
    }

    setState(() => _busy = true);
    String? newPhotoPath;
    try {
      newPhotoPath = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => AspectCropScreen(
            sourcePath: widget.rawPhotoPath,
            aspectRatio: candidate.photoAspectRatio,
            title: 'Reframe photo',
          ),
        ),
      );
      if (newPhotoPath == null) return;
      if (!mounted) {
        await _deleteIfExists(File(newPhotoPath));
        return;
      }

      final previousPath = _photoPath;
      _cropPaths.add(newPhotoPath);
      setState(() {
        _photoPath = newPhotoPath!;
        _cropAspectRatio = candidate.photoAspectRatio;
        _frame = candidate;
      });
      if (previousPath != widget.photoPath) {
        _cropPaths.remove(previousPath);
        await _deleteIfExists(File(previousPath));
      }
      await _refreshPreview();
    } catch (error) {
      if (mounted) _showMessage('Could not reframe photo: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  PolaroidSettings _settingsFor(PolaroidFrame frame) => PolaroidSettings(
        frameId: frame.id,
        filmId: _filmId,
        intensity: _intensity,
        caption: _captionController.text.trim(),
        dateStamp: _dateStamp,
        tiltDegrees: 0,
        background: 'transparent',
      );

  Future<Uint8List> _captureCanvas() async {
    final renderObject =
        _canvasKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (renderObject == null || !renderObject.hasSize) {
      throw StateError('The Polaroid preview is not ready to export.');
    }
    final image = await renderObject.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('Could not encode the Polaroid image.');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<ImageProvider<Object>> _loadFullResolutionPhoto() async {
    final directory = await getTemporaryDirectory();
    final filteredPath =
        '${directory.path}${Platform.pathSeparator}polaroid_${newStableId()}.jpg';
    try {
      await renderFilmFile(
        _photoPath,
        filteredPath,
        _filmId,
        _intensity,
      );
      _temporaryPaths.add(filteredPath);
      _fullResolutionPath = filteredPath;
      if (!mounted) throw StateError('Polaroid editor was closed.');
      final provider = FileImage(File(filteredPath));
      await precacheImage(provider, context);
      if (!mounted) throw StateError('Polaroid editor was closed.');
      setState(() => _canvasPhoto = provider);
      await WidgetsBinding.instance.endOfFrame;
      return provider;
    } catch (_) {
      await _deleteIfExists(File(filteredPath));
      _temporaryPaths.remove(filteredPath);
      _fullResolutionPath = null;
      rethrow;
    }
  }

  Future<void> _restorePreview() async {
    final path = _fullResolutionPath;
    if (path == null) return;
    _fullResolutionPath = null;
    final preview = _preview;
    if (mounted && preview != null) {
      setState(() => _canvasPhoto = MemoryImage(preview));
      await WidgetsBinding.instance.endOfFrame;
    }
    _temporaryPaths.remove(path);
    await _deleteIfExists(File(path));
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    String? sharePath;
    try {
      await _loadFullResolutionPhoto();
      final bytes = await _captureCanvas();
      final directory = await getTemporaryDirectory();
      sharePath =
          '${directory.path}${Platform.pathSeparator}polaroid_share_${newStableId()}.png';
      await File(sharePath).writeAsBytes(bytes);
      await Exporter.share([sharePath]);
    } catch (error) {
      if (mounted) _showMessage('Could not share Polaroid: $error');
    } finally {
      await _restorePreview();
      if (sharePath != null && await File(sharePath).exists()) {
        await File(sharePath).delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final frame = _frame;
    if (_busy || frame == null) return;
    setState(() => _busy = true);
    ({String rawPath, String renderedPath})? paths;
    var saved = false;
    try {
      await _loadFullResolutionPhoto();
      final bytes = await _captureCanvas();
      final repository = DocRepositoryProvider.instance;
      final doc = repository.create(kind: DocKind.polaroid);
      doc.polaroidSettings = _settingsFor(frame);
      final newPaths = await repository.newPagePaths(
        doc.id,
        renderedExtension: 'png',
      );
      paths = newPaths;
      await File(widget.rawPhotoPath).copy(newPaths.rawPath);
      await File(newPaths.renderedPath).writeAsBytes(bytes);
      await repository.addPage(
        doc,
        DocPage(
          id: newStableId(),
          rawPath: newPaths.rawPath,
          filter: _filmId,
          renderedPath: newPaths.renderedPath,
        ),
      );
      saved = true;
      if (mounted) Navigator.of(context).pop(doc);
    } catch (error) {
      if (mounted) _showMessage('Could not save Polaroid: $error');
    } finally {
      if (!saved) await _restorePreview();
      if (!saved && paths != null) {
        for (final path in [paths.rawPath, paths.renderedPath]) {
          final file = File(path);
          if (await file.exists()) await file.delete();
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _previewDebounce?.cancel();
    _captionController.dispose();
    unawaited(_deleteTemporaryFiles());
    super.dispose();
  }

  Future<void> _deleteTemporaryFiles() async {
    for (final path in {..._temporaryPaths, ..._cropPaths}) {
      await _deleteIfExists(File(path));
    }
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) await file.delete();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final photo = _canvasPhoto;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Polaroid'),
        actions: [
          IconButton(
            tooltip: 'Share',
            onPressed: _busy ? null : _share,
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : frame == null || photo == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                        children: [
                          SizedBox(
                            height: 330,
                            child: Center(
                              child: RepaintBoundary(
                                key: _canvasKey,
                                child: PolaroidCanvas(
                                  photo: photo,
                                  frame: frame,
                                  caption: _captionController.text,
                                  dateStamp:
                                      _dateStamp ? _formattedDate() : null,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _sectionLabel('Frame'),
                          SizedBox(
                            height: 82,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _frames.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 10),
                              itemBuilder: (context, index) {
                                final candidate = _frames[index];
                                final selected = candidate.id == frame.id;
                                return ChoiceChip(
                                  selected: selected,
                                  label: Text(candidate.name),
                                  onSelected: (_) => _selectFrame(candidate),
                                );
                              },
                            ),
                          ),
                          _sectionLabel('Film'),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final profile in filmProfiles)
                                ChoiceChip(
                                  label: Text(profile.name),
                                  selected: _filmId == profile.id,
                                  onSelected: (_) {
                                    setState(() => _filmId = profile.id);
                                    _refreshPreview();
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _sectionLabel('Intensity'),
                          Slider(
                            value: _intensity,
                            onChanged: (value) {
                              setState(() => _intensity = value);
                              _schedulePreview();
                            },
                          ),
                          TextField(
                            controller: _captionController,
                            maxLength: 80,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Caption',
                              hintText: 'Add a note to your photo',
                            ),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Date stamp'),
                            value: _dateStamp,
                            onChanged: (value) =>
                                setState(() => _dateStamp = value),
                          ),
                        ],
                      ),
                    ),
                    if (_busy) const LinearProgressIndicator(minHeight: 2),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _busy ? null : _share,
                                icon: const Icon(Icons.share_rounded),
                                label: const Text('Share'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _busy ? null : _save,
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('Save Polaroid'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.teal,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _sectionLabel(String label) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  String _formattedDate() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year % 100}.$month.$day';
  }
}
