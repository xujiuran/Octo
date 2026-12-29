import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/state/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_shell.dart';

void main() {
  runApp(const ProviderScope(child: VpsPilotApp()));
}

class VpsPilotApp extends ConsumerWidget {
  const VpsPilotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    final preset = settings?.themePreset ?? AppThemePreset.glacierLight;
    final hasCustomWallpaper = settings?.customBackgroundPath != null &&
        settings!.customBackgroundPath!.isNotEmpty;
    final themeData = AppTheme.forPreset(
      preset,
      hasCustomWallpaper: hasCustomWallpaper,
    );

    return MaterialApp(
      title: 'Octo',
      debugShowCheckedModeBanner: false,
      themeMode: preset.isDarkWorkspace ? ThemeMode.dark : ThemeMode.light,
      theme: themeData,
      darkTheme: themeData,
      home: const HomeShell(),
    );
  }
}
