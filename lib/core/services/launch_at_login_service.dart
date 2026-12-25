import 'dart:io';

/// Pure Dart cross-platform Launch-at-Login manager for macOS and Windows.
/// - macOS: writes/removes a user LaunchAgent plist in `~/Library/LaunchAgents/`.
///   This works reliably for ad-hoc signed `.app` bundles without requiring
///   App Store notarization.
/// - Windows: adds/removes `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
class LaunchAtLoginService {
  static const String macAgentLabel = 'dev.vpspilot.vpsPilot';
  static const String winRunKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String winValueName = 'VPS Pilot';

  static bool get isSupported => Platform.isMacOS || Platform.isWindows;

  /// Resolves the macOS `.app` bundle path to launch at login.
  /// Falls back to `/Applications/VPS Pilot.app` when running from a dev build.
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
    return '/Applications/VPS Pilot.app';
  }

  static String? macPlistPath() {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    return '$home/Library/LaunchAgents/$macAgentLabel.plist';
  }

  static String buildLaunchAgentPlist(String appPath) {
    final escaped = appPath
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
    <string>/usr/bin/open</string>
    <string>-a</string>
    <string>$escaped</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
</dict>
</plist>
''';
  }

  static Future<void> setEnabled(bool enabled) async {
    if (Platform.isMacOS) {
      final path = macPlistPath();
      if (path == null) {
        throw StateError('无法定位 ~/Library/LaunchAgents 目录');
      }
      final file = File(path);
      if (enabled) {
        await file.parent.create(recursive: true);
        final appPath = resolveMacAppPath();
        await file.writeAsString(buildLaunchAgentPlist(appPath));
      } else {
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
