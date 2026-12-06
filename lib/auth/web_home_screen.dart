import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../clay.dart';
import '../data/web_scan_repository.dart';
import '../scanner/web_image_processor.dart';
import '../theme.dart';
import '../ui.dart';
import '../web/web_export.dart';
import 'web_document_screen.dart';

class WebHomeScreen extends StatefulWidget {
  const WebHomeScreen({super.key});

  @override
  State<WebHomeScreen> createState() => _WebHomeScreenState();
}

class _WebHomeScreenState extends State<WebHomeScreen> {
  final _repository = WebScanRepository();
  late final User _user = Supabase.instance.client.auth.currentUser!;
  late final Future<String?> _profileName = _loadProfileName();
  List<WebScanDocument> _documents = [];
  bool _loading = true;
  bool _busy = false;
  String? _loadError;
  String? _expandedDocumentId;
  int _tab = 0;

  Future<String?> _loadProfileName() async {
    final profile = await Supabase.instance.client
        .from('profiles')
        .select('display_name')
        .eq('id', _user.id)
        .maybeSingle();
    final name = profile?['display_name'];
    return name is String && name.isNotEmpty ? name : null;
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final documents = await _repository.loadDocuments();
      if (mounted) {
        setState(() {
          _documents = documents;
          if (documents.isNotEmpty &&
              !documents
                  .any((document) => document.id == _expandedDocumentId)) {
            _expandedDocumentId = documents.first.id;
          }
        });
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickImages({required bool useCamera}) async {
    if (_busy) return;
    String? createdDocumentId;
    var uploaded = 0;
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
      final now = DateTime.now();
      final id = await _repository.createDocument(
        'Scan ${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}.'
        '${now.minute.toString().padLeft(2, '0')}',
      );
      createdDocumentId = id;
      try {
        for (final image in images) {
          final bytes = normalizeWebImage(await image.readAsBytes());
          await _repository.addPage(id, bytes);
          uploaded++;
        }
      } catch (_) {
        if (uploaded == 0) await _repository.deleteDocument(id);
        rethrow;
      }

      await _refresh();
      if (mounted && !useCamera) _openDocument(id);
    } catch (error) {
      if (mounted) {
        if (uploaded > 0) await _refresh();
        if (createdDocumentId != null && uploaded > 0) {
          _showMessage('Some images were saved, but another failed: $error');
        } else {
          _showMessage('Could not save the selected image: $error');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openDocument(String id) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => WebDocumentScreen(documentId: id),
          ),
        )
        .then((_) => _refresh());
  }

  Future<void> _exportPdf(WebScanDocument document) async {
    await _runExport(
      () => downloadDocumentPdf(_repository, document),
      'Could not export PDF',
    );
  }

  Future<void> _exportJpgs(WebScanDocument document) async {
    await _runExport(
      () => downloadDocumentJpgs(_repository, document),
      'Could not download JPG pages',
    );
  }

  Future<void> _runExport(
      Future<void> Function() export, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await export();
    } catch (error) {
      if (mounted) _showMessage('$failure: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showUnavailable(String feature) {
    _showMessage('$feature is not available in the web version yet.');
  }

  Future<void> _signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (error) {
      if (mounted) _showMessage('Could not sign out: ${error.message}');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            _WebHomeTab(
              documents: _documents,
              loading: _loading,
              loadError: _loadError,
              expandedDocumentId: _expandedDocumentId,
              busy: _busy,
              onRefresh: _refresh,
              onScan: () => _pickImages(useCamera: true),
              onImportImages: () => _pickImages(useCamera: false),
              onUnavailable: _showUnavailable,
              onOpenDocument: _openDocument,
              onExportJpgs: _exportJpgs,
              onExportPdf: _exportPdf,
              onExpand: (id) => setState(() => _expandedDocumentId = id),
              onViewAll: () => setState(() => _tab = 1),
            ),
            _WebFilesTab(
              documents: _documents,
              loading: _loading,
              loadError: _loadError,
              onRefresh: _refresh,
              onOpenDocument: _openDocument,
            ),
            _WebAccountTab(
              email: _user.email ?? 'Your account',
              profileName: _profileName,
              documentCount: _documents.length,
              pageCount: _documents.fold<int>(
                0,
                (count, document) => count + document.pages.length,
              ),
              onSignOut: _signOut,
            ),
          ],
        ),
        floatingActionButton: _tab <= 1
            ? FloatingActionButton(
                tooltip: 'Scan a document',
                onPressed: _busy || _loading
                    ? null
                    : () => _pickImages(useCamera: true),
                backgroundColor: AppColors.teal,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: const CircleBorder(),
                child: const Icon(Icons.photo_camera_rounded, size: 28),
              )
            : null,
        bottomNavigationBar: ClayNavBar(
          index: _tab,
          onTap: (index) => setState(() => _tab = index),
          items: const [
            ClayNavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
            ClayNavItem(Icons.folder_outlined, Icons.folder, 'Files'),
            ClayNavItem(
              Icons.person_outline_rounded,
              Icons.person_rounded,
              'Me',
            ),
          ],
        ),
      );
}

class _WebHomeTab extends StatelessWidget {
  const _WebHomeTab({
    required this.documents,
    required this.loading,
    required this.loadError,
    required this.expandedDocumentId,
    required this.busy,
    required this.onRefresh,
    required this.onScan,
    required this.onImportImages,
    required this.onUnavailable,
    required this.onOpenDocument,
    required this.onExportJpgs,
    required this.onExportPdf,
    required this.onExpand,
    required this.onViewAll,
  });

