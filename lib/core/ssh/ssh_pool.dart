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

  /// Parses `ss -tulpnH` output into structured [ListeningPortInfo] items.
  static List<ListeningPortInfo> parseListeningPortsOutput(String raw) {
    final result = <ListeningPortInfo>[];
    final seen = <String>{};
    final procRegex = RegExp(r'"([^"]+)",pid=(\d+)');

    for (final rawLine in const LineSplitter().convert(raw)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final cols = line.split(RegExp(r'\s+'));
      if (cols.length < 5) continue;

      final netid = cols[0].toLowerCase();
      if (!netid.startsWith('tcp') && !netid.startsWith('udp')) continue;
      final proto = netid.startsWith('udp') ? 'udp' : 'tcp';

      // Standard ss -tulpnH columns: Netid State Recv-Q Send-Q LocalAddress:Port PeerAddress:Port [Process]
      final localAddrPort = cols[4];
      final lastColon = localAddrPort.lastIndexOf(':');
      if (lastColon <= 0 || lastColon >= localAddrPort.length - 1) continue;

      final bindAddr = localAddrPort
          .substring(0, lastColon)
          .replaceAll('[', '')
          .replaceAll(']', '')
          .split('%')
          .first;
      final port = int.tryParse(localAddrPort.substring(lastColon + 1));
      if (port == null || port <= 0) continue;

      String procName = '';
      int? pid;
      final rest = cols.length > 6 ? cols.sublist(6).join(' ') : '';
      final m = procRegex.firstMatch(rest);
      if (m != null) {
        procName = m.group(1) ?? '';
        pid = int.tryParse(m.group(2) ?? '');
      }

      final dedupKey = '$proto|$bindAddr|$port';
      if (!seen.add(dedupKey)) continue;

      result.add(
        ListeningPortInfo(
          protocol: proto,
          bindAddress: bindAddr,
          port: port,
          processName: procName,
          pid: pid,
        ),
      );
    }

    result.sort((a, b) {
      final portCmp = a.port.compareTo(b.port);
      if (portCmp != 0) return portCmp;
      return a.protocol.compareTo(b.protocol);
    });
    return result;
  }

  /// Fetches listening TCP/UDP ports on the remote VPS.
  Future<List<ListeningPortInfo>> fetchListeningPorts(
    VpsHost host,
    HostSecret secret,
  ) async {
    const cmd =
        r'''LC_ALL=C sh -c 'sudo -n ss -tulpnH 2>/dev/null || ss -tulpnH 2>/dev/null || ss -tulpn 2>/dev/null | tail -n +2' ''';
    final res = await runCommand(host: host, secret: secret, command: cmd);
    return parseListeningPortsOutput(res.output);
  }

  /// Measures TCP connect latency from this local device to the VPS.
  Future<LocalTcpPingResult> pingHostTcp(
    VpsHost host, {
    int attempts = 4,
  }) async {
    final ep = _activeEndpoints[host.id] ?? host.candidateEndpoints().first;
    final samples = <int>[];

    for (var i = 0; i < attempts; i++) {
      final sw = Stopwatch()..start();
      SSHSocket? s;
      try {
        s = await ProxySshSocket.connect(
          ep.host,
          ep.port,
          proxy: _proxyConfig,
          timeout: const Duration(seconds: 4),
        );
        sw.stop();
        samples.add(sw.elapsedMilliseconds);
      } catch (_) {
        sw.stop();
      } finally {
        s?.destroy();
      }
      if (i < attempts - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }

    return LocalTcpPingResult(
      endpoint: ep.label,
      samplesMs: samples,
      attempts: attempts,
    );
  }

  /// Runs a lightweight agentless bandwidth, exit-IP, and outbound latency
  /// benchmark on the remote VPS using built-in `curl` and `ping`.
  Future<NetworkSpeedReport> runSpeedTest(
    VpsHost host,
    HostSecret secret, {
    List<(String label, String target)> extraTargets = const [],
  }) async {
    final localPingFuture = pingHostTcp(host, attempts: 4);

    final targets = <(String, String)>[
      ('Cloudflare', '1.1.1.1'),
      ('Google DNS', '8.8.8.8'),
      ('阿里 DNS', '223.5.5.5'),
      ('腾讯 DNS', '119.29.29.29'),
      ...extraTargets,
    ];

    final targetLines = targets
        .where((t) => RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(t.$2))
        .map((t) => '${t.$1}|${t.$2}')
        .join('\n');

    final script = '''
LC_ALL=C sh -c '
DL=\$(curl -4 -sS -m 20 -o /dev/null -w "%{speed_download} %{time_starttransfer}" "https://speed.cloudflare.com/__down?bytes=25000000" 2>/dev/null || echo "0 0")
echo "DL:\$DL"

UL=\$(dd if=/dev/zero bs=1M count=5 2>/dev/null | curl -4 -sS -m 20 -o /dev/null -w "%{speed_upload}" -X POST --data-binary @- "https://speed.cloudflare.com/__up" 2>/dev/null || echo "0")
echo "UL:\$UL"

IPINFO=\$(curl -4 -sS -m 8 "https://ipinfo.io/json" 2>/dev/null | tr "\\n" " ")
echo "IPINFO:\$IPINFO"

cat << "EOF_TARGETS" | while IFS="|" read -r LABEL TARGET; do
  [ -z "\$TARGET" ] && continue
  OUT=\$(ping -c 3 -W 2 -i 0.2 "\$TARGET" 2>/dev/null || ping -c 3 -W 2 "\$TARGET" 2>/dev/null || true)
  LOSS=\$(printf "%s" "\$OUT" | grep -oE "[0-9]+% packet loss" | head -n 1 | grep -oE "[0-9]+" || echo "100")
  AVG=\$(printf "%s" "\$OUT" | awk -F"/" "/rtt|round-trip/{print \\\$5}" | head -n 1)
  echo "PING:\$LABEL||\$TARGET||\$AVG||\$LOSS"
done
$targetLines
EOF_TARGETS
'
''';

    final res = await runCommand(host: host, secret: secret, command: script);
    final localPing = await localPingFuture;
    return parseSpeedTestOutput(res.output, localPing: localPing);
  }

  /// Parses the structured output from [runSpeedTest].
  static NetworkSpeedReport parseSpeedTestOutput(
    String raw, {
    LocalTcpPingResult? localPing,
  }) {
    double? downloadMbps;
    double? uploadMbps;
    int? ttfbMs;
    String exitIp = '-';
    String exitLocation = '-';
    String exitOrg = '-';
    final latencies = <LatencyTargetResult>[];

    for (final line in const LineSplitter().convert(raw)) {
      if (line.startsWith('DL:')) {
        final parts = line.substring(3).trim().split(RegExp(r'\s+'));
        final bytesPerSec =
            parts.isNotEmpty ? double.tryParse(parts[0]) ?? 0 : 0.0;
        if (bytesPerSec > 0) {
          downloadMbps = (bytesPerSec * 8) / 1000000.0;
        }
        if (parts.length > 1) {
          final ttfbSec = double.tryParse(parts[1]) ?? 0;
          if (ttfbSec > 0) ttfbMs = (ttfbSec * 1000).round();
        }
      } else if (line.startsWith('UL:')) {
        final bytesPerSec = double.tryParse(line.substring(3).trim()) ?? 0;
        if (bytesPerSec > 0) {
          uploadMbps = (bytesPerSec * 8) / 1000000.0;
        }
      } else if (line.startsWith('IPINFO:')) {
        final rawJson = line.substring(7).trim();
        if (rawJson.startsWith('{')) {
          try {
            final map = jsonDecode(rawJson) as Map<String, dynamic>;
            exitIp = (map['ip'] as String?)?.trim() ?? '-';
            final city = (map['city'] as String?)?.trim() ?? '';
            final region = (map['region'] as String?)?.trim() ?? '';
            final country = (map['country'] as String?)?.trim() ?? '';
            final locParts = [city, region, country]
                .where((s) => s.isNotEmpty)
                .toList();
            if (locParts.isNotEmpty) {
              exitLocation = locParts.join(', ');
            }
            exitOrg = (map['org'] as String?)?.trim() ?? '-';
          } catch (_) {}
        }
      } else if (line.startsWith('PING:')) {
        final parts = line.substring(5).split('||');
        if (parts.length >= 4) {
          latencies.add(
            LatencyTargetResult(
              label: parts[0].trim(),
              target: parts[1].trim(),
              avgMs: double.tryParse(parts[2].trim()),
              lossPercent: int.tryParse(parts[3].trim()) ?? 0,
            ),
          );
        }
      }
    }

    return NetworkSpeedReport(
      downloadMbps: downloadMbps,
      uploadMbps: uploadMbps,
      ttfbMs: ttfbMs,
      exitIp: exitIp,
      exitLocation: exitLocation,
      exitOrg: exitOrg,
      localPing: localPing,
      latencyTargets: latencies,
      capturedAt: DateTime.now(),
    );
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
