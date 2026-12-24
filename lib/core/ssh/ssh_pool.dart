import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../models/server_metrics.dart';
import '../models/service_models.dart';
import '../models/vps_host.dart';
import 'proxy_ssh_socket.dart';

class CommandExecutionResult {
  const CommandExecutionResult({
    required this.exitCode,
    required this.output,
    required this.duration,
    this.aborted = false,
  });

  final int exitCode;
  final String output;
  final Duration duration;
  final bool aborted;

  bool get isSuccess => !aborted && exitCode == 0;
}

class RunningCommandController {
  RunningCommandController(this._session);

  final SSHSession _session;
  bool _aborted = false;

  bool get isAborted => _aborted;

  void abort() {
    if (_aborted) return;
    _aborted = true;
    try {
      // Send Ctrl+C first, then close the channel.
      _session.write(Uint8List.fromList([3]));
    } catch (_) {}
    try {
      _session.close();
    } catch (_) {}
  }
}

class ConnectionTestResult {
  const ConnectionTestResult({
    required this.success,
    required this.duration,
    this.hostname,
    this.connectedEndpoint,
    this.error,
  });

  final bool success;
  final Duration duration;
  final String? hostname;
  final String? connectedEndpoint;
  final String? error;
}

class SshPool {
  static final RegExp _ansiRegex = RegExp(
    r'\x1B(?:[@-Z\\-_]|\[[0-?]*[ -/]*[@-~])',
  );

  final Map<String, SSHClient> _clients = {};
  final Map<String, SshEndpoint> _activeEndpoints = {};
  final Map<String, Future<SSHClient>> _connecting = {};
  SshProxyConfig _proxyConfig = const SshProxyConfig();
  Duration _connectTimeout = const Duration(seconds: 10);

  static String stripAnsi(String input) => input.replaceAll(_ansiRegex, '');

  SshProxyConfig get proxyConfig => _proxyConfig;

  void updateNetworkConfig({
    SshProxyConfig? proxy,
    Duration? timeout,
  }) {
    if (timeout != null) {
      _connectTimeout = timeout;
    }
    if (proxy != null && proxy != _proxyConfig) {
      _proxyConfig = proxy;
      disconnectAll();
    }
  }

  bool isConnected(String hostId) {
    final client = _clients[hostId];
    return client != null && !client.isClosed;
  }

  SshEndpoint? activeEndpoint(String hostId) => _activeEndpoints[hostId];

  /// Gets an existing active SSH client or establishes a new connection.
  Future<SSHClient> getClient(VpsHost host, HostSecret secret) async {
    final existing = _clients[host.id];
    if (existing != null && !existing.isClosed) {
      return existing;
    }

    final pending = _connecting[host.id];
    if (pending != null) {
      return pending;
    }

    final future = () async {
      final (client, endpoint) = await _connect(host, secret);
      _clients[host.id] = client;
      _activeEndpoints[host.id] = endpoint;
      return client;
    }();
    _connecting[host.id] = future;
    try {
      return await future;
    } finally {
      _connecting.remove(host.id);
    }
  }

  Future<(SSHClient, SshEndpoint)> _connect(
    VpsHost host,
    HostSecret secret, {
    Duration? timeout,
  }) async {
    final effectiveTimeout = timeout ?? _connectTimeout;
    List<SSHKeyPair>? identities;
    if (host.authType == SshAuthType.privateKey) {
      String? pem = secret.privateKey;
      if ((pem == null || pem.trim().isEmpty) &&
          host.identityFilePath != null &&
          host.identityFilePath!.isNotEmpty) {
        final cleanedPath = _cleanIdentityPath(host.identityFilePath!);
        final file = File(cleanedPath);
        if (!await file.exists()) {
          throw StateError('未找到 SSH 私钥文件：$cleanedPath');
        }
        pem = await file.readAsString();
      }
      if (pem != null && pem.trim().isNotEmpty) {
        identities = SSHKeyPair.fromPem(
          pem,
          secret.passphrase?.isNotEmpty == true ? secret.passphrase : null,
        );
      } else {
        throw StateError('未配置 SSH 私钥，请编辑主机并选择私钥文件或粘贴私钥内容');
      }
    }

    final endpoints = host.candidateEndpoints();
    final errors = <String>[];

    for (final ep in endpoints) {
      SSHSocket? socket;
      SSHClient? client;
      try {
        socket = await ProxySshSocket.connect(
          ep.host,
          ep.port,
          proxy: _proxyConfig,
          timeout: effectiveTimeout,
        );
        client = SSHClient(
          socket,
          username: host.username,
          identities: identities,
          onPasswordRequest: host.authType == SshAuthType.password
              ? () => secret.password ?? ''
              : null,
          keepAliveInterval: const Duration(seconds: 25),
        );
        await client.authenticated;
        return (client, ep);
      } on SSHAuthFailError {
        client?.close();
        rethrow;
      } on SSHAuthAbortError {
        client?.close();
        rethrow;
      } catch (e) {
        client?.close();
        if (client == null) {
          socket?.destroy();
        }
        errors.add('${ep.label} ($e)');
        if (endpoints.length == 1) rethrow;
      }
    }

    throw StateError('所有端点均连接失败：${errors.join("；")}');
  }

