import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'brand_logo.dart';
import 'mobile_shell_frame.dart';

/// Developer setup fallback rendered whenever `SUPABASE_URL` or `SUPABASE_ANON_KEY`
/// was not supplied via `--dart-define-from-file=env.json`.
class EnvSetupErrorScreen extends StatelessWidget {
  const EnvSetupErrorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ClassCue — Setup Required',
      theme: AppTheme.lightTheme(),
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemUiOverlayStyle,
        child: MobileShellFrame(
          child: Scaffold(
            backgroundColor: AppTheme.warmIvory,
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 20),
                    const Center(
                      child: BrandLogo(
                        size: 76,
                        borderRadius: 20,
                        padding: 6,
                        showShadow: true,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Supabase Environment Required',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'ClassCue could not read SUPABASE_URL and SUPABASE_ANON_KEY from compile-time defines.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppTheme.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Developer Setup Steps',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '1. Copy env.json.example to env.json in the project root (env.json is git-ignored and must never be committed).',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.inkPrimary,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '2. Fill in your Supabase project SUPABASE_URL and SUPABASE_ANON_KEY.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.inkPrimary,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '3. Launch locally in Chrome with:',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.inkPrimary,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.inkPrimary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const SelectableText(
                                'flutter run -d chrome --dart-define-from-file=env.json',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: AppTheme.warmIvory,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'ClassCue — by KYUJUSAN 93 · Goa Business School, Goa University',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.inkMuted,
                      ),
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
}
