import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/app_settings.dart';
import '../models/host_snapshot.dart';
import '../models/port_forward_rule.dart';
import '../models/quick_command.dart';
import '../models/server_metrics.dart';
import '../models/service_models.dart';
import '../models/vps_host.dart';
import '../services/update_service.dart';
import '../ssh/proxy_ssh_socket.dart';
import '../ssh/ssh_pool.dart';
import '../ssh/tunnel_manager.dart';
import '../storage/app_storage.dart';

final appStorageProvider = Provider<AppStorage>((ref) => AppStorage());

class SettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    return ref.read(appStorageProvider).loadSettings();
  }

  Future<void> updateSettings(AppSettings Function(AppSettings s) updater) async {
    final current = state.value ?? const AppSettings();
    final next = updater(current);
    await ref.read(appStorageProvider).saveSettings(next);
    state = AsyncData(next);
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class AvailableUpdateNotifier extends Notifier<ReleaseInfo?> {
  @override
  ReleaseInfo? build() => null;

  void setRelease(ReleaseInfo? release) => state = release;
}

final availableUpdateProvider =
    NotifierProvider<AvailableUpdateNotifier, ReleaseInfo?>(
  AvailableUpdateNotifier.new,
);

final sshPoolProvider = Provider<SshPool>((ref) {
  final pool = SshPool();
  void applySettings(AppSettings s) {
    pool.updateNetworkConfig(
      proxy: SshProxyConfig(
        mode: s.proxyMode,
        host: s.proxyHost,
        port: s.proxyPort,
        bypassPrivate: s.proxyBypassPrivate,
      ),
      timeout: Duration(seconds: s.sshTimeoutSeconds),
    );
  }

  final initial = ref.read(settingsProvider).value;
  if (initial != null) applySettings(initial);

  ref.listen<AsyncValue<AppSettings>>(settingsProvider, (_, next) {
    final s = next.value;
    if (s != null) applySettings(s);
  });

  ref.onDispose(pool.disconnectAll);
  return pool;
});

final tunnelManagerProvider = Provider<TunnelManager>((ref) {
  final manager = TunnelManager();
  ref.onDispose(() {
    manager.stopAll();
  });
  return manager;
});

class PortForwardsNotifier extends AsyncNotifier<List<PortForwardRule>> {
  @override
  Future<List<PortForwardRule>> build() async {
    return ref.read(appStorageProvider).loadPortForwards();
  }

  Future<void> upsertRule(PortForwardRule rule) async {
    final storage = ref.read(appStorageProvider);
    final current = [...(state.value ?? const <PortForwardRule>[])];
    final idx = current.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      current[idx] = rule;
    } else {
      current.insert(0, rule);
    }
    await storage.savePortForwards(current);
    state = AsyncData(current);
  }

  Future<void> deleteRule(String id) async {
    await ref.read(tunnelStatesProvider.notifier).stopTunnel(id);
    final storage = ref.read(appStorageProvider);
    final current = (state.value ?? const <PortForwardRule>[])
        .where((r) => r.id != id)
        .toList();
    await storage.savePortForwards(current);
    state = AsyncData(current);
  }
}

final portForwardsProvider =
    AsyncNotifierProvider<PortForwardsNotifier, List<PortForwardRule>>(
  PortForwardsNotifier.new,
);

class TunnelStatesNotifier extends Notifier<Map<String, TunnelRuntimeState>> {
  @override
  Map<String, TunnelRuntimeState> build() => const {};

  void _update(
    String ruleId,
    TunnelRuntimeState Function(TunnelRuntimeState current) updater,
  ) {
    final cur = state[ruleId] ?? const TunnelRuntimeState();
    state = {...state, ruleId: updater(cur)};
  }

