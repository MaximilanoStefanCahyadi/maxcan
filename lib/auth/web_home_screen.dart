import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../clay.dart';
import '../data/web_scan_repository.dart';
import '../scanner/web_image_processor.dart';
import '../theme.dart';
import '../ui.dart';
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
      if (mounted) setState(() => _documents = documents);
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
      if (mounted && !useCamera) {
        _openDocument(id);
      }
    } catch (error) {
      if (mounted) {
        if (uploaded > 0) await _refresh();
        if (createdDocumentId == null) {
          _showMessage('Could not save the selected image: $error');
        } else if (uploaded > 0) {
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

  Future<void> _signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (error) {
      if (mounted) _showMessage('Could not sign out: ${error.message}');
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
            'Doc Scanner',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh documents',
              onPressed: _loading || _busy ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout_rounded),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Stack(
                children: [
                  CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FutureBuilder<String?>(
                                future: _profileName,
                                builder: (context, snapshot) {
                                  final name = snapshot.data;
                                  return Text(
                                    name == null || name.isEmpty
                                        ? (_user.email ?? 'Your account')
                                        : 'Welcome, $name',
                                    style: const TextStyle(
                                      color: AppColors.dim,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Your scans are saved to your account.',
                                style: TextStyle(color: AppColors.dim),
                              ),
                              const SizedBox(height: 20),
                              Wrap(
                                spacing: 14,
                                runSpacing: 12,
                                children: [
                                  ClayButton(
                                    label: _busy
                                        ? 'Saving...'
                                        : 'Scan with camera',
                                    icon: Icons.photo_camera_rounded,
                                    filled: true,
                                    onPressed: _busy || _loading
                                        ? null
                                        : () => _pickImages(useCamera: true),
                                  ),
                                  ClayButton(
                                    label: 'Upload images',
                                    icon: Icons.upload_file_rounded,
                                    onPressed: _busy || _loading
                                        ? null
                                        : () => _pickImages(useCamera: false),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_loading)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_loadError != null)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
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
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _loadError!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: AppColors.dim,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  TextButton(
                                    onPressed: _refresh,
                                    child: const Text('Try again'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else if (_documents.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.document_scanner_outlined,
                                    color: AppColors.teal,
                                    size: 48,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'No scans yet',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Take a photo or upload images to create your first document.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppColors.dim),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                          sliver: SliverLayoutBuilder(
                            builder: (context, constraints) {
                              final columns =
                                  (constraints.crossAxisExtent / 280)
                                      .floor()
                                      .clamp(1, 4);
                              return SliverGrid.builder(
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 18,
                                  mainAxisSpacing: 18,
                                  mainAxisExtent: 260,
                                ),
                                itemCount: _documents.length,
                                itemBuilder: (context, index) {
                                  final document = _documents[index];
                                  return _DocumentCard(
                                    document: document,
                                    onTap: () => _openDocument(document.id),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                    ],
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
            ),
          ),
        ),
      );
}

class _DocumentCard extends StatelessWidget {
  const _DocumentCard({required this.document, required this.onTap});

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
                borderRadius: BorderRadius.circular(14),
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
            const SizedBox(height: 12),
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