  String _cleanIdentityPath(String rawPath) {
    var path = rawPath.trim();
    if (path.length >= 2 &&
        ((path.startsWith('"') && path.endsWith('"')) ||
            (path.startsWith("'") && path.endsWith("'")))) {
      path = path.substring(1, path.length - 1).trim();
    }
    return _expandTilde(path);
  }

  String _expandTilde(String path) {
    if (!path.startsWith('~/')) return path;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return path;
    return '$home${path.substring(1)}';
  }

  /// Tests SSH connectivity with a temporary client without mutating the pool.
  Future<ConnectionTestResult> testConnection(
    VpsHost host,
    HostSecret secret,
  ) async {
    final sw = Stopwatch()..start();
    SSHClient? client;
    try {
      final (connectedClient, endpoint) = await _connect(host, secret);
      client = connectedClient;
      final bytes = await client.run('hostname');
      sw.stop();
      final hostname = utf8.decode(bytes, allowMalformed: true).trim();
      return ConnectionTestResult(
        success: true,
        duration: sw.elapsed,
        hostname: hostname.isEmpty ? host.host : hostname,
        connectedEndpoint: endpoint.label,
      );
    } catch (e) {
      sw.stop();
      return ConnectionTestResult(
        success: false,
        duration: sw.elapsed,
        error: e.toString(),
      );
    } finally {
      client?.close();
    }
  }

  /// Executes a shell command, streams cleaned output chunks, and exposes a
  /// [RunningCommandController] so callers can abort long-running commands.
  Future<CommandExecutionResult> runCommand({
    required VpsHost host,
    required HostSecret secret,
    required String command,
    void Function(String chunk)? onChunk,
    void Function(RunningCommandController controller)? onStarted,
  }) async {
    final stopwatch = Stopwatch()..start();
    final client = await getClient(host, secret);
    final session = await client.execute(command);
    final controller = RunningCommandController(session);
    onStarted?.call(controller);

    final buffer = StringBuffer();

    final stdoutSub = session.stdout
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((chunk) {
      final clean = stripAnsi(chunk);
      buffer.write(clean);
      onChunk?.call(clean);
    });

    final stderrSub = session.stderr
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((chunk) {
      final clean = stripAnsi(chunk);
      buffer.write(clean);
      onChunk?.call(clean);
    });

    await session.done;
    await Future.wait([stdoutSub.cancel(), stderrSub.cancel()]);
    stopwatch.stop();

    return CommandExecutionResult(
      exitCode: controller.isAborted ? 130 : (session.exitCode ?? -1),
      output: buffer.toString().trimRight(),
      duration: stopwatch.elapsed,
      aborted: controller.isAborted,
    );
  }