  Future<void> startTunnel(PortForwardRule rule, VpsHost host) async {
    _update(
      rule.id,
      (s) => s.copyWith(isStarting: true, hostId: host.id, clearError: true),
    );
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final pool = ref.read(sshPoolProvider);
      final boundPort = await ref.read(tunnelManagerProvider).start(
            rule: rule,
            host: host,
            secret: secret,
            sshPool: pool,
            onConnectionCountChanged: (count) {
              _update(rule.id, (s) => s.copyWith(activeConnections: count));
            },
            onRuntimeError: (err) {
              _update(rule.id, (s) => s.copyWith(error: err));
            },
            onClosed: () {
              _update(
                rule.id,
                (s) => s.copyWith(
                  isRunning: false,
                  isStarting: false,
                  clearBoundPort: true,
                  activeConnections: 0,
                ),
              );
            },
          );
      _update(
        rule.id,
        (s) => s.copyWith(
          isRunning: true,
          isStarting: false,
          hostId: host.id,
          boundLocalPort: boundPort,
          clearError: true,
        ),
      );
    } catch (e) {
      _update(
        rule.id,
        (s) => s.copyWith(
          isRunning: false,
          isStarting: false,
          error: e.toString(),
        ),
      );
    }
  }

  Future<void> stopTunnel(String ruleId) async {
    await ref.read(tunnelManagerProvider).stop(ruleId);
    _update(
      ruleId,
      (s) => s.copyWith(
        isRunning: false,
        isStarting: false,
        clearBoundPort: true,
        activeConnections: 0,
        clearError: true,
      ),
    );
  }
}

final tunnelStatesProvider =
    NotifierProvider<TunnelStatesNotifier, Map<String, TunnelRuntimeState>>(
  TunnelStatesNotifier.new,
);

class HostsNotifier extends AsyncNotifier<List<VpsHost>> {
  @override
  Future<List<VpsHost>> build() async {
    return ref.read(appStorageProvider).loadHosts();
  }

  Future<void> upsertHost(VpsHost host, {HostSecret? secret}) async {
    final storage = ref.read(appStorageProvider);
    final current = [...(state.value ?? const <VpsHost>[])];
    final idx = current.indexWhere((h) => h.id == host.id);
    if (idx >= 0) {
      current[idx] = host;
    } else {
      current.add(host);
    }
    await storage.saveHosts(current);
    if (secret != null) {
      await storage.saveHostSecret(host.id, secret);
    }
    ref.read(sshPoolProvider).disconnect(host.id);
    state = AsyncData(current);
  }

  Future<int> importHosts(List<VpsHost> incoming) async {
    final storage = ref.read(appStorageProvider);
    final current = [...(state.value ?? const <VpsHost>[])];
    var added = 0;
    for (final host in incoming) {
      final exists = current.any(
        (h) =>
            h.host == host.host &&
            h.port == host.port &&
            h.username == host.username,
      );
      if (!exists) {
        current.add(host);
        added++;
      }
    }
    await storage.saveHosts(current);
    state = AsyncData(current);
    return added;
  }

  Future<void> deleteHost(String hostId) async {
    final storage = ref.read(appStorageProvider);
    final current =
        (state.value ?? const <VpsHost>[]).where((h) => h.id != hostId).toList();
    await storage.saveHosts(current);
    await storage.deleteHostSecret(hostId);
    ref.read(sshPoolProvider).disconnect(hostId);
    state = AsyncData(current);
  }
}

final hostsProvider =
    AsyncNotifierProvider<HostsNotifier, List<VpsHost>>(HostsNotifier.new);

class CommandsNotifier extends AsyncNotifier<List<QuickCommand>> {
  @override
  Future<List<QuickCommand>> build() async {
    return ref.read(appStorageProvider).loadCommands();
  }

  Future<void> upsertCommand(QuickCommand command) async {
    final storage = ref.read(appStorageProvider);
    final current = [...(state.value ?? const <QuickCommand>[])];
    final idx = current.indexWhere((c) => c.id == command.id);
    if (idx >= 0) {
      current[idx] = command;
    } else {
      current.insert(0, command);
    }
    await storage.saveCommands(current);
    state = AsyncData(current);
  }

  Future<void> deleteCommand(String id) async {
    final storage = ref.read(appStorageProvider);
    final current = (state.value ?? const <QuickCommand>[])
        .where((c) => c.id != id)
        .toList();
    await storage.saveCommands(current);
    state = AsyncData(current);
  }

  Future<void> togglePin(String id) async {
    final current = [...(state.value ?? const <QuickCommand>[])];
    final idx = current.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    current[idx] = current[idx].copyWith(pinned: !current[idx].pinned);
    await ref.read(appStorageProvider).saveCommands(current);
    state = AsyncData(current);
  }

  Future<int> importCommands(List<QuickCommand> incoming) async {
    final storage = ref.read(appStorageProvider);
    final current = [...(state.value ?? const <QuickCommand>[])];
    var added = 0;
    for (final cmd in incoming) {
      final exists = current.any((c) => c.id == cmd.id);
      if (!exists) {
        current.add(cmd);
        added++;
      }
    }
    await storage.saveCommands(current);
    state = AsyncData(current);
    return added;
  }
}

