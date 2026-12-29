import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_pilot/core/models/host_snapshot.dart';
import 'package:vps_pilot/core/models/server_metrics.dart';
import 'package:vps_pilot/core/models/vps_host.dart';
import 'package:vps_pilot/core/ssh/ssh_pool.dart';
import 'package:vps_pilot/core/state/app_providers.dart';
import 'package:vps_pilot/core/storage/app_storage.dart';

const _host = VpsHost(id: 'h1', name: 'hk-1', host: '192.0.2.10');

ServerMetrics _metrics(String hostname, {int latencyMs = 10}) => ServerMetrics(
      hostname: hostname,
      uptime: '1 hour',
      loadAvg: '0.10 0.10 0.10',
      cpuPercent: 0.1,
      memUsedMb: 100,
      memTotalMb: 1000,
      diskUsedLabel: '1G',
      diskTotalLabel: '10G',
      diskPercent: 0.1,
      dockerRunning: 0,
      capturedAt: DateTime(2026, 1, 1),
      latencyMs: latencyMs,
    );

class _FakeStorage extends AppStorage {
  @override
  Future<HostSecret> loadHostSecret(String hostId) async => const HostSecret();

  @override
  Future<OpsStats> loadOpsStats() async => const OpsStats();

  @override
  Future<void> saveOpsStats(OpsStats stats) async {}
}

class _FakeSshPool extends SshPool {
  Future<ServerMetrics> Function(VpsHost host, int call)? onFetchMetrics;
  Future<CommandExecutionResult> Function(
    VpsHost host,
    String command,
    void Function(String chunk)? onChunk,
  )? onRunCommand;
  int fetchCount = 0;

  @override
  Future<ServerMetrics> fetchMetrics(VpsHost host, HostSecret secret) {
    fetchCount++;
    return onFetchMetrics!(host, fetchCount);
  }

  @override
  Future<CommandExecutionResult> runCommand({
    required VpsHost host,
    required HostSecret secret,
    required String command,
    void Function(String chunk)? onChunk,
    void Function(RunningCommandController controller)? onStarted,
  }) {
    return onRunCommand!(host, command, onChunk);
  }
}

ProviderContainer _container(_FakeSshPool pool) {
  final container = ProviderContainer(
    overrides: [
      appStorageProvider.overrideWithValue(_FakeStorage()),
      sshPoolProvider.overrideWithValue(pool),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('MetricsMapNotifier refresh behavior', () {
    test('keeps the previous reading visible while re-probing', () async {
      final pool = _FakeSshPool();
      final second = Completer<ServerMetrics>();
      pool.onFetchMetrics = (host, call) => call == 1
          ? Future.value(_metrics('first', latencyMs: 11))
          : second.future;
      final container = _container(pool);

      final notifier = container.read(metricsMapProvider.notifier);
      await notifier.refreshHost(_host);
      expect(
        container.read(metricsMapProvider)[_host.id]!.value!.hostname,
        'first',
      );

      final inFlight = notifier.refreshHost(_host);

      // The old reading stays on screen; no loading placeholder replaces it.
      final duringRefresh = container.read(metricsMapProvider)[_host.id]!;
      expect(duringRefresh.hasValue, isTrue);
      expect(duringRefresh.isLoading, isFalse);
      expect(duringRefresh.value!.hostname, 'first');
      // ...while the refreshing flag drives the subtle progress indicator.
      expect(container.read(metricsRefreshingProvider), {_host.id});

      second.complete(_metrics('second', latencyMs: 22));
      await inFlight;

      final after = container.read(metricsMapProvider)[_host.id]!;
      expect(after.value!.hostname, 'second');
      expect(container.read(metricsRefreshingProvider), isEmpty);
    });

    test('first probe of a host still shows the loading state', () async {
      final pool = _FakeSshPool();
      final pending = Completer<ServerMetrics>();
      pool.onFetchMetrics = (host, call) => pending.future;
      final container = _container(pool);

      final probe = container.read(metricsMapProvider.notifier).refreshHost(_host);
      expect(container.read(metricsMapProvider)[_host.id]!.isLoading, isTrue);
      expect(container.read(metricsRefreshingProvider), isEmpty);

      pending.complete(_metrics('first'));
      await probe;
      expect(
        container.read(metricsMapProvider)[_host.id]!.value!.hostname,
        'first',
      );
    });

    test('an older slower probe never overwrites a newer result', () async {
      final pool = _FakeSshPool();
      final older = Completer<ServerMetrics>();
      final newer = Completer<ServerMetrics>();
      pool.onFetchMetrics = (host, call) => call == 1 ? older.future : newer.future;
      final container = _container(pool);

      final notifier = container.read(metricsMapProvider.notifier);
      final firstProbe = notifier.refreshHost(_host);
      final secondProbe = notifier.refreshHost(_host);

      newer.complete(_metrics('newer'));
      await secondProbe;
      older.complete(_metrics('older'));
      await firstProbe;

      expect(
        container.read(metricsMapProvider)[_host.id]!.value!.hostname,
        'newer',
      );
      expect(container.read(metricsRefreshingProvider), isEmpty);
    });
  });

  group('ExecutionLogsNotifier output batching', () {
    test('coalesces streamed chunks and keeps the full output', () async {
      final pool = _FakeSshPool();
      pool.onRunCommand = (host, command, onChunk) async {
        for (var i = 0; i < 200; i++) {
          onChunk!('line $i\n');
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
        for (var i = 200; i < 400; i++) {
          onChunk!('line $i\n');
        }
        return const CommandExecutionResult(
          exitCode: 0,
          output: '',
          duration: Duration(milliseconds: 200),
        );
      };
      final container = _container(pool);

      var notifications = 0;
      container.listen(executionLogsProvider, (_, __) => notifications++);

      final entry =
          await container.read(executionLogsProvider.notifier).runRawCommand(
                host: _host,
                commandId: 'c1',
                title: 'echo',
                shellCommand: 'echo lines',
              );

      expect(entry.isRunning, isFalse);
      expect(entry.exitCode, 0);
      expect(entry.output, contains('line 0\n'));
      expect(entry.output, contains('line 399\n'));
      // 400 chunks must not mean 400 state updates.
      expect(notifications, greaterThan(0));
      expect(notifications, lessThan(10));
    });
  });
}
