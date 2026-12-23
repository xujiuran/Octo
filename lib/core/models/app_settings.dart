import 'package:flutter/material.dart';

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
    this.enableMenuBar = true,
    this.statusBarMode = StatusBarDisplayMode.onlineCount,
    this.closeToMenuBar = false,
    this.autoRefreshSeconds = 0,
    this.sshTimeoutSeconds = 10,
    this.updateRepo = 'xujiuran/vps-pilot',
    this.autoCheckUpdates = true,
  });

  final ThemeMode themeMode;
  final bool enableMenuBar;
  final StatusBarDisplayMode statusBarMode;
  final bool closeToMenuBar;

  /// 0 means disabled; otherwise seconds (10 / 15 / 30 / 60).
  final int autoRefreshSeconds;
  final int sshTimeoutSeconds;

  /// GitHub repository in `owner/repo` format for release update checks.
  final String updateRepo;
  final bool autoCheckUpdates;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? enableMenuBar,
    StatusBarDisplayMode? statusBarMode,
    bool? closeToMenuBar,
    int? autoRefreshSeconds,
    int? sshTimeoutSeconds,
    String? updateRepo,
    bool? autoCheckUpdates,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      enableMenuBar: enableMenuBar ?? this.enableMenuBar,
      statusBarMode: statusBarMode ?? this.statusBarMode,
      closeToMenuBar: closeToMenuBar ?? this.closeToMenuBar,
      autoRefreshSeconds: autoRefreshSeconds ?? this.autoRefreshSeconds,
      sshTimeoutSeconds: sshTimeoutSeconds ?? this.sshTimeoutSeconds,
      updateRepo: updateRepo ?? this.updateRepo,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
    );
  }

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'enableMenuBar': enableMenuBar,
        'statusBarMode': statusBarMode.name,
        'closeToMenuBar': closeToMenuBar,
        'autoRefreshSeconds': autoRefreshSeconds,
        'sshTimeoutSeconds': sshTimeoutSeconds,
        'updateRepo': updateRepo,
        'autoCheckUpdates': autoCheckUpdates,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (e) => e.name == json['themeMode'],
        orElse: () => ThemeMode.system,
      ),
      enableMenuBar: json['enableMenuBar'] as bool? ?? true,
      statusBarMode: StatusBarDisplayMode.values.firstWhere(
        (e) => e.name == json['statusBarMode'],
        orElse: () => StatusBarDisplayMode.onlineCount,
      ),
      closeToMenuBar: json['closeToMenuBar'] as bool? ?? false,
      autoRefreshSeconds: (json['autoRefreshSeconds'] as num?)?.toInt() ?? 0,
      sshTimeoutSeconds: (json['sshTimeoutSeconds'] as num?)?.toInt() ?? 10,
      updateRepo: json['updateRepo'] as String? ?? 'xujiuran/vps-pilot',
      autoCheckUpdates: json['autoCheckUpdates'] as bool? ?? true,
    );
  }
}