final commandsProvider =
    AsyncNotifierProvider<CommandsNotifier, List<QuickCommand>>(
  CommandsNotifier.new,
);

/// Remembers last-used template variables per `(hostId, commandId)`.
class ParamMemoryNotifier
    extends AsyncNotifier<Map<String, Map<String, String>>> {
  @override
  Future<Map<String, Map<String, String>>> build() async {
    return ref.read(appStorageProvider).loadParamMemory();
  }

  static String keyOf(String hostId, String commandId) => '$hostId::$commandId';

  Map<String, String> getSaved(String hostId, String commandId) {
    final map = state.value;
    if (map == null) return const {};
    return map[keyOf(hostId, commandId)] ?? const {};
  }

  Future<void> save(
    String hostId,
    String commandId,
    Map<String, String> values,
  ) async {
    final current = {
      ...(state.value ?? const <String, Map<String, String>>{}),
      keyOf(hostId, commandId): {...values},
    };
    await ref.read(appStorageProvider).saveParamMemory(current);
    state = AsyncData(current);
  }
}

final paramMemoryProvider = AsyncNotifierProvider<ParamMemoryNotifier,
    Map<String, Map<String, String>>>(
  ParamMemoryNotifier.new,
);

class SelectedHostIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? hostId) => state = hostId;
}

final selectedHostIdProvider =
    NotifierProvider<SelectedHostIdNotifier, String?>(
  SelectedHostIdNotifier.new,
);

/// Host ids whose metrics are currently being re-probed while a previous
/// reading is still on screen. Kept apart from [metricsMapProvider] so a
/// refresh never downgrades the last good reading to a loading placeholder.
class MetricsRefreshingNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void mark(String hostId, bool refreshing) {
    final has = state.contains(hostId);
    if (refreshing == has) return;
    state = refreshing
        ? {...state, hostId}
        : ({...state}..remove(hostId));
  }
}

final metricsRefreshingProvider =
    NotifierProvider<MetricsRefreshingNotifier, Set<String>>(
  MetricsRefreshingNotifier.new,
);

class MetricsMapNotifier
    extends Notifier<Map<String, AsyncValue<ServerMetrics>>> {
  /// Monotonic per-host request counter so an older, slower SSH probe can
  /// never overwrite the result of a newer one.
  final Map<String, int> _requestSeq = {};

  @override
  Map<String, AsyncValue<ServerMetrics>> build() => const {};

  Future<void> refreshHost(VpsHost host) async {
    final token = (_requestSeq[host.id] ?? 0) + 1;
    _requestSeq[host.id] = token;

    // Keep the last good reading on screen while re-probing so the dashboard
    // doesn't flash back to loading placeholders on every auto-refresh tick.
    // Only a first probe (no reading yet) shows the loading state.
    final hasReading = state[host.id]?.hasValue == true;
    if (!hasReading) {
      state = {...state, host.id: const AsyncLoading<ServerMetrics>()};
    }
    final refreshing = ref.read(metricsRefreshingProvider.notifier);
    if (hasReading) refreshing.mark(host.id, true);
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final metrics =
          await ref.read(sshPoolProvider).fetchMetrics(host, secret);
      if (_requestSeq[host.id] != token) return;
      state = {...state, host.id: AsyncData(metrics)};
    } catch (e, st) {
      if (_requestSeq[host.id] != token) return;
      state = {...state, host.id: AsyncError(e, st)};
    } finally {
      if (hasReading && _requestSeq[host.id] == token) {
        refreshing.mark(host.id, false);
      }
    }
  }
}

final metricsMapProvider = NotifierProvider<MetricsMapNotifier,
    Map<String, AsyncValue<ServerMetrics>>>(
  MetricsMapNotifier.new,
);

class DockerMapNotifier
    extends Notifier<Map<String, AsyncValue<List<DockerContainerInfo>>>> {
  @override
  Map<String, AsyncValue<List<DockerContainerInfo>>> build() => const {};

  Future<void> refreshHost(VpsHost host) async {
    state = {...state, host.id: const AsyncLoading()};
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final list =
          await ref.read(sshPoolProvider).fetchDockerContainers(host, secret);
      state = {...state, host.id: AsyncData(list)};
    } catch (e, st) {
      state = {...state, host.id: AsyncError(e, st)};
    }
  }
}

final dockerMapProvider = NotifierProvider<DockerMapNotifier,
    Map<String, AsyncValue<List<DockerContainerInfo>>>>(
  DockerMapNotifier.new,
);

