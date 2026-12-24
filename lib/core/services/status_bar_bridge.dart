import 'dart:io';

import 'package:flutter/services.dart';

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
