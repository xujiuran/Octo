class OpsStats {
  const OpsStats({
    this.commandsRun = 0,
    this.linesSaved = 0,
    this.racesRun = 0,
    this.snapshotsTaken = 0,
  });

  final int commandsRun;
  final int linesSaved;
  final int racesRun;
  final int snapshotsTaken;

  OpsStats copyWith({
    int? commandsRun,
    int? linesSaved,
    int? racesRun,
    int? snapshotsTaken,
  }) {
    return OpsStats(
      commandsRun: commandsRun ?? this.commandsRun,
      linesSaved: linesSaved ?? this.linesSaved,
      racesRun: racesRun ?? this.racesRun,
      snapshotsTaken: snapshotsTaken ?? this.snapshotsTaken,
    );
  }

  Map<String, dynamic> toJson() => {
        'commandsRun': commandsRun,
        'linesSaved': linesSaved,
        'racesRun': racesRun,
        'snapshotsTaken': snapshotsTaken,
      };

  factory OpsStats.fromJson(Map<String, dynamic> json) => OpsStats(
        commandsRun: (json['commandsRun'] as num?)?.toInt() ?? 0,
        linesSaved: (json['linesSaved'] as num?)?.toInt() ?? 0,
        racesRun: (json['racesRun'] as num?)?.toInt() ?? 0,
        snapshotsTaken: (json['snapshotsTaken'] as num?)?.toInt() ?? 0,
      );
}

class HostSnapshot {
  const HostSnapshot({
    required this.id,
    required this.hostId,
    required this.label,
    required this.capturedAt,
    required this.ports,
    required this.containers,
    required this.services,
    this.memUsedMb = 0,
    this.memTotalMb = 0,
    this.diskUsedLabel = '-',
    this.latencyMs = 0,
  });

  final String id;
  final String hostId;
  final String label;
  final DateTime capturedAt;

  /// Canonical strings like `tcp:443 (xray)` or `tcp:8080 (glance)`.
  final List<String> ports;

  /// Map of `containerName -> state` (e.g. `running` / `exited`).
  final Map<String, String> containers;

  /// Map of `serviceName -> activeState` (e.g. `active` / `inactive`).
  final Map<String, String> services;

  final int memUsedMb;
  final int memTotalMb;
  final String diskUsedLabel;
  final int latencyMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'hostId': hostId,
        'label': label,
        'capturedAt': capturedAt.toIso8601String(),
        'ports': ports,
        'containers': containers,
        'services': services,
        'memUsedMb': memUsedMb,
        'memTotalMb': memTotalMb,
        'diskUsedLabel': diskUsedLabel,
        'latencyMs': latencyMs,
      };

  factory HostSnapshot.fromJson(Map<String, dynamic> json) {
    return HostSnapshot(
      id: json['id'] as String,
      hostId: json['hostId'] as String,
      label: json['label'] as String? ?? '快照',
      capturedAt: DateTime.tryParse(json['capturedAt'] as String? ?? '') ??
          DateTime.now(),
      ports: (json['ports'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      containers: (json['containers'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          const {},
      services: (json['services'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          const {},
      memUsedMb: (json['memUsedMb'] as num?)?.toInt() ?? 0,
      memTotalMb: (json['memTotalMb'] as num?)?.toInt() ?? 0,
      diskUsedLabel: json['diskUsedLabel'] as String? ?? '-',
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class SnapshotDiff {
  const SnapshotDiff({
    required this.addedPorts,
    required this.removedPorts,
    required this.addedContainers,
    required this.removedContainers,
    required this.changedContainers,
    required this.changedServices,
    required this.memDeltaMb,
    required this.latencyDeltaMs,
  });

  final List<String> addedPorts;
  final List<String> removedPorts;
  final List<String> addedContainers;
  final List<String> removedContainers;
  final List<(String name, String before, String after)> changedContainers;
  final List<(String name, String before, String after)> changedServices;
  final int memDeltaMb;
  final int latencyDeltaMs;

  bool get hasChanges =>
      addedPorts.isNotEmpty ||
      removedPorts.isNotEmpty ||
      addedContainers.isNotEmpty ||
      removedContainers.isNotEmpty ||
      changedContainers.isNotEmpty ||
      changedServices.isNotEmpty;

  static SnapshotDiff compare(HostSnapshot before, HostSnapshot after) {
    final beforePorts = before.ports.toSet();
    final afterPorts = after.ports.toSet();

    final addedPorts = afterPorts.difference(beforePorts).toList()..sort();
    final removedPorts = beforePorts.difference(afterPorts).toList()..sort();

    final addedContainers = <String>[];
    final removedContainers = <String>[];
    final changedContainers = <(String, String, String)>[];

    for (final entry in after.containers.entries) {
      if (!before.containers.containsKey(entry.key)) {
        addedContainers.add('${entry.key} (${entry.value})');
      } else if (before.containers[entry.key] != entry.value) {
        changedContainers.add(
          (entry.key, before.containers[entry.key]!, entry.value),
        );
      }
    }
    for (final entry in before.containers.entries) {
      if (!after.containers.containsKey(entry.key)) {
        removedContainers.add('${entry.key} (${entry.value})');
      }
    }

    final changedServices = <(String, String, String)>[];
    final allServiceKeys = {...before.services.keys, ...after.services.keys}
        .toList()
      ..sort();
    for (final key in allServiceKeys) {
      final b = before.services[key] ?? '未安装';
      final a = after.services[key] ?? '已移除';
      if (b != a) {
        changedServices.add((key, b, a));
      }
    }

    return SnapshotDiff(
      addedPorts: addedPorts,
      removedPorts: removedPorts,
      addedContainers: addedContainers..sort(),
      removedContainers: removedContainers..sort(),
      changedContainers: changedContainers,
      changedServices: changedServices,
      memDeltaMb: after.memUsedMb - before.memUsedMb,
      latencyDeltaMs: after.latencyMs - before.latencyMs,
    );
  }
}