class WatchedServicesNotifier extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() async {
    return ref.read(appStorageProvider).loadWatchedServices();
  }

  Future<void> addService(String name) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return;
    final current = [...(state.value ?? AppStorage.defaultWatchedServices)];
    if (!current.contains(cleaned)) {
      current.insert(0, cleaned);
      await ref.read(appStorageProvider).saveWatchedServices(current);
      state = AsyncData(current);
    }
  }

  Future<void> removeService(String name) async {
    final current = (state.value ?? AppStorage.defaultWatchedServices)
        .where((s) => s != name)
        .toList();
    await ref.read(appStorageProvider).saveWatchedServices(current);
    state = AsyncData(current);
  }
}

final watchedServicesProvider =
    AsyncNotifierProvider<WatchedServicesNotifier, List<String>>(
  WatchedServicesNotifier.new,
);

class ServicesMapNotifier
    extends Notifier<Map<String, AsyncValue<List<SystemServiceInfo>>>> {
  @override
  Map<String, AsyncValue<List<SystemServiceInfo>>> build() => const {};

  Future<void> refreshHost(VpsHost host) async {
    state = {...state, host.id: const AsyncLoading()};
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final watched = ref.read(watchedServicesProvider).value ??
          AppStorage.defaultWatchedServices;
      final list = await ref
          .read(sshPoolProvider)
          .fetchWatchedServices(host, secret, watched);
      state = {...state, host.id: AsyncData(list)};
    } catch (e, st) {
      state = {...state, host.id: AsyncError(e, st)};
    }
  }
}

final servicesMapProvider = NotifierProvider<ServicesMapNotifier,
    Map<String, AsyncValue<List<SystemServiceInfo>>>>(
  ServicesMapNotifier.new,
);

class PortsMapNotifier
    extends Notifier<Map<String, AsyncValue<List<ListeningPortInfo>>>> {
  @override
  Map<String, AsyncValue<List<ListeningPortInfo>>> build() => const {};

  Future<void> refreshHost(VpsHost host) async {
    state = {...state, host.id: const AsyncLoading()};
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final list =
          await ref.read(sshPoolProvider).fetchListeningPorts(host, secret);
      state = {...state, host.id: AsyncData(list)};
    } catch (e, st) {
      state = {...state, host.id: AsyncError(e, st)};
    }
  }
}

final portsMapProvider = NotifierProvider<PortsMapNotifier,
    Map<String, AsyncValue<List<ListeningPortInfo>>>>(
  PortsMapNotifier.new,
);

class SpeedMapNotifier
    extends Notifier<Map<String, AsyncValue<NetworkSpeedReport>>> {
  @override
  Map<String, AsyncValue<NetworkSpeedReport>> build() => const {};

  Future<void> runForHost(VpsHost host, List<VpsHost> allHosts) async {
    state = {...state, host.id: const AsyncLoading()};
    try {
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final peers = allHosts
          .where((h) => h.id != host.id && h.host.trim().isNotEmpty)
          .take(4)
          .map((h) => ('节点 ${h.name}', h.host.trim()))
          .toList();
      final report = await ref
          .read(sshPoolProvider)
          .runSpeedTest(host, secret, extraTargets: peers);
      state = {...state, host.id: AsyncData(report)};
    } catch (e, st) {
      state = {...state, host.id: AsyncError(e, st)};
    }
  }
}

final speedMapProvider = NotifierProvider<SpeedMapNotifier,
    Map<String, AsyncValue<NetworkSpeedReport>>>(
  SpeedMapNotifier.new,
);

class OpsStatsNotifier extends AsyncNotifier<OpsStats> {
  @override
  Future<OpsStats> build() => ref.read(appStorageProvider).loadOpsStats();

  Future<void> recordCommandRun(String shellCommand) async {
    final lines = shellCommand
        .split(RegExp(r'[\n;&]+'))
        .where((s) => s.trim().isNotEmpty)
        .length
        .clamp(1, 20);
    final cur = state.value ?? const OpsStats();
    final next = cur.copyWith(
      commandsRun: cur.commandsRun + 1,
      linesSaved: cur.linesSaved + lines,
    );
    await ref.read(appStorageProvider).saveOpsStats(next);
    state = AsyncData(next);
  }

  Future<void> recordRaceRun() async {
    final cur = state.value ?? const OpsStats();
    final next = cur.copyWith(racesRun: cur.racesRun + 1);
    await ref.read(appStorageProvider).saveOpsStats(next);
    state = AsyncData(next);
  }

