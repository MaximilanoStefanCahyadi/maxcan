import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../clay.dart';
import '../data/web_scan_repository.dart';
import '../scanner/web_image_processor.dart';
import '../ui.dart';
import '../web/web_download.dart';
import 'web_page_editor_screen.dart';

class WebDocumentScreen extends StatefulWidget {
  const WebDocumentScreen({super.key, required this.documentId});
  final String documentId;

  @override
  State<WebDocumentScreen> createState() => _WebDocumentScreenState();
}

class _WebDocumentScreenState extends State<WebDocumentScreen> {
  final _repository = WebScanRepository();
  WebScanDocument? _document;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final document = await _repository.loadDocument(widget.documentId);
      if (!mounted) return;
      if (document == null) {
        setState(() => _error = 'This document no longer exists.');
      } else {
        setState(() => _document = document);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addPages({required bool useCamera}) async {
    if (_busy) return;
    try {
      final picker = ImagePicker();
      final images = useCamera
          ? await picker
              .pickImage(
                source: ImageSource.camera,
                maxWidth: maxWebImageSide.toDouble(),
                maxHeight: maxWebImageSide.toDouble(),
                imageQuality: 95,
              )
              .then((image) => image == null ? <XFile>[] : [image])
          : await picker.pickMultiImage(
              maxWidth: maxWebImageSide.toDouble(),
              maxHeight: maxWebImageSide.toDouble(),
              imageQuality: 95,
            );
      if (images.isEmpty || !mounted) return;
      setState(() => _busy = true);
      for (final image in images) {
        await _repository.addPage(
          widget.documentId,
          normalizeWebImage(await image.readAsBytes()),
        );
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        await _refresh();
        _showMessage('Could not add images: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final document = _document;
    if (document == null) return;
    final controller = TextEditingController(text: document.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename document'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Document name'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    try {
      await _repository.renameDocument(document.id, title);
      await _refresh();
    } catch (error) {
      if (mounted) _showMessage('Could not rename document: $error');
    }
  }

  Future<void> _deleteDocument() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this document?'),
        content: const Text('Its pages will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repository.deleteDocument(widget.documentId);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) _showMessage('Could not delete document: $error');
    }
  }

  Future<void> _deletePage(WebScanPage page) async {
    try {
      await _repository.deletePage(page);
      await _refresh();
    } catch (error) {
      if (mounted) _showMessage('Could not delete page: $error');
    }
  }

  Future<void> _editPage(WebScanPage page) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WebPageEditorScreen(
          documentId: widget.documentId,
          page: page,
        ),
      ),
    );
    if (saved == true) await _refresh();
  }

  Future<void> _downloadPage(WebScanPage page) async {
    try {
      final bytes = await _repository.downloadRenderedPage(page);
      downloadBytes(bytes, 'page-${page.index + 1}.jpg', 'image/jpeg');
    } catch (error) {
      if (mounted) _showMessage('Could not download page: $error');
    }
  }

  Future<void> _downloadPdf() async {
    final document = _document;
    if (document == null || document.pages.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final pdf = pw.Document();
      for (final page in document.pages) {
        final bytes = await _repository.downloadRenderedPage(page);
        final decoded = await _decodeDimensions(bytes);
        final ratio = decoded.$2 / decoded.$1;
        final image = pw.MemoryImage(bytes);
        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat(595.28, 595.28 * ratio),
            margin: pw.EdgeInsets.zero,
            build: (_) =>
                pw.SizedBox.expand(child: pw.Image(image, fit: pw.BoxFit.fill)),
          ),
        );
      }
      final safeTitle =
          document.title.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      downloadBytes(
        await pdf.save(),
        '$safeTitle.pdf',
        'application/pdf',
      );
    } catch (error) {
      if (mounted) _showMessage('Could not export PDF: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<(int, int)> _decodeDimensions(Uint8List bytes) async {
    final image = img.decodeImage(bytes);
    if (image == null) {
      throw const FormatException('Could not decode page image.');
    }
    return (image.width, image.height);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          document?.title ?? 'Document',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh document',
            onPressed: _loading || _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Rename',
            onPressed: document == null ? null : _rename,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Export PDF',
            onPressed: document == null || document.pages.isEmpty || _busy
                ? null
                : _downloadPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Delete document',
            onPressed: document == null ? null : _deleteDocument,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : Stack(
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1000),
                        child: CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    ClayButton(
                                      label: 'Add page from camera',
                                      icon: Icons.photo_camera_rounded,
                                      filled: true,
                                      onPressed: _busy
                                          ? null
                                          : () => _addPages(useCamera: true),
                                    ),
                                    ClayButton(
                                      label: 'Upload pages',
                                      icon: Icons.upload_file_rounded,
                                      onPressed: _busy
                                          ? null
                                          : () => _addPages(useCamera: false),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (document!.pages.isEmpty)
                              const SliverFillRemaining(
                                hasScrollBody: false,
                                child: Center(
                                    child: Text('No pages in this document.')),
                              )
                            else
                              SliverPadding(
                                padding:
                                    const EdgeInsets.fromLTRB(20, 0, 20, 32),
                                sliver: SliverList.builder(
                                  itemCount: document.pages.length,
                                  itemBuilder: (context, index) {
                                    final page = document.pages[index];
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 18),
                                      child: _PageCard(
                                        page: page,
                                        onEdit: () => _editPage(page),
                                        onDownload: () => _downloadPage(page),
                                        onDelete: () => _deletePage(page),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_busy)
                      const Positioned.fill(
                        child: ColoredBox(
                          color: Color(0x55000000),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      ),
                  ],
                ),
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard({
    required this.page,
    required this.onEdit,
    required this.onDownload,
    required this.onDelete,
  });

  final WebScanPage page;
  final VoidCallback onEdit;
  final VoidCallback onDownload;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => ClayCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 520),
                child: Image.network(
                  page.signedUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const SizedBox(
                          height: 220,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                  errorBuilder: (context, error, stackTrace) => const SizedBox(
                    height: 220,
                    child: Center(child: Icon(Icons.broken_image_outlined)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Page ${page.index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Edit page',
                  onPressed: onEdit,
                  icon: const Icon(Icons.tune_rounded),
                ),
                IconButton(
                  tooltip: 'Download JPG',
                  onPressed: onDownload,
                  icon: const Icon(Icons.download_rounded),
                ),
                IconButton(
                  tooltip: 'Delete page',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ],
        ),
      );
}
