import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/supabase_config.dart';
import '../data/doc_repository.dart';
import '../data/doc_repository_provider.dart';
import '../flow.dart';
import '../scanner/export.dart';
import '../theme.dart';
import '../polaroid/polaroid_editor_screen.dart';
import 'camera_screen.dart';
import 'document_screen.dart';

class _Action {
  const _Action(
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

void _openCamera(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => const CameraScreen()));

List<_Action> _quickActions(BuildContext context) {
  void soon(String name) => ScanFlow.toast(context, '$name is coming soon');
  return [
    _Action(
      'Smart scan',
      Icons.document_scanner_outlined,
      AppColors.teal,
      () => _openCamera(context),
    ),
    _Action(
      'PDF tools',
      Icons.picture_as_pdf_outlined,
      AppColors.red,
      () => soon('PDF tools'),
    ),
    _Action(
      'Import images',
      Icons.image_outlined,
      AppColors.teal,
      () => ScanFlow.importImages(context),
    ),
    _Action(
      'Import files',
      Icons.upload_file_outlined,
      AppColors.blue,
      () => soon('Import files'),
    ),
    _Action(
      'ID cards',
      Icons.badge_outlined,
      AppColors.blue,
      () => soon('ID cards'),
    ),
    _Action(
      'Extract text',
      Icons.text_fields_rounded,
      AppColors.teal,
      () => soon('Extract text'),
    ),
    _Action(
      'Smart eraser',
      Icons.auto_fix_high_rounded,
      AppColors.orange,
      () => soon('Smart eraser'),
      isNew: true,
    ),
    _Action('Polaroid', Icons.photo_camera_front_rounded, AppColors.orange, () {
      PolaroidEditorScreen.open(context);
    }),
  ];
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          _HomeTab(onViewAll: () => setState(() => _tab = 1)),
          const _FilesTab(),
          const _MeTab(),
        ],
      ),
      floatingActionButton: _tab <= 1
          ? FloatingActionButton(
              onPressed: () => _openCamera(context),
              backgroundColor: AppColors.teal,
              foregroundColor: Colors.white,
              elevation: 4,
              shape: const CircleBorder(),
              child: const Icon(Icons.photo_camera_rounded, size: 28),
            )
          : null,
      bottomNavigationBar: _BottomNav(
        index: _tab,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  // (icon, active icon, label)
  static const _items = [
    (Icons.home_rounded, Icons.home_rounded, 'Home'),
    (Icons.folder_outlined, Icons.folder, 'Files'),
    (Icons.person_outline_rounded, Icons.person, 'Me'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.panel,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onTap(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          i == index ? _items[i].$2 : _items[i].$1,
                          size: 25,
                          color: i == index ? AppColors.teal : AppColors.dim,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _items[i].$3,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight:
                                i == index ? FontWeight.w700 : FontWeight.w500,
                            color: i == index ? AppColors.teal : AppColors.dim,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Home tab

class _HomeTab extends StatefulWidget {
  const _HomeTab({required this.onViewAll});
  final VoidCallback onViewAll;

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  String? _expandedId;
  final Set<String> _selected = {};

  Future<void> _deleteSelected() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete ${_selected.length} document${_selected.length == 1 ? '' : 's'}?',
        ),
        content: const Text('This cannot be undone.'),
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
    for (final d in DocRepositoryProvider.instance.docs
        .where((d) => _selected.contains(d.id))
        .toList()) {
      await DocRepositoryProvider.instance.delete(d);
    }
    setState(_selected.clear);
  }

  Future<void> _quickExport(ScanDoc d, ExportKind kind) async {
    try {
      final paths = await ScanFlow.busy(context, Exporter.build(d, kind));
      await Exporter.share(paths);
    } catch (e) {
      if (mounted) ScanFlow.toast(context, 'Export failed: $e');
    }
  }

  void _open(ScanDoc d) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => DocumentScreen(doc: d)));

  @override
  Widget build(BuildContext context) {
    final actions = _quickActions(context);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Doc Scanner',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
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
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tileAspectRatio = (constraints.maxWidth / 4 / 100)
                    .clamp(0.82, double.infinity)
                    .toDouble();
                return GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 14,
                  childAspectRatio: tileAspectRatio,
                  children: [for (final a in actions) _ActionTile(a)],
                );
              },
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: ListenableBuilder(
                listenable: DocRepositoryProvider.instance,
                builder: (context, _) {
                  final docs = DocRepositoryProvider.instance.docs;
                  final expanded =
                      _expandedId ?? (docs.isNotEmpty ? docs.first.id : null);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
                        child: _selected.isEmpty
                            ? Row(
                                children: [
                                  const Text(
                                    'Recent',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  GestureDetector(
                                    onTap: widget.onViewAll,
                                    child: const Row(
                                      children: [
                                        Text(
                                          'View all',
                                          style: TextStyle(
                                            color: AppColors.dim,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          color: AppColors.dim,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              )
                            : Row(
                                children: [
                                  Text(
                                    '${_selected.length} selected',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    onPressed: _deleteSelected,
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      color: AppColors.red,
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => setState(_selected.clear),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ],
                              ),
                      ),
                      Expanded(
                        child: docs.isEmpty
                            ? const _EmptyState()
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  0,
                                  12,
                                  96,
                                ),
                                itemCount: docs.length,
                                itemBuilder: (context, i) {
                                  final d = docs[i];
                                  final isOpen = d.id == expanded;
                                  return _RecentTile(
                                    doc: d,
                                    expanded: isOpen,
                                    selected: _selected.contains(d.id),
                                    onTap: () {
                                      if (_selected.isNotEmpty) {
                                        setState(
                                          () => _selected.contains(d.id)
                                              ? _selected.remove(d.id)
                                              : _selected.add(d.id),
                                        );
                                      } else if (isOpen) {
                                        _open(d);
                                      } else {
                                        setState(() => _expandedId = d.id);
                                      }
                                    },
                                    onToggleSelect: () => setState(
                                      () => _selected.contains(d.id)
                                          ? _selected.remove(d.id)
                                          : _selected.add(d.id),
                                    ),
                                    onShare: () =>
                                        _quickExport(d, ExportKind.jpg),
                                    onPdf: () =>
                                        _quickExport(d, ExportKind.pdf),
                                    onView: () => _open(d),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile(this.action);
  final _Action action;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: action.onTap,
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
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({
    required this.doc,
    required this.expanded,
    required this.selected,
    required this.onTap,
    required this.onToggleSelect,
    required this.onShare,
    required this.onPdf,
    required this.onView,
  });

  final ScanDoc doc;
  final bool expanded;
  final bool selected;
  final VoidCallback onTap, onToggleSelect, onShare, onPdf, onView;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onToggleSelect,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: expanded ? AppColors.card.withAlpha(120) : Colors.transparent,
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
                    child: doc.pages.isEmpty
                        ? const ColoredBox(color: AppColors.card)
                        : Image.file(
                            File(doc.pages.first.renderedPath),
                            fit: BoxFit.cover,
                            cacheWidth: 240,
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            fmtDate(doc.createdAt),
                            style: const TextStyle(
                              color: AppColors.dim,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.insert_drive_file_outlined,
                            size: 13,
                            color: AppColors.dim,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${doc.pages.length}',
                            style: const TextStyle(
                              color: AppColors.dim,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: onToggleSelect,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.teal : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: selected
                              ? AppColors.teal
                              : AppColors.dim.withAlpha(120),
                          width: 1.6,
                        ),
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _PillButton('Share', onShare)),
                  const SizedBox(width: 8),
                  Expanded(child: _PillButton('To PDF', onPdf)),
                  const SizedBox(width: 8),
                  Expanded(child: _PillButton('View', onView)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        backgroundColor: AppColors.card,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.document_scanner_outlined, size: 56, color: AppColors.dim),
          SizedBox(height: 12),
          Text(
            'No scans yet',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            'Tap the camera button to scan a document',
            style: TextStyle(color: AppColors.dim, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- other tabs

class _FilesTab extends StatelessWidget {
  const _FilesTab();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: DocRepositoryProvider.instance,
        builder: (context, _) {
          final docs = DocRepositoryProvider.instance.docs;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Text(
                  'Files',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                child: docs.isEmpty
                    ? const _EmptyState()
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.74,
                        ),
                        itemCount: docs.length,
                        itemBuilder: (context, i) {
                          final d = docs[i];
                          return GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => DocumentScreen(doc: d),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox.expand(
                                      child: Image.file(
                                        File(d.pages.first.renderedPath),
                                        fit: BoxFit.cover,
                                        cacheWidth: 400,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  d.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  '${d.pages.length} page${d.pages.length == 1 ? '' : 's'}',
                                  style: const TextStyle(
                                    color: AppColors.dim,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MeTab extends StatelessWidget {
  const _MeTab();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListenableBuilder(
        listenable: DocRepositoryProvider.instance,
        builder: (context, _) {
          final docs = DocRepositoryProvider.instance.docs;
          final pages = docs.fold<int>(0, (n, d) => n + d.pages.length);
          final user = SupabaseConfig.isConfigured
              ? Supabase.instance.client.auth.currentUser
              : null;
          return Padding(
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
                  user?.email ?? 'Local account',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  user == null
                      ? 'Everything stays on this device'
                      : 'Signed in to your Supabase account',
                  style: TextStyle(color: AppColors.dim, fontSize: 13),
                ),
                if (user != null) ...[
                  const SizedBox(height: 8),
                  _ProfileName(userId: user.id),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => _signOut(context),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign out'),
                  ),
                ],
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.panel,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _Stat('${docs.length}', 'Documents'),
                      _Stat('$pages', 'Pages'),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not sign out: ${error.message}')),
        );
      }
    }
  }
}

class _ProfileName extends StatefulWidget {
  const _ProfileName({required this.userId});
  final String userId;

  @override
  State<_ProfileName> createState() => _ProfileNameState();
}

class _ProfileNameState extends State<_ProfileName> {
  late Future<String?> _profileName;

  @override
  void initState() {
    super.initState();
    _profileName = _loadProfileName();
  }

  Future<String?> _loadProfileName() async {
    final profile = await Supabase.instance.client
        .from('profiles')
        .select('display_name')
        .eq('id', widget.userId)
        .maybeSingle();
    final name = profile?['display_name'];
    return name is String && name.isNotEmpty ? name : null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _profileName,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text(
              'Could not load profile: ${snapshot.error}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.red, fontSize: 12),
            );
          }
          final name = snapshot.data;
          if (name == null || name.isEmpty) return const SizedBox.shrink();
          return Text(name, style: const TextStyle(color: AppColors.dim));
        },
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value, label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: AppColors.teal,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(color: AppColors.dim, fontSize: 12.5),
        ),
      ],
    );
  }
}
