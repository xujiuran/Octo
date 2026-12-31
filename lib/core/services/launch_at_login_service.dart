import 'dart:io';

/// Cross-platform Launch-at-Login manager for macOS and Windows.
/// - macOS: tries native `SMAppService.mainApp` (macOS 13+ Login Items) first via
///   an optional native bridge hook; if unavailable or rejected (e.g. ad-hoc
///   signed or dev builds), automatically falls back to a properly configured
///   `~/Library/LaunchAgents/dev.vpspilot.vpsPilot.plist` invoking the app
///   binary directly with Aqua/Interactive/AbandonProcessGroup/BundleID keys.
/// - Windows: manages `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
class LaunchAtLoginService {
  static const String macAgentLabel = 'dev.vpspilot.vpsPilot';
  static const String winRunKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String winValueName = 'Octo';

  /// Optional native macOS `SMAppService.mainApp` hooks wired by `StatusBarBridge`.
  static Future<bool> Function(bool enabled)? nativeMacSetter;
  static Future<bool> Function()? nativeMacStatusGetter;

  static bool get isSupported => Platform.isMacOS || Platform.isWindows;

  /// Resolves the macOS `.app` bundle path to launch at login.
  /// Falls back to `/Applications/Octo.app` when running from a dev build.
  static String resolveMacAppPath([String? executablePath]) {
    final exe = executablePath ?? Platform.resolvedExecutable;
    const marker = '.app/Contents/MacOS/';
    final idx = exe.indexOf(marker);
    if (idx > 0) {
      final bundlePath = exe.substring(0, idx + 4);
      if (!bundlePath.contains('/build/macos/Build/Products/') &&
          !bundlePath.startsWith('/Volumes/')) {
        return bundlePath;
      }
    }
    return '/Applications/Octo.app';
  }

  /// Resolves the direct macOS executable inside the `.app` bundle.
  static String resolveMacExecutablePath([String? executablePath]) {
    final appPath = resolveMacAppPath(executablePath);
    final bundleName = appPath.split('/').last.replaceAll('.app', '');
    return '$appPath/Contents/MacOS/$bundleName';
  }

  static String? macPlistPath() {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return '$home/Library/LaunchAgents/$macAgentLabel.plist';
  }

  static String buildLaunchAgentPlist(String appOrExecutablePath) {
    final binaryPath = appOrExecutablePath.endsWith('.app')
        ? resolveMacExecutablePath('$appOrExecutablePath/Contents/MacOS/Octo')
        : appOrExecutablePath;
    final escaped = binaryPath
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$macAgentLabel</string>
  <key>ProgramArguments</key>
  <array>
    <string>$escaped</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>AbandonProcessGroup</key>
  <true/>
  <key>AssociatedBundleIdentifiers</key>
  <array>
    <string>$macAgentLabel</string>
  </array>
</dict>
</plist>
''';
  }

  /// Returns whether Launch-at-Login is genuinely enabled in the OS.
  static Future<bool> isEnabled() async {
    if (Platform.isMacOS) {
      if (nativeMacStatusGetter != null) {
        try {
          if (await nativeMacStatusGetter!()) return true;
        } catch (_) {}
      }
      final path = macPlistPath();
      if (path != null && await File(path).exists()) {
        return true;
      }
      return false;
    }

    if (Platform.isWindows) {
      try {
        final res = await Process.run('reg', [
          'query',
          winRunKey,
          '/v',
          winValueName,
        ]);
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    return false;
  }

  static Future<void> setEnabled(bool enabled) async {
    if (Platform.isMacOS) {
      final path = macPlistPath();
      if (path == null) {
        throw StateError('无法定位 ~/Library/LaunchAgents 目录');
      }
      final file = File(path);

      if (enabled) {
        // 1. Try macOS 13+ native Login Items (SMAppService.mainApp) first.
        var registeredViaSmAppService = false;
        if (nativeMacSetter != null) {
          try {
            registeredViaSmAppService = await nativeMacSetter!(true);
          } catch (_) {
            registeredViaSmAppService = false;
          }
        }

        if (registeredViaSmAppService) {
          // Remove any legacy LaunchAgent plist so macOS won't launch twice.
          if (await file.exists()) {
            await file.delete();
          }
          return;
        }

        // 2. Fallback: write disciplined LaunchAgent plist invoking the binary directly.
        await file.parent.create(recursive: true);
        final exePath = resolveMacExecutablePath();
        await file.writeAsString(buildLaunchAgentPlist(exePath));

        // Ensure launchd doesn't keep this label disabled in its overrides DB.
        try {
          final uidRes = await Process.run('id', ['-u']);
          final uid = uidRes.stdout.toString().trim();
          if (uid.isNotEmpty) {
            await Process.run(
              'launchctl',
              ['enable', 'gui/$uid/$macAgentLabel'],
            );
          }
        } catch (_) {}
      } else {
        // Disable both SMAppService and LaunchAgent plist cleanly.
        if (nativeMacSetter != null) {
          try {
            await nativeMacSetter!(false);
          } catch (_) {}
        }
        if (await file.exists()) {
          await file.delete();
        }
      }
      return;
    }

    if (Platform.isWindows) {
      if (enabled) {
        final exe = Platform.resolvedExecutable;
        final res = await Process.run('reg', [
          'add',
          winRunKey,
          '/v',
          winValueName,
          '/t',
          'REG_SZ',
          '/d',
          '"$exe"',
          '/f',
        ]);
        if (res.exitCode != 0) {
          throw StateError('写入 Windows 自启动注册表失败：${res.stderr}');
        }
      } else {
        await Process.run('reg', [
          'delete',
          winRunKey,
          '/v',
          winValueName,
          '/f',
        ]);
      }
    }
  }
}
