import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/doc_repository.dart';
import '../data/doc_repository_provider.dart';
import '../flow.dart';
import '../polaroid/polaroid_editor_screen.dart';
import '../scanner/export.dart';
import '../scanner/filters.dart';
import '../scanner/pipeline.dart';
import '../theme.dart';
import 'camera_screen.dart';
import 'editor_screen.dart';

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({super.key, required this.doc});
  final ScanDoc doc;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  ScanDoc get doc => widget.doc;
  bool _reordering = false;

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: doc.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null) await DocRepositoryProvider.instance.rename(doc, name);
  }

  Future<void> _export(ExportKind kind) async {
    try {
      final paths = await ScanFlow.busy(context, Exporter.build(doc, kind));
      await Exporter.share(paths);
    } catch (e) {
      if (mounted) ScanFlow.toast(context, 'Export failed: $e');
    }
  }

  void _exportSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        Widget tile(IconData icon, String title, String sub, ExportKind kind) =>
            ListTile(
              leading: Icon(icon, color: AppColors.teal),
              title: Text(title),
              subtitle: Text(
                sub,
                style: const TextStyle(color: AppColors.dim, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _export(kind);
              },
            );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.dim.withAlpha(110),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              tile(
                Icons.picture_as_pdf_rounded,
                'PDF',
                'One file, one page per scan',
                ExportKind.pdf,
              ),
              tile(
                Icons.image_rounded,
                'Images (JPG)',
                'Smallest files, one per page',
                ExportKind.jpg,
              ),
              tile(
                Icons.photo_size_select_actual_rounded,
                'Images (PNG)',
                'Lossless, larger files',
                ExportKind.png,
              ),
              tile(
                Icons.view_day_rounded,
                'Long image (JPG)',
                'All pages stitched top to bottom',
                ExportKind.longJpg,
              ),
              tile(
                Icons.view_day_outlined,
                'Long image (PNG)',
                'Stitched, lossless',
                ExportKind.longPng,
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(int i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete page ${i + 1}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final onlyPage = doc.pages.length == 1;
    await DocRepositoryProvider.instance.removePage(doc, i);
    if (onlyPage && mounted) Navigator.of(context).pop();
  }

  Future<void> _reorderPage(int oldIndex, int newIndex) async {
    try {
      await DocRepositoryProvider.instance
          .reorderPages(doc, oldIndex, newIndex);
    } catch (error) {
      if (mounted) ScanFlow.toast(context, 'Could not reorder pages: $error');
    }
  }

  Widget _pageTile(int index) {
    return GestureDetector(
      onTap: _reordering
          ? null
          : () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _PageViewer(
                    pages: doc.pages,
                    initial: index,
                    onEdit: _editPage,
                    allowRecrop: doc.kind != DocKind.polaroid,
                  ),
                ),
              ),
      onLongPress: _reordering ? null : () => _confirmDelete(index),
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.file(
                File(doc.pages[index].renderedPath),
                fit: BoxFit.contain,
                cacheWidth: 500,
              ),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (_reordering)
            const Positioned(
              right: 8,
              top: 8,
              child: Icon(Icons.drag_indicator_rounded, color: Colors.white),
            ),
        ],
      ),
    );
  }

  Future<void> _editPage(int index) async {
    final page = doc.pages[index];
    final rawPath = page.rawPath;
    if (rawPath == null) {
      ScanFlow.toast(
          context, 'This older page has no original image to re-crop.');
      return;
    }

    String? capturePath;
    String? unusedRawPath;
    String? renderedPath;
    var saved = false;
    try {
      final temporaryDirectory = await getTemporaryDirectory();
      capturePath =
          '${temporaryDirectory.path}${Platform.pathSeparator}recrop_${newStableId()}.jpg';
      final captured = await processCapture(rawPath, capturePath);
      if (!mounted) return;
      final repository = DocRepositoryProvider.instance;
      final paths = await repository.newPagePaths(doc.id);
      unusedRawPath = paths.rawPath;
      renderedPath = paths.renderedPath;
      if (!mounted) return;
      final result = await Navigator.of(context).push<PageEditResult>(
        MaterialPageRoute(
          builder: (_) => EditorScreen(
            captured: Captured(
              captured.path,
              captured.w,
              captured.h,
              page.quad ?? captured.quad,
              captured.detected,
            ),
            outPath: paths.renderedPath,
            initialFilter: ScanFilter.values.firstWhere(
              (filter) => filter.name == page.filter,
              orElse: () => ScanFilter.magic,
            ),
            initialTurns: page.turns,
            initialAdjustments: page.adjust,
          ),
        ),
      );
      if (result == null || !mounted) return;

      await repository.updatePage(
        doc,
        index,
        DocPage(
          id: page.id,
          rawPath: rawPath,
          quad: result.quad,
          filter: result.filter,
          turns: result.turns,
          adjust: result.adjust,
          annotations: page.annotations,
          renderedPath: result.renderedPath,
        ),
      );
      saved = true;
      final oldRendered = File(page.renderedPath);
      if (await oldRendered.exists()) {
        try {
          await oldRendered.delete();
        } on FileSystemException catch (error) {
          if (mounted) {
            ScanFlow.toast(
              context,
              'Page updated, but the previous image could not be removed: $error',
            );
          }
        }
      }
    } catch (error) {
      if (mounted) ScanFlow.toast(context, 'Could not re-crop page: $error');
    } finally {
      for (final path in [
        capturePath,
        unusedRawPath,
        if (!saved) renderedPath,
      ]) {
        if (path == null) continue;
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DocRepositoryProvider.instance,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: GestureDetector(
              onTap: _rename,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      doc.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.edit_outlined,
                    size: 16,
                    color: AppColors.dim,
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: _reordering ? 'Finish reordering' : 'Reorder pages',
                onPressed: doc.pages.length < 2
                    ? null
                    : () => setState(() => _reordering = !_reordering),
                icon: Icon(
                  _reordering ? Icons.check_rounded : Icons.reorder_rounded,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: _exportSheet,
              ),
            ],
          ),
          body: doc.pages.isEmpty
              ? const Center(child: Text('No pages'))
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: doc.pages.length,
                  itemBuilder: (context, i) {
                    final tile = _pageTile(i);
                    if (!_reordering) return tile;
                    return DragTarget<int>(
                      onWillAcceptWithDetails: (details) => details.data != i,
                      onAcceptWithDetails: (details) =>
                          _reorderPage(details.data, i),
                      builder: (context, candidates, rejected) =>
                          LongPressDraggable<int>(
                        data: i,
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(
                            width: 150,
                            height: 210,
                            child: _pageTile(i),
                          ),
                        ),
                        childWhenDragging: Opacity(
                          opacity: 0.3,
                          child: tile,
                        ),
                        child: candidates.isEmpty
                            ? tile
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: AppColors.teal,
                                    width: 3,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: tile,
                              ),
                      ),
                    );
                  },
                ),
          bottomNavigationBar: Container(
            color: AppColors.panel,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _BarButton(
                      Icons.photo_camera_outlined,
                      'Add page',
                      () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CameraScreen(doc: doc),
                        ),
                      ),
                    ),
                    _BarButton(
                      Icons.photo_library_outlined,
                      'Gallery',
                      () => ScanFlow.importImages(context, doc: doc),
                    ),
                    _BarButton(Icons.ios_share_rounded, 'Export', _exportSheet),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.teal),
            const SizedBox(height: 3),
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageViewer extends StatefulWidget {
  const _PageViewer({
    required this.pages,
    required this.initial,
    required this.onEdit,
    required this.allowRecrop,
  });
  final List<DocPage> pages;
  final int initial;
  final Future<void> Function(int index) onEdit;
  final bool allowRecrop;

  @override
  State<_PageViewer> createState() => _PageViewerState();
}

class _PageViewerState extends State<_PageViewer> {
  late final PageController _pc = PageController(initialPage: widget.initial);
  late int _i = widget.initial;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        title: Text(
          '${_i + 1} / ${widget.pages.length}',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: !widget.allowRecrop || widget.pages[_i].rawPath == null
                ? 'Re-crop unavailable for this page'
                : 'Re-crop page',
            onPressed: !widget.allowRecrop || widget.pages[_i].rawPath == null
                ? null
                : () async {
                    await widget.onEdit(_i);
                    if (mounted) setState(() {});
                  },
            icon: const Icon(Icons.crop_rounded),
          ),
          IconButton(
            tooltip: 'Make Polaroid',
            onPressed: () => PolaroidEditorScreen.open(
              context,
              sourcePath: widget.pages[_i].renderedPath,
            ),
            icon: const Icon(Icons.photo_camera_front_rounded),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pc,
        itemCount: widget.pages.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 6,
          child: Center(
            child: Image.file(
              File(widget.pages[i].renderedPath),
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}
