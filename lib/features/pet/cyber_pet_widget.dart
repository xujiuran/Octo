import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/host_snapshot.dart';
import '../../core/models/server_metrics.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

enum PetMood { idle, sleeping, working, fever, alert }

class _OctoBannerState {
  const _OctoBannerState({
    required this.mood,
    required this.sealLabel,
    required this.headline,
    required this.subline,
  });

  final PetMood mood;
  final String sealLabel;
  final String headline;
  final String subline;
}

_OctoBannerState _evaluateOctoState({
  required List<VpsHost> hosts,
  required Map<String, AsyncValue<ServerMetrics>> metricsMap,
  required List<ExecutionLogEntry> logs,
  required bool anySpeedTesting,
}) {
  final runningCmd = logs.where((l) => l.isRunning).firstOrNull;
  if (runningCmd != null) {
    return _OctoBannerState(
      mood: PetMood.working,
      sealLabel: '执行中',
      headline: '正在执行「${runningCmd.commandTitle}」',
      subline: '目标节点 ${runningCmd.hostName} · 实时回传标准输出',
    );
  }
  if (anySpeedTesting) {
    return const _OctoBannerState(
      mood: PetMood.working,
      sealLabel: '测速中',
      headline: '全节点延迟与吞吐测试进行中',
      subline: '正在并发探测各节点链路延迟与出口带宽',
    );
  }
  if (hosts.isEmpty) {
    return const _OctoBannerState(
      mood: PetMood.idle,
      sealLabel: '待命',
      headline: '尚未添加 VPS 节点',
      subline: '点击右上角扫描图标一键导入本机 SSH 配置，或手动添加主机',
    );
  }

  final offlineHosts = <String>[];
  final feverHosts = <String>[];
  var onlineCount = 0;

  for (final h in hosts) {
    final m = metricsMap[h.id];
    if (m == null) continue;
    if (m.hasError) {
      offlineHosts.add(h.name);
    } else if (m.value != null) {
      onlineCount++;
      final val = m.value!;
      if (val.cpuPercent > 0.80 || val.memPercent > 0.85) {
        feverHosts.add(h.name);
      }
    }
  }

  if (offlineHosts.isNotEmpty) {
    return _OctoBannerState(
      mood: PetMood.alert,
      sealLabel: '$onlineCount/${hosts.length} 在线',
      headline: '${offlineHosts.join("、")} 暂时无法连接',
      subline: '建议检查 SSH 端口、网络代理或点击卡片「修改配置」排查',
    );
  }
  if (feverHosts.isNotEmpty) {
    return _OctoBannerState(
      mood: PetMood.fever,
      sealLabel: '负载偏高',
      headline: '${feverHosts.join("、")} 资源占用超过警戒线',
      subline: 'CPU 或内存处于高水位，建议进入工作台查看 Top 进程与容器',
    );
  }
  if (onlineCount == 0) {
    return _OctoBannerState(
      mood: PetMood.idle,
      sealLabel: '已就位',
      headline: 'Octo 已就位 · 共托管 ${hosts.length} 台节点',
      subline: '点击「刷新全部」获取实时指标，或切换「拓扑与赛马」测试链路',
    );
  }
  return _OctoBannerState(
    mood: PetMood.sleeping,
    sealLabel: '$onlineCount/${hosts.length} 在线',
    headline: '全部 $onlineCount 台节点平稳运行中',
    subline: 'CPU 与内存水位健康 · 适合开展部署、隧道转发与压测实验',
  );
}

/// Restrained, crisp Octo Companion Banner for the Fleet Dashboard.
class CyberPetBanner extends ConsumerWidget {
  const CyberPetBanner({
    super.key,
    required this.hosts,
    this.isRacing = false,
  });

  final List<VpsHost> hosts;
  final bool isRacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final metricsMap = ref.watch(metricsMapProvider);
    final logs = ref.watch(executionLogsProvider);
    final stats = ref.watch(opsStatsProvider).value ?? const OpsStats();
    final speedMap = ref.watch(speedMapProvider);
    final anySpeed = isRacing || speedMap.values.any((v) => v.isLoading);

    final state = _evaluateOctoState(
      hosts: hosts,
      metricsMap: metricsMap,
      logs: logs,
      anySpeedTesting: anySpeed,
    );

    final sealColor = switch (state.mood) {
      PetMood.sleeping => p.success,
      PetMood.working => p.accent,
      PetMood.fever => p.warning,
      PetMood.alert => p.danger,
      PetMood.idle => p.textSecondary,
    };

    final inner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: state.mood == PetMood.alert || state.mood == PetMood.fever
              ? sealColor.withValues(alpha: 0.45)
              : p.border,
        ),
        boxShadow: p.isDarkWorkspace
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.035),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Row(
        children: [
          CyberPetAvatar(mood: state.mood, size: 42),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: sealColor.withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: sealColor.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Text(
                        state.sealLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: sealColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  state.subline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _StatBadge(
                label: '一键执行',
                value: '${stats.commandsRun} 次',
                color: p.accent,
              ),
              _StatBadge(
                label: '少敲命令',
                value: '${stats.linesSaved} 行',
                color: p.secondaryAccent,
              ),
              if (stats.snapshotsTaken > 0)
                _StatBadge(
                  label: '快照',
                  value: '${stats.snapshotsTaken}',
                  color: p.success,
                ),
            ],
          ),
        ],
      ),
    );

    if (!p.hasGlassWallpaper) return inner;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: inner,
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp Octo mascot badge with live mood status indicator.
class CyberPetAvatar extends StatelessWidget {
  const CyberPetAvatar({
    super.key,
    required this.mood,
    this.size = 42,
    this.paletteOverride,
  });

  final PetMood mood;
  final double size;
  final AppColors? paletteOverride;

  @override
  Widget build(BuildContext context) {
    final p = paletteOverride ?? context.palette;
    final dotColor = switch (mood) {
      PetMood.sleeping => p.success,
      PetMood.working => p.accent,
      PetMood.fever => p.warning,
      PetMood.alert => p.danger,
      PetMood.idle => p.textMuted,
    };

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(size * 0.25),
              border: Border.all(color: p.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.23),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: size,
                height: size,
                fit: BoxFit.cover,
              ),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
                border: Border.all(color: p.surface, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