  Future<void> recordSnapshotTaken() async {
    final cur = state.value ?? const OpsStats();
    final next = cur.copyWith(snapshotsTaken: cur.snapshotsTaken + 1);
    await ref.read(appStorageProvider).saveOpsStats(next);
    state = AsyncData(next);
  }
}

final opsStatsProvider =
    AsyncNotifierProvider<OpsStatsNotifier, OpsStats>(OpsStatsNotifier.new);

class SnapshotsNotifier extends AsyncNotifier<List<HostSnapshot>> {
  static const _uuid = Uuid();

  @override
  Future<List<HostSnapshot>> build() =>
      ref.read(appStorageProvider).loadSnapshots();

  Future<HostSnapshot> captureHost(VpsHost host, {String? label}) async {
    final storage = ref.read(appStorageProvider);
    final secret = await storage.loadHostSecret(host.id);
    final pool = ref.read(sshPoolProvider);
    final watched = ref.read(watchedServicesProvider).value ??
        AppStorage.defaultWatchedServices;

    final metricsFuture = pool.fetchMetrics(host, secret);
    final portsFuture = pool.fetchListeningPorts(host, secret);
    final dockerFuture = pool
        .fetchDockerContainers(host, secret)
        .catchError((_) => const <DockerContainerInfo>[]);
    final servicesFuture = pool
        .fetchWatchedServices(host, secret, watched)
        .catchError((_) => const <SystemServiceInfo>[]);

    final metrics = await metricsFuture;
    final ports = await portsFuture;
    final containers = await dockerFuture;
    final services = await servicesFuture;

    final now = DateTime.now();
    final defaultLabel =
        '${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final snap = HostSnapshot(
      id: _uuid.v4(),
      hostId: host.id,
      label: (label != null && label.trim().isNotEmpty)
          ? label.trim()
          : defaultLabel,
      capturedAt: now,
      ports: ports
          .map(
            (p) =>
                '${p.protocol}:${p.port}${p.processName.isNotEmpty ? " (${p.processName})" : ""}',
          )
          .toList(),
      containers: {for (final c in containers) c.name: c.state},
      services: {for (final s in services) s.name: s.activeState},
      memUsedMb: metrics.memUsedMb,
      memTotalMb: metrics.memTotalMb,
      diskUsedLabel: '${metrics.diskUsedLabel}/${metrics.diskTotalLabel}',
      latencyMs: metrics.latencyMs,
    );

    final current = [snap, ...(state.value ?? const <HostSnapshot>[])];
    // Keep at most 15 snapshots per host.
    final counts = <String, int>{};
    final trimmed = <HostSnapshot>[];
    for (final s in current) {
      final c = counts[s.hostId] ?? 0;
      if (c < 15) {
        trimmed.add(s);
        counts[s.hostId] = c + 1;
      }
    }

    await storage.saveSnapshots(trimmed);
    state = AsyncData(trimmed);
    await ref.read(opsStatsProvider.notifier).recordSnapshotTaken();
    return snap;
  }

  Future<void> deleteSnapshot(String id) async {
    final current = (state.value ?? const <HostSnapshot>[])
        .where((s) => s.id != id)
        .toList();
    await ref.read(appStorageProvider).saveSnapshots(current);
    state = AsyncData(current);
  }
}

final snapshotsProvider =
    AsyncNotifierProvider<SnapshotsNotifier, List<HostSnapshot>>(
  SnapshotsNotifier.new,
);

class ExecutionLogEntry {
  const ExecutionLogEntry({
    required this.id,
    required this.hostId,
    required this.hostName,
    required this.commandId,
    required this.commandTitle,
    required this.renderedCommand,
    required this.startedAt,
    this.output = '',
    this.isRunning = true,
    this.aborted = false,
    this.exitCode,
    this.errorMessage,
  });

  final String id;
  final String hostId;
  final String hostName;
  final String commandId;
  final String commandTitle;
  final String renderedCommand;
  final DateTime startedAt;
  final String output;
  final bool isRunning;
  final bool aborted;
  final int? exitCode;
  final String? errorMessage;