  /// Collects comprehensive Linux server metrics in a single SSH round-trip.
  Future<ServerMetrics> fetchMetrics(VpsHost host, HostSecret secret) async {
    const probeScript = r'''
LC_ALL=C sh -c '
echo "HOST:$(hostname 2>/dev/null || echo unknown)"
echo "OS:$(. /etc/os-release 2>/dev/null && printf "%s" "$PRETTY_NAME" || uname -s)"
echo "KERNEL:$(uname -r 2>/dev/null || echo -)"
echo "ARCH:$(uname -m 2>/dev/null || echo -)"
echo "CORES:$(nproc 2>/dev/null || echo 1)"
echo "UPTIME:$(uptime -p 2>/dev/null || uptime | sed "s/.*up //;s/,.*//")"
echo "LOAD:$(cut -d" " -f1-3 /proc/loadavg 2>/dev/null || echo 0 0 0)"
echo "CPU:$(awk -v RS="" "{split(\$0,a,\"\n\"); print a[1]}" /proc/stat 2>/dev/null | awk "{u=\$2+\$4; t=\$2+\$4+\$5; if(t>0) printf \"%.1f\", u*100/t; else print 0}")"
echo "MEM:$(free -m 2>/dev/null | awk "/^Mem:/{print \$3\" \"\$2}" || echo "0 0")"
echo "SWAP:$(free -m 2>/dev/null | awk "/^Swap:/{print \$3\" \"\$2}" || echo "0 0")"
echo "DISK:$(df -h / 2>/dev/null | awk "NR==2{print \$3\" \"\$2\" \"\$5}" || echo "0 0 0%")"
echo "NET:$(awk "NR>2 && \$1 !~ /^lo:/{rx+=\$2; tx+=\$10} END{printf \"%.0f %.0f\", rx, tx}" /proc/net/dev 2>/dev/null || echo "0 0")"
echo "TCP:$(ss -tan state established 2>/dev/null | tail -n +2 | wc -l || echo 0)"
echo "PROCS:$(ps -e --no-headers 2>/dev/null | wc -l || echo 0)"
echo "DOCKER:$(command -v docker >/dev/null 2>&1 && printf "%s %s" "$(docker ps -q 2>/dev/null | wc -l)" "$(docker ps -aq 2>/dev/null | wc -l)" || echo "0 0")"
echo "TOP:$(ps -eo comm,%cpu,%mem --sort=-%mem 2>/dev/null | awk "NR>1 && NR<=4{printf \"%s (CPU %s%% · MEM %s%%)||\", \$1, \$2, \$3}")"
'
''';

    final res = await runCommand(
      host: host,
      secret: secret,
      command: probeScript,
    );

    final map = <String, String>{};
    for (final line in const LineSplitter().convert(res.output)) {
      final idx = line.indexOf(':');
      if (idx > 0) {
        map[line.substring(0, idx).trim()] = line.substring(idx + 1).trim();
      }
    }

    final memParts = (map['MEM'] ?? '0 0').split(RegExp(r'\s+'));
    final memUsed = memParts.isNotEmpty ? int.tryParse(memParts[0]) ?? 0 : 0;
    final memTotal = memParts.length > 1 ? int.tryParse(memParts[1]) ?? 0 : 0;

    final swapParts = (map['SWAP'] ?? '0 0').split(RegExp(r'\s+'));
    final swapUsed = swapParts.isNotEmpty ? int.tryParse(swapParts[0]) ?? 0 : 0;
    final swapTotal = swapParts.length > 1 ? int.tryParse(swapParts[1]) ?? 0 : 0;

    final diskParts = (map['DISK'] ?? '0 0 0%').split(RegExp(r'\s+'));
    final diskUsed = diskParts.isNotEmpty ? diskParts[0] : '-';
    final diskTotal = diskParts.length > 1 ? diskParts[1] : '-';
    final diskPctRaw =
        diskParts.length > 2 ? diskParts[2].replaceAll('%', '') : '0';
    final diskPct = ((double.tryParse(diskPctRaw) ?? 0) / 100.0).clamp(0.0, 1.0);

    final netParts = (map['NET'] ?? '0 0').split(RegExp(r'\s+'));
    final rxBytes = netParts.isNotEmpty ? int.tryParse(netParts[0]) ?? 0 : 0;
    final txBytes = netParts.length > 1 ? int.tryParse(netParts[1]) ?? 0 : 0;

    final dockerParts = (map['DOCKER'] ?? '0 0').trim().split(RegExp(r'\s+'));
    final dockerRunning =
        dockerParts.isNotEmpty ? int.tryParse(dockerParts[0]) ?? 0 : 0;
    final dockerTotal =
        dockerParts.length > 1 ? int.tryParse(dockerParts[1]) ?? 0 : dockerRunning;

    final cpuVal =
        ((double.tryParse(map['CPU'] ?? '0') ?? 0) / 100.0).clamp(0.0, 1.0);

    final topList = (map['TOP'] ?? '')
        .split('||')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return ServerMetrics(
      hostname: map['HOST'] ?? host.name,
      osName: map['OS'] ?? '-',
      kernel: map['KERNEL'] ?? '-',
      arch: map['ARCH'] ?? '-',
      cpuCores: int.tryParse((map['CORES'] ?? '1').trim()) ?? 1,
      uptime: map['UPTIME'] ?? '-',
      loadAvg: map['LOAD'] ?? '-',
      cpuPercent: cpuVal,
      memUsedMb: memUsed,
      memTotalMb: memTotal,
      swapUsedMb: swapUsed,
      swapTotalMb: swapTotal,
      diskUsedLabel: diskUsed,
      diskTotalLabel: diskTotal,
      diskPercent: diskPct,
      rxBytes: rxBytes,
      txBytes: txBytes,
      tcpEstablished: int.tryParse((map['TCP'] ?? '0').trim()) ?? 0,
      processCount: int.tryParse((map['PROCS'] ?? '0').trim()) ?? 0,
      dockerRunning: dockerRunning,
      dockerTotal: dockerTotal,
      latencyMs: res.duration.inMilliseconds,
      topProcesses: topList,
      capturedAt: DateTime.now(),
    );
  }

