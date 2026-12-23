import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    final themeMode =
        ref.watch(settingsProvider).value?.themeMode ?? ThemeMode.system;

    return MaterialApp(
      title: 'VPS Pilot',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const HomeShell(),
    );
  }
}
