import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';

import 'auth/auth_gate.dart';
import 'auth/supabase_setup_screen.dart';
import 'auth/supabase_config.dart';
import 'data/doc_repository_provider.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (SupabaseConfig.isPartiallyConfigured) {
    throw StateError(
      'Set both SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY, or leave both unset.',
    );
  }
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
  }
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: AppColors.panel,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
    await DocRepositoryProvider.instance.load();
  }
  runApp(const ScannerApp());
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Doc Scanner',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: SupabaseConfig.isConfigured
          ? const AuthGate()
          : kIsWeb
              ? const SupabaseSetupScreen()
              : const HomeScreen(),
    );
  }
}
