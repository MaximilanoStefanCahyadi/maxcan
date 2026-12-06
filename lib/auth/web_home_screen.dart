import 'package:supabase_flutter/supabase_flutter.dart';

import '../clay.dart';
import '../theme.dart';
import '../ui.dart';

class WebHomeScreen extends StatefulWidget {
  const WebHomeScreen({super.key});

  @override
  State<WebHomeScreen> createState() => _WebHomeScreenState();
}

class _WebHomeScreenState extends State<WebHomeScreen> {
  late final User _user = Supabase.instance.client.auth.currentUser!;
  late final Future<String?> _profileName = _loadProfileName();

  Future<String?> _loadProfileName() async {
    final profile = await Supabase.instance.client
        .from('profiles')
        .select('display_name')
        .eq('id', _user.id)
        .maybeSingle();
    final name = profile?['display_name'];
    return name is String && name.isNotEmpty ? name : null;
  }

  Future<void> _signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not sign out: ${error.message}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ClayCard(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.document_scanner_rounded,
                        color: AppColors.teal,
                        size: 48,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Doc Scanner',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _user.email ?? 'Signed in',
                        style: const TextStyle(color: AppColors.dim),
                      ),
                      FutureBuilder<String?>(
                        future: _profileName,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                'Could not load profile: ${snapshot.error}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.red),
                              ),
                            );
                          }
                          final name = snapshot.data;
                          if (name == null || name.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(name),
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Your account is connected. Document scanning and local files are currently available in the mobile app; web document storage will be added with cloud sync.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.dim),
                      ),
                      const SizedBox(height: 20),
                      ClayButton(
                        label: 'Sign out',
                        icon: Icons.logout_rounded,
                        onPressed: _signOut,
                        expand: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