  /// Lists all Docker containers on the remote VPS.
  Future<List<DockerContainerInfo>> fetchDockerContainers(
    VpsHost host,
    HostSecret secret,
  ) async {
    const cmd =
        r'''LC_ALL=C sh -c 'command -v docker >/dev/null 2>&1 || { echo "__NO_DOCKER__"; exit 0; }; docker ps -a --format "{{.ID}}||{{.Names}}||{{.Image}}||{{.State}}||{{.Status}}||{{.Ports}}"' ''';
    final res = await runCommand(host: host, secret: secret, command: cmd);
    if (res.output.contains('__NO_DOCKER__')) {
      throw StateError('该主机未安装 Docker 或当前用户无 docker 执行权限');
    }
    final list = <DockerContainerInfo>[];
    for (final line in const LineSplitter().convert(res.output)) {
      if (line.trim().isEmpty) continue;
      final parts = line.split('||');
      if (parts.length < 5) continue;
      list.add(
        DockerContainerInfo(
          id: parts[0].trim(),
          name: parts[1].trim(),
          image: parts[2].trim(),
          state: parts[3].trim(),
          status: parts[4].trim(),
          ports: parts.length > 5 ? parts[5].trim() : '',
        ),
      );
    }
    list.sort((a, b) => (b.isRunning ? 1 : 0).compareTo(a.isRunning ? 1 : 0));
    return list;
  }

  /// Probes common proxy, web, and user-watched systemd services.
  Future<List<SystemServiceInfo>> fetchWatchedServices(
    VpsHost host,
    HostSecret secret,
    List<String> serviceNames,
  ) async {
    if (serviceNames.isEmpty) return const [];
    final safeNames = serviceNames
        .map((s) => s.trim())
        .where((s) => RegExp(r'^[a-zA-Z0-9._@-]+$').hasMatch(s))
        .toList();
    if (safeNames.isEmpty) return const [];

    final joined = safeNames.join(' ');
    final cmd =
        'LC_ALL=C sh -c \'for s in $joined; do '
        'load=\$(systemctl show -p LoadState --value "\$s" 2>/dev/null); '
        'if [ "\$load" = "loaded" ]; then '
        'act=\$(systemctl show -p ActiveState --value "\$s" 2>/dev/null); '
        'sub=\$(systemctl show -p SubState --value "\$s" 2>/dev/null); '
        'desc=\$(systemctl show -p Description --value "\$s" 2>/dev/null); '
        'echo "\$s||\$act||\$sub||\$desc"; '
        'fi; done\'';

    final res = await runCommand(host: host, secret: secret, command: cmd);
    final list = <SystemServiceInfo>[];
    for (final line in const LineSplitter().convert(res.output)) {
      if (line.trim().isEmpty) continue;
      final parts = line.split('||');
      if (parts.length < 3) continue;
      list.add(
        SystemServiceInfo(
          name: parts[0].trim(),
          activeState: parts[1].trim(),
          subState: parts[2].trim(),
          description: parts.length > 3 ? parts[3].trim() : '',
        ),
      );
    }
    return list;
  }

  void disconnect(String hostId) {
    final client = _clients.remove(hostId);
    _activeEndpoints.remove(hostId);
    client?.close();
  }

  void disconnectAll() {
    for (final client in _clients.values) {
      client.close();
    }
    _clients.clear();
    _activeEndpoints.clear();
  }
}
