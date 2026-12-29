import 'package:material_ui/material_ui.dart';

import '../ssh/proxy_ssh_socket.dart';
import '../theme/app_theme.dart';
export '../ssh/proxy_ssh_socket.dart' show SshProxyMode;
export '../theme/app_theme.dart' show AppThemePreset;

enum StatusBarDisplayMode {
  iconOnly('仅图标'),
  onlineCount('在线节点数'),
  primaryStats('主节点 CPU / 内存');

  const StatusBarDisplayMode(this.label);
  final String label;
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.themePreset = AppThemePreset.glacierLight,
    this.customBackgroundPath,
    this.backgroundScrim = 0.36,
    this.enableMenuBar = true,
    this.statusBarMode = StatusBarDisplayMode.onlineCount,
    this.closeToMenuBar = true,
    this.launchAtLogin = false,
    this.autoRefreshSeconds = 0,
    this.sshTimeoutSeconds = 10,
    this.updateRepo = 'xujiuran/vps-pilot',
    this.autoCheckUpdates = true,
    this.proxyMode = SshProxyMode.none,
    this.proxyHost = '127.0.0.1',
    this.proxyPort = 7897,
    this.proxyBypassPrivate = true,
  });

  final ThemeMode themeMode;
  final AppThemePreset themePreset;
  final String? customBackgroundPath;

  /// Dark scrim opacity over wallpaper (0.15 = vivid, 0.36 = balanced, 0.58 = subtle).
  final double backgroundScrim;
  final bool enableMenuBar;
  final StatusBarDisplayMode statusBarMode;
  final bool closeToMenuBar;
  final bool launchAtLogin;

  /// 0 means disabled; otherwise seconds (10 / 15 / 30 / 60).
  final int autoRefreshSeconds;
  final int sshTimeoutSeconds;

  /// GitHub repository in `owner/repo` format for release update checks.
  final String updateRepo;
  final bool autoCheckUpdates;

  /// Optional local proxy for outbound SSH connections (e.g. Clash 127.0.0.1:7897).
  final SshProxyMode proxyMode;
  final String proxyHost;
  final int proxyPort;
  final bool proxyBypassPrivate;

  AppSettings copyWith({
    ThemeMode? themeMode,
    AppThemePreset? themePreset,
    String? customBackgroundPath,
    bool clearCustomBackground = false,
    double? backgroundScrim,
    bool? enableMenuBar,
    StatusBarDisplayMode? statusBarMode,
    bool? closeToMenuBar,
    bool? launchAtLogin,
    int? autoRefreshSeconds,
    int? sshTimeoutSeconds,
    String? updateRepo,
    bool? autoCheckUpdates,
    SshProxyMode? proxyMode,
    String? proxyHost,
    int? proxyPort,
    bool? proxyBypassPrivate,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      themePreset: themePreset ?? this.themePreset,
      customBackgroundPath: clearCustomBackground
          ? null
          : (customBackgroundPath ?? this.customBackgroundPath),
      backgroundScrim: backgroundScrim ?? this.backgroundScrim,
      enableMenuBar: enableMenuBar ?? this.enableMenuBar,
      statusBarMode: statusBarMode ?? this.statusBarMode,
      closeToMenuBar: closeToMenuBar ?? this.closeToMenuBar,
      launchAtLogin: launchAtLogin ?? this.launchAtLogin,
      autoRefreshSeconds: autoRefreshSeconds ?? this.autoRefreshSeconds,
      sshTimeoutSeconds: sshTimeoutSeconds ?? this.sshTimeoutSeconds,
      updateRepo: updateRepo ?? this.updateRepo,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      proxyMode: proxyMode ?? this.proxyMode,
      proxyHost: proxyHost ?? this.proxyHost,
      proxyPort: proxyPort ?? this.proxyPort,
      proxyBypassPrivate: proxyBypassPrivate ?? this.proxyBypassPrivate,
    );
  }

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'themePreset': themePreset.name,
        if (customBackgroundPath != null && customBackgroundPath!.isNotEmpty)
          'customBackgroundPath': customBackgroundPath,
        'backgroundScrim': backgroundScrim,
        'enableMenuBar': enableMenuBar,
        'statusBarMode': statusBarMode.name,
        'closeToMenuBar': closeToMenuBar,
        'launchAtLogin': launchAtLogin,
        'autoRefreshSeconds': autoRefreshSeconds,
        'sshTimeoutSeconds': sshTimeoutSeconds,
        'updateRepo': updateRepo,
        'autoCheckUpdates': autoCheckUpdates,
        'proxyMode': proxyMode.name,
        'proxyHost': proxyHost,
        'proxyPort': proxyPort,
        'proxyBypassPrivate': proxyBypassPrivate,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final parsedThemeMode = ThemeMode.values.firstWhere(
      (e) => e.name == json['themeMode'],
      orElse: () => ThemeMode.system,
    );
    final rawPreset = json['themePreset'] as String?;
    final AppThemePreset resolvedPreset = switch (rawPreset) {
      'glacierLight' => AppThemePreset.glacierLight,
      'midnightSplit' => AppThemePreset.midnightSplit,
      'deepSpaceDark' => AppThemePreset.deepSpaceDark,
      'cyberNeon' || 'aurora' || 'matrix' || 'ember' =>
        AppThemePreset.deepSpaceDark,
      'classic' => parsedThemeMode == ThemeMode.dark
          ? AppThemePreset.deepSpaceDark
          : AppThemePreset.glacierLight,
      _ => AppThemePreset.glacierLight,
    };

    return AppSettings(
      themeMode: parsedThemeMode,
      themePreset: resolvedPreset,
      customBackgroundPath:
          (json['customBackgroundPath'] as String?)?.trim().isEmpty == true
              ? null
              : (json['customBackgroundPath'] as String?)?.trim(),
      backgroundScrim: (json['backgroundScrim'] as num?)?.toDouble() ?? 0.36,
      enableMenuBar: json['enableMenuBar'] as bool? ?? true,
      statusBarMode: StatusBarDisplayMode.values.firstWhere(
        (e) => e.name == json['statusBarMode'],
        orElse: () => StatusBarDisplayMode.onlineCount,
      ),
      closeToMenuBar: json['closeToMenuBar'] as bool? ?? true,
      launchAtLogin: json['launchAtLogin'] as bool? ?? false,
      autoRefreshSeconds: (json['autoRefreshSeconds'] as num?)?.toInt() ?? 0,
      sshTimeoutSeconds: (json['sshTimeoutSeconds'] as num?)?.toInt() ?? 10,
      updateRepo: json['updateRepo'] as String? ?? 'xujiuran/vps-pilot',
      autoCheckUpdates: json['autoCheckUpdates'] as bool? ?? true,
      proxyMode: SshProxyMode.values.firstWhere(
        (e) => e.name == json['proxyMode'],
        orElse: () => SshProxyMode.none,
      ),
      proxyHost: json['proxyHost'] as String? ?? '127.0.0.1',
      proxyPort: (json['proxyPort'] as num?)?.toInt() ?? 7897,
      proxyBypassPrivate: json['proxyBypassPrivate'] as bool? ?? true,
    );
  }
}
