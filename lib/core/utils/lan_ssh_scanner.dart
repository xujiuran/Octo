import 'dart:async';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/vps_host.dart';

class LanScanProgress {
  const LanScanProgress({
    required this.scanned,
    required this.total,
    required this.found,
  });

  final int scanned;
  final int total;
  final List<VpsHost> found;

  double get ratio => total > 0 ? (scanned / total).clamp(0.0, 1.0) : 0.0;
}

class LanSshScanner {
  static const _uuid = Uuid();

  /// Detects local private IPv4 subnet prefixes such as `192.168.1`.
  static Future<List<String>> detectLocalSubnets() async {
    final prefixes = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (_isPrivateIpv4(ip)) {
            final parts = ip.split('.');
            if (parts.length == 4) {
              prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
            }
          }
        }
      }
    } catch (_) {}
    return prefixes.toList();
  }

  static bool _isPrivateIpv4(String ip) {
    return ip.startsWith('192.168.') ||
        ip.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.').hasMatch(ip);
  }

  /// Concurrently probes `<subnetPrefix>.1..254` on one or more [ports]
  /// (or single [port] when [ports] is omitted) for open SSH servers.
  static Stream<LanScanProgress> scanSubnet({
    required String subnetPrefix,
    int port = 22,
    List<int>? ports,
    Duration timeout = const Duration(milliseconds: 350),
    int concurrency = 48,
    bool Function()? isCancelled,
  }) async* {
    final targetPorts = (ports != null && ports.isNotEmpty)
        ? ports.where((p) => p >= 1 && p <= 65535).toSet().toList()
        : <int>[port];
    if (targetPorts.isEmpty) {
      targetPorts.add(22);
    }

    final targets = <(String, int)>[
      for (final p in targetPorts)
        for (var i = 1; i <= 254; i++) ('$subnetPrefix.$i', p),
    ];
    final total = targets.length;
    var scanned = 0;
    final found = <VpsHost>[];

    final controller = StreamController<LanScanProgress>();

    Future<void> runPool() async {
      var cursor = 0;

      Future<void> worker() async {
        while (cursor < targets.length) {
          if (isCancelled?.call() == true) return;
          final (ip, targetPort) = targets[cursor++];
          final open = await _probePort(ip, targetPort, timeout);
          scanned++;
          if (open) {
            found.add(
              VpsHost(
                id: _uuid.v4(),
                name: targetPort == 22 ? 'SSH $ip' : 'SSH $ip:$targetPort',
                host: ip,
                port: targetPort,
                username: 'root',
                authType: SshAuthType.password,
                group: '局域网扫描',
              ),
            );
          }
          if (!controller.isClosed) {
            controller.add(
              LanScanProgress(
                scanned: scanned,
                total: total,
                found: List.unmodifiable(found),
              ),
            );
          }
        }
      }

      await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
      await controller.close();
    }

    unawaited(runPool());
    yield* controller.stream;
  }

  static Future<bool> _probePort(String ip, int port, Duration timeout) async {
    Socket? socket;
    try {
      socket = await Socket.connect(ip, port, timeout: timeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }
}
