import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';

import '../models/port_forward_rule.dart';
import '../models/vps_host.dart';
import 'ssh_pool.dart';

class TunnelRuntimeState {
  const TunnelRuntimeState({
    this.isRunning = false,
    this.isStarting = false,
    this.hostId,
    this.boundLocalPort,
    this.activeConnections = 0,
    this.error,
  });

  final bool isRunning;
  final bool isStarting;
  final String? hostId;
  final int? boundLocalPort;
  final int activeConnections;
  final String? error;

  TunnelRuntimeState copyWith({
    bool? isRunning,
    bool? isStarting,
    String? hostId,
    int? boundLocalPort,
    bool clearBoundPort = false,
    int? activeConnections,
    String? error,
    bool clearError = false,
  }) {
    return TunnelRuntimeState(
      isRunning: isRunning ?? this.isRunning,
      isStarting: isStarting ?? this.isStarting,
      hostId: hostId ?? this.hostId,
      boundLocalPort:
          clearBoundPort ? null : (boundLocalPort ?? this.boundLocalPort),
      activeConnections: activeConnections ?? this.activeConnections,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Manages local TCP -> SSH `forwardLocalPort` tunnels (`ssh -L`).
class TunnelManager {
  final Map<String, SSHPortForward> _active = {};

  bool isRunning(String ruleId) {
    final fwd = _active[ruleId];
    return fwd != null && !fwd.isClosed;
  }

  /// Starts a local tunnel using dartssh2's native [SSHClient.forwardLocalPort]
  /// (which properly handles TCP half-close, backpressure, and WebSockets)
  /// and returns the actual bound local port.
  ///
  /// If [rule.localPort] is already occupied on this machine, automatically
  /// falls back to `localPort + 10000` (when in range) or an OS-assigned port.
  Future<int> start({
    required PortForwardRule rule,
    required VpsHost host,
    required HostSecret secret,
    required SshPool sshPool,
    required void Function(int activeConnections) onConnectionCountChanged,
    required void Function(String error) onRuntimeError,
    void Function()? onClosed,
  }) async {
    await stop(rule.id);

    final client = await sshPool.getClient(host, secret);

    Future<SSHPortForward> bind(int port) {
      return client.forwardLocalPort(
        rule.remoteHost,
        rule.remotePort,
        bindHost: '127.0.0.1',
        bindPort: port,
        onConnectionError: (error, _) {
          onRuntimeError('转发连接异常：$error');
        },
      );
    }

    SSHPortForward forward;
    try {
      forward = await bind(rule.localPort);
    } on SocketException {
      final altPort = rule.localPort + 10000;
      if (altPort <= 65535) {
        try {
          forward = await bind(altPort);
        } on SocketException {
          forward = await bind(0);
        }
      } else {
        forward = await bind(0);
      }
    }

    _active[rule.id] = forward;
    unawaited(
      forward.done.whenComplete(() {
        if (_active[rule.id] == forward) {
          _active.remove(rule.id);
          onClosed?.call();
        }
      }),
    );
    return forward.port;
  }

  Future<void> stop(String ruleId) async {
    final forward = _active.remove(ruleId);
    if (forward == null) return;
    try {
      await forward.close();
    } catch (_) {}
  }

  Future<void> stopAll() async {
    for (final id in _active.keys.toList()) {
      await stop(id);
    }
  }
}
