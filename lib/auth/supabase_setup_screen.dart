import '../theme.dart';
import '../ui.dart';

class SupabaseSetupScreen extends StatelessWidget {
  const SupabaseSetupScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    color: AppColors.teal,
                    size: 48,
                  ),
                  SizedBox(height: 16),
                  Text(
                    'Supabase is not configured',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in the web build environment, then rebuild.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.dim),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
