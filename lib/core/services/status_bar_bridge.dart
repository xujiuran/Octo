import 'dart:io';

import 'package:flutter/services.dart';

import 'launch_at_login_service.dart';

class StatusBarHostSummary {
  const StatusBarHostSummary({
    required this.name,
    required this.online,
    required this.detail,
  });

  final String name;
  final bool online;
  final String detail;

  Map<String, dynamic> toMap() => {
        'name': name,
        'online': online,
        'detail': detail,
      };
}

class StatusBarBridge {
  static const MethodChannel _channel = MethodChannel('dev.vpspilot/status_bar');

  static bool _initialized = false;
  static VoidCallback? _onRefreshRequested;
  static VoidCallback? _onOpenUpdateRequested;

  static void init({
    required VoidCallback onRefreshRequested,
    VoidCallback? onOpenUpdateRequested,
  }) {
    _onRefreshRequested = onRefreshRequested;
    _onOpenUpdateRequested = onOpenUpdateRequested;
    if (!Platform.isMacOS || _initialized) return;
    _initialized = true;

    LaunchAtLoginService.nativeMacSetter = (enabled) async {
      try {
        final res = await _channel.invokeMapMethod<String, dynamic>(
          'setLaunchAtLogin',
          {'enabled': enabled},
        );
        return res?['ok'] == true;
      } catch (_) {
        return false;
      }
    };
    LaunchAtLoginService.nativeMacStatusGetter = () async {
      try {
        return await _channel.invokeMethod<bool>('getLaunchAtLoginStatus') ??
            false;
      } catch (_) {
        return false;
      }
    };

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'refreshAll') {
        _onRefreshRequested?.call();
      } else if (call.method == 'openUpdate') {
        _onOpenUpdateRequested?.call();
      }
      return null;
    });
  }

  static Future<void> update({
    required bool enabled,
    required bool closeToMenuBar,
    required String title,
    required List<StatusBarHostSummary> hosts,
    String? updateVersion,
  }) async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('updateStatusBar', {
        'enabled': enabled,
        'closeToMenuBar': closeToMenuBar,
        'title': title,
        'hosts': hosts.map((h) => h.toMap()).toList(),
        'updateVersion': updateVersion ?? '',
      });
    } catch (_) {
      // Ignore if native side isn't attached (e.g. unit tests).
    }
  }
}
