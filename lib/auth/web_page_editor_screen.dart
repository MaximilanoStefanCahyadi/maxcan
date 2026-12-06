import 'package:flutter/foundation.dart';

import '../clay.dart';
import '../data/web_scan_repository.dart';
import '../scanner/filters.dart';
import '../scanner/web_image_processor.dart';
import '../theme.dart';
import '../ui.dart';

class WebPageEditorScreen extends StatefulWidget {
  const WebPageEditorScreen({
    super.key,
    required this.documentId,
    required this.page,
  });

  final String documentId;
  final WebScanPage page;

  @override
  State<WebPageEditorScreen> createState() => _WebPageEditorScreenState();
}

class _WebPageEditorScreenState extends State<WebPageEditorScreen> {
  final _repository = WebScanRepository();
  Uint8List? _original;
  Uint8List? _preview;
  ScanFilter _filter = ScanFilter.magic;
  int _turns = 0;
  bool _autoCrop = true;
  double _brightness = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _renderSequence = 0;

  @override
  void initState() {
    super.initState();
    _loadOriginal();
  }

  Future<void> _loadOriginal() async {
    try {
      final bytes = await _repository.downloadRawPage(widget.page);
      if (!mounted) return;
      setState(() {
        _original = bytes;
        _loading = false;
      });
      await _render();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _render() async {
    final original = _original;
    if (original == null) return;
    final sequence = ++_renderSequence;
    setState(() => _busy = true);
    try {
      final preview = await compute(
        _renderWebPage,
        <Object>[
          original,
          _filter.index,
          _turns,
          _autoCrop,
          _brightness,
        ],
      );
      if (!mounted || sequence != _renderSequence) return;
      setState(() => _preview = preview);
    } catch (error) {
      if (mounted) _showMessage('Could not process image: $error');
    } finally {
      if (mounted && sequence == _renderSequence) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _save() async {
    final preview = _preview;
    if (preview == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _repository.saveEditedPage(
        widget.documentId,
        widget.page,
        preview,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) _showMessage('Could not save changes: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text(
            'Edit page',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          actions: [
            TextButton.icon(
              onPressed: _busy || _preview == null ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Save'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text('Could not open page: $_error'))
                : Stack(
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1100),
                          child: Column(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Center(
                                    child: _preview == null
                                        ? const CircularProgressIndicator()
                                        : Image.memory(
                                            _preview!,
                                            fit: BoxFit.contain,
                                          ),
                                  ),
                                ),
                              ),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  16,
                                  20,
                                  24,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.panel,
                                  boxShadow: clayShadows(AppColors.card),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final filter in ScanFilter.values)
                                          ChoiceChip(
                                            label: Text(filterLabels[filter]!),
                                            selected: _filter == filter,
                                            onSelected: _busy
                                                ? null
                                                : (_) {
                                                    setState(
                                                        () => _filter = filter);
                                                    _render();
                                                  },
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 12,
                                      runSpacing: 8,
                                      children: [
                                        FilterChip(
                                          label: const Text('Auto crop page'),
                                          selected: _autoCrop,
                                          onSelected: _busy
                                              ? null
                                              : (value) {
                                                  setState(
                                                    () => _autoCrop = value,
                                                  );
                                                  _render();
                                                },
                                        ),
                                        IconButton(
                                          tooltip: 'Rotate clockwise',
                                          onPressed: _busy
                                              ? null
                                              : () {
                                                  setState(
                                                    () => _turns =
                                                        (_turns + 1) % 4,
                                                  );
                                                  _render();
                                                },
                                          icon: const Icon(
                                            Icons.rotate_right_rounded,
                                          ),
                                        ),
                                        const Text('Brightness'),
                                        SizedBox(
                                          width: 180,
                                          child: Slider(
                                            value: _brightness,
                                            min: -0.3,
                                            max: 0.3,
                                            onChanged: _busy
                                                ? null
                                                : (value) {
                                                    setState(
                                                      () => _brightness = value,
                                                    );
                                                    _render();
                                                  },
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () {
                                                  setState(() {
                                                    _filter = ScanFilter.magic;
                                                    _turns = 0;
                                                    _autoCrop = true;
                                                    _brightness = 0;
                                                  });
                                                  _render();
                                                },
                                          child: const Text('Reset'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_busy)
                        const Positioned(
                          top: 16,
                          right: 16,
                          child: Card(
                            child: Padding(
                              padding: EdgeInsets.all(10),
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
      );
}

Uint8List _renderWebPage(List<Object> args) => renderWebPage(
      args[0] as Uint8List,
      filter: ScanFilter.values[args[1] as int],
      turns: args[2] as int,
      autoCrop: args[3] as bool,
      brightness: args[4] as double,
    );