  final List<WebScanDocument> documents;
  final bool loading;
  final String? loadError;
  final String? expandedDocumentId;
  final bool busy;
  final VoidCallback onRefresh;
  final VoidCallback onScan;
  final VoidCallback onImportImages;
  final ValueChanged<String> onUnavailable;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<WebScanDocument> onExportJpgs;
  final ValueChanged<WebScanDocument> onExportPdf;
  final ValueChanged<String?> onExpand;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final actions = [
      _WebAction(
        'Smart scan',
        Icons.document_scanner_outlined,
        AppColors.teal,
        onScan,
      ),
      _WebAction(
        'PDF tools',
        Icons.picture_as_pdf_outlined,
        AppColors.red,
        () => onUnavailable('Advanced PDF tools'),
      ),
      _WebAction(
        'Import images',
        Icons.image_outlined,
        AppColors.teal,
        onImportImages,
      ),
      _WebAction(
        'Import files',
        Icons.upload_file_outlined,
        AppColors.blue,
        () => onUnavailable('PDF/file import'),
      ),
      _WebAction(
        'ID cards',
        Icons.badge_outlined,
        AppColors.blue,
        () => onUnavailable('ID card mode'),
      ),
      _WebAction(
        'Extract text',
        Icons.text_fields_rounded,
        AppColors.teal,
        () => onUnavailable('Text recognition'),
      ),
      _WebAction(
        'Smart eraser',
        Icons.auto_fix_high_rounded,
        AppColors.orange,
        () => onUnavailable('Smart eraser'),
        isNew: true,
      ),
      _WebAction(
        'Polaroid',
        Icons.photo_camera_front_rounded,
        AppColors.orange,
        () => onUnavailable('Polaroid editor'),
      ),
    ];

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Doc Scanner',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Scan and manage your documents',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.dim,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh documents',
                        onPressed: loading || busy ? null : onRefresh,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final tileAspectRatio =
                          (constraints.maxWidth / 4 / 100).clamp(0.82, 1.4);
                      return GridView.count(
                        crossAxisCount: 4,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 14,
                        childAspectRatio: tileAspectRatio,
                        children: [
                          for (final action in actions)
                            _WebActionTile(action: action, enabled: !busy),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Container(
              width: double.infinity,
              decoration: claySheet(topRadius: 26),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Recent',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: onViewAll,
                              icon: const Text('View all'),
                              label: const Icon(
                                Icons.chevron_right_rounded,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                        if (loading)
                          const Padding(
                            padding: EdgeInsets.all(28),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (loadError != null)
                          _WebLoadError(message: loadError!, onRetry: onRefresh)
                        else if (documents.isEmpty)
                          const _WebEmptyState()
                        else
                          for (final document in documents.take(6))
                            _WebRecentTile(
                              document: document,
                              expanded: expandedDocumentId == document.id,
                              onTap: () => onExpand(
                                expandedDocumentId == document.id
                                    ? null
                                    : document.id,
                              ),
                              onJpg: () => onExportJpgs(document),
                              onPdf: () => onExportPdf(document),
                              onView: () => onOpenDocument(document.id),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _WebFilesTab extends StatelessWidget {
  const _WebFilesTab({
    required this.documents,
    required this.loading,
    required this.loadError,
    required this.onRefresh,
    required this.onOpenDocument,
  });

  final List<WebScanDocument> documents;
  final bool loading;
  final String? loadError;
  final VoidCallback onRefresh;
  final ValueChanged<String> onOpenDocument;

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Files',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh documents',
                        onPressed: loading ? null : onRefresh,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : loadError != null
                          ? _WebLoadError(
                              message: loadError!,
                              onRetry: onRefresh,
                            )
                          : documents.isEmpty
                              ? const _WebEmptyState()
                              : LayoutBuilder(
                                  builder: (context, constraints) {
                                    final columns = (constraints.maxWidth / 250)
                                        .floor()
                                        .clamp(2, 4);
                                    return GridView.builder(
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        0,
                                        16,
                                        100,
                                      ),
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: columns,
                                        mainAxisSpacing: 14,
                                        crossAxisSpacing: 14,
                                        mainAxisExtent: 270,
                                      ),
                                      itemCount: documents.length,
                                      itemBuilder: (context, index) {
                                        final document = documents[index];
                                        return _WebDocumentCard(
                                          document: document,
                                          onTap: () =>
                                              onOpenDocument(document.id),
                                        );
                                      },
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _WebAccountTab extends StatelessWidget {
  const _WebAccountTab({
    required this.email,
    required this.profileName,
    required this.documentCount,
    required this.pageCount,
    required this.onSignOut,
  });

  final String email;
  final Future<String?> profileName;
  final int documentCount;
  final int pageCount;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const SizedBox(height: 24),
                  const CircleAvatar(
                    radius: 38,
                    backgroundColor: AppColors.card,
                    child: Icon(
                      Icons.person_rounded,
                      size: 40,
                      color: AppColors.dim,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    email,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Signed in to your Supabase account',
                    style: TextStyle(color: AppColors.dim, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<String?>(
                    future: profileName,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Text(
                          'Could not load profile: ${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.red,
                            fontSize: 12,
                          ),
                        );
                      }
                      final name = snapshot.data;
                      return name == null || name.isEmpty
                          ? const SizedBox.shrink()
                          : Text(
                              name,
                              style: const TextStyle(color: AppColors.dim),
                            );
                    },
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: onSignOut,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                  const SizedBox(height: 28),
                  ClayCard(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _WebStat('$documentCount', 'Documents'),
                        _WebStat('$pageCount', 'Pages'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _WebAction {
  const _WebAction(
    this.label,
    this.icon,
    this.color,
    this.onTap, {
    this.isNew = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool isNew;
}

class _WebActionTile extends StatelessWidget {
  const _WebActionTile({required this.action, required this.enabled});

  final _WebAction action;
  final bool enabled;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? action.onTap : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: action.color.withAlpha(34),
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Icon(action.icon, color: action.color, size: 28),
                ),
                if (action.isNew)
                  Positioned(
                    right: -8,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.red,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'NEW',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              action.label,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.dim,
                height: 1.15,
              ),
            ),
          ],
        ),
      );
}

class _WebRecentTile extends StatelessWidget {
  const _WebRecentTile({
    required this.document,
    required this.expanded,
    required this.onTap,
    required this.onJpg,
    required this.onPdf,
    required this.onView,
  });

  final WebScanDocument document;
  final bool expanded;
  final VoidCallback onTap;
  final VoidCallback onJpg;
  final VoidCallback onPdf;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color:
                expanded ? AppColors.card.withAlpha(120) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: expanded ? 74 : 58,
                      height: expanded ? 92 : 72,
                      child: document.pages.isEmpty
                          ? const ColoredBox(color: AppColors.card)
                          : Image.network(
                              document.pages.first.signedUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const ColoredBox(
                                color: AppColors.card,
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: AppColors.dim,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          document.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${document.updatedAt.toLocal().toString().substring(0, 16)}'
                          ' · ${document.pages.length} pages',
                          style: const TextStyle(
                            color: AppColors.dim,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AppColors.dim,
                  ),
                ],
              ),
              if (expanded) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ClayButton(
                        label: 'JPGs',
                        onPressed: onJpg,
                        compact: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClayButton(
                        label: 'To PDF',
                        onPressed: onPdf,
                        compact: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClayButton(
                        label: 'View',
                        onPressed: onView,
                        compact: true,
                        filled: true,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
}

class _WebDocumentCard extends StatelessWidget {
  const _WebDocumentCard({required this.document, required this.onTap});

  final WebScanDocument document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ClayCard(
        onTap: onTap,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: double.infinity,
                  child: document.pages.isEmpty
                      ? const ColoredBox(
                          color: AppColors.card,
                          child: Icon(
                            Icons.description_outlined,
                            color: AppColors.dim,
                            size: 42,
                          ),
                        )
                      : Image.network(
                          document.pages.first.signedUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const ColoredBox(
                            color: AppColors.card,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: AppColors.dim,
                              size: 42,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              document.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${document.pages.length} page${document.pages.length == 1 ? '' : 's'}'
              ' · ${document.updatedAt.toLocal().toString().substring(0, 16)}',
              style: const TextStyle(color: AppColors.dim, fontSize: 12),
            ),
          ],
        ),
      );
}

class _WebLoadError extends StatelessWidget {
  const _WebLoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: AppColors.red,
              size: 36,
            ),
            const SizedBox(height: 12),
            const Text(
              'Could not load your scans.',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.dim),
            ),
            const SizedBox(height: 14),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );
}

class _WebEmptyState extends StatelessWidget {
  const _WebEmptyState();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(28),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.document_scanner_outlined,
                size: 56,
                color: AppColors.dim,
              ),
              SizedBox(height: 12),
              Text(
                'No scans yet',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 4),
              Text(
                'Tap the camera button to scan a document',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.dim, fontSize: 13),
              ),
            ],
          ),
        ),
      );
}

class _WebStat extends StatelessWidget {
  const _WebStat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          Text(label, style: const TextStyle(color: AppColors.dim)),
        ],
      );
}