  ExecutionLogEntry copyWith({
    String? output,
    bool? isRunning,
    bool? aborted,
    int? exitCode,
    String? errorMessage,
  }) {
    return ExecutionLogEntry(
      id: id,
      hostId: hostId,
      hostName: hostName,
      commandId: commandId,
      commandTitle: commandTitle,
      renderedCommand: renderedCommand,
      startedAt: startedAt,
      output: output ?? this.output,
      isRunning: isRunning ?? this.isRunning,
      aborted: aborted ?? this.aborted,
      exitCode: exitCode ?? this.exitCode,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class ExecutionLogsNotifier extends Notifier<List<ExecutionLogEntry>> {
  static const _uuid = Uuid();

  /// Output chunks arrive many times per second; coalescing them into a few
  /// state updates per second keeps the output console smooth during floods.
  static const _chunkFlushInterval = Duration(milliseconds: 60);
  final Map<String, RunningCommandController> _activeControllers = {};
  final Set<Timer> _flushTimers = {};

  @override
  List<ExecutionLogEntry> build() {
    ref.onDispose(() {
      for (final t in _flushTimers) {
        t.cancel();
      }
      _flushTimers.clear();
      for (final c in _activeControllers.values) {
        c.abort();
      }
      _activeControllers.clear();
    });
    return const [];
  }

  void abort(String entryId) {
    final ctrl = _activeControllers[entryId];
    ctrl?.abort();
  }

  Future<ExecutionLogEntry> runQuickCommand({
    required VpsHost host,
    required QuickCommand command,
    required Map<String, String> variables,
  }) async {
    if (variables.isNotEmpty) {
      await ref
          .read(paramMemoryProvider.notifier)
          .save(host.id, command.id, variables);
    }
    return runRawCommand(
      host: host,
      commandId: command.id,
      title: command.title,
      shellCommand: command.render(variables),
    );
  }

  Future<ExecutionLogEntry> runRawCommand({
    required VpsHost host,
    required String commandId,
    required String title,
    required String shellCommand,
  }) async {
    final entryId = _uuid.v4();
    final initial = ExecutionLogEntry(
      id: entryId,
      hostId: host.id,
      hostName: host.name,
      commandId: commandId,
      commandTitle: title,
      renderedCommand: shellCommand,
      startedAt: DateTime.now(),
    );

    state = [initial, ...state].take(40).toList();

    void updateEntry(ExecutionLogEntry Function(ExecutionLogEntry e) updater) {
      state = [
        for (final item in state)
          if (item.id == entryId) updater(item) else item,
      ];
    }

    // Batch streamed stdout/stderr chunks so a chatty command doesn't trigger
    // an app rebuild for every single packet.
    final pendingOutput = StringBuffer();
    Timer? flushTimer;

    void flushPendingOutput() {
      final timer = flushTimer;
      if (timer != null) {
        timer.cancel();
        _flushTimers.remove(timer);
        flushTimer = null;
      }
      if (pendingOutput.isEmpty) return;
      final delta = pendingOutput.toString();
      pendingOutput.clear();
      updateEntry((e) => e.copyWith(output: '${e.output}$delta'));
    }

    void enqueueOutput(String chunk) {
      if (chunk.isEmpty) return;
      pendingOutput.write(chunk);
      if (flushTimer != null) return;
      final timer = Timer(_chunkFlushInterval, flushPendingOutput);
      flushTimer = timer;
      _flushTimers.add(timer);
    }

    try {
      ref.read(opsStatsProvider.notifier).recordCommandRun(shellCommand);
      final secret = await ref.read(appStorageProvider).loadHostSecret(host.id);
      final res = await ref.read(sshPoolProvider).runCommand(
        host: host,
        secret: secret,
        command: shellCommand,
        onStarted: (ctrl) => _activeControllers[entryId] = ctrl,
        onChunk: enqueueOutput,
      );
      flushPendingOutput();
      updateEntry(
        (e) => e.copyWith(
          isRunning: false,
          aborted: res.aborted,
          exitCode: res.exitCode,
          output: res.output.isNotEmpty ? res.output : e.output,
        ),
      );
    } catch (e) {
      flushPendingOutput();
      updateEntry(
        (entry) => entry.copyWith(
          isRunning: false,
          exitCode: -1,
          errorMessage: e.toString(),
          output: entry.output.isEmpty ? e.toString() : '${entry.output}\n$e',
        ),
      );
    } finally {
      final timer = flushTimer;
      if (timer != null) {
        timer.cancel();
        _flushTimers.remove(timer);
        flushTimer = null;
      }
      _activeControllers.remove(entryId);
    }

    return state.firstWhere((e) => e.id == entryId);
  }

  void clear() => state = const [];
}

final executionLogsProvider =
    NotifierProvider<ExecutionLogsNotifier, List<ExecutionLogEntry>>(
  ExecutionLogsNotifier.new,
);
