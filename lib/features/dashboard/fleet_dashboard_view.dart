import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/host_snapshot.dart';
import '../../core/models/port_forward_rule.dart';
import '../../core/models/quick_command.dart';
import '../../core/models/server_metrics.dart';
import '../../core/models/vps_host.dart';
import '../../core/ssh/tunnel_manager.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../network/fleet_race_view.dart';

class FleetDashboardView extends ConsumerStatefulWidget {
  const FleetDashboardView({
    super.key,
    required this.hosts,
    required this.onOpenHost,
    required this.onOpenTerminal,
    required this.onEditHost,
    required this.onScanHost,
    required this.onAddHost,
    this.onRunQuickCommand,
    this.onOpenTunnels,
  });

  final List<VpsHost> hosts;
  final void Function(VpsHost host) onOpenHost;
  final void Function(VpsHost host) onOpenTerminal;
  final void Function(VpsHost host) onEditHost;
  final VoidCallback onScanHost;
  final VoidCallback onAddHost;
  final void Function(VpsHost host, QuickCommand command)? onRunQuickCommand;
  final void Function(VpsHost host)? onOpenTunnels;

  @override
  ConsumerState<FleetDashboardView> createState() => _FleetDashboardViewState();
}

class _FleetDashboardViewState extends ConsumerState<FleetDashboardView> {
  bool _showTopologyRace = false;

  void _refreshAll() {
    final notifier = ref.read(metricsMapProvider.notifier);
    for (final host in widget.hosts) {
      notifier.refreshHost(host);
    }
  }

  String _formatMb(int mb) {
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)}G';
    return '${mb}M';
  }

  VpsHost? _resolvePrimaryHost(
    List<VpsHost> hosts,
    Map<String, AsyncValue<ServerMetrics>> metricsMap,
  ) {
    if (hosts.isEmpty) return null;
    final selectedId = ref.read(selectedHostIdProvider);
    if (selectedId != null) {
      final match = hosts.where((h) => h.id == selectedId).firstOrNull;
      if (match != null) return match;
    }
    for (final h in hosts) {
      if (metricsMap[h.id]?.value != null) return h;
    }
    return hosts.first;
  }

  Future<void> _openLocalUrl(String url) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [url]);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final metricsMap = ref.watch(metricsMapProvider);
    final refreshingMetrics = ref.watch(metricsRefreshingProvider);
    final autoRefreshSeconds =
        ref.watch(settingsProvider).value?.autoRefreshSeconds ?? 0;
    final stats = ref.watch(opsStatsProvider).value ?? const OpsStats();
    final commands = ref.watch(commandsProvider).value ?? const <QuickCommand>[];
    final portForwards =
        ref.watch(portForwardsProvider).value ?? const <PortForwardRule>[];
    final tunnelStates = ref.watch(tunnelStatesProvider);
    final hosts = widget.hosts;

    if (hosts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Octo 驾驶舱已就位',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '扫描本机 SSH 配置或手动添加 VPS，即可一屏总览节点拓扑与实时指标',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: widget.onScanHost,
                    icon: Icon(p.icons.scan, size: 16),
                    label: const Text('扫描 SSH'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.onAddHost,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('手动添加'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    var onlineCount = 0;
    var offlineCount = 0;
    var highLoadCount = 0;
    var totalDockerRunning = 0;
    var totalDockerAll = 0;
    var totalMemUsedMb = 0;
    var totalMemTotalMb = 0;
    var totalRxBytes = 0;
    var totalTxBytes = 0;

    for (final h in hosts) {
      final entry = metricsMap[h.id];
      final m = entry?.value;
      if (m != null) {
        onlineCount++;
        totalDockerRunning += m.dockerRunning;
        totalDockerAll += m.dockerTotal;
        totalMemUsedMb += m.memUsedMb;
        totalMemTotalMb += m.memTotalMb;
        totalRxBytes += m.rxBytes;
        totalTxBytes += m.txBytes;
        if (m.cpuPercent > 0.80 || m.memPercent > 0.85) {
          highLoadCount++;
        }
      } else if (entry?.hasError == true) {
        offlineCount++;
      }
    }

    final onlinePct =
        hosts.isEmpty ? 0 : ((onlineCount / hosts.length) * 100).round();
    final primaryHost = _resolvePrimaryHost(hosts, metricsMap);
    final pinnedCommands = commands.where((c) => c.pinned).take(4).toList();
    final quickCommands = pinnedCommands.isNotEmpty
        ? pinnedCommands
        : commands.take(3).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        // Top Header Bar
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _showTopologyRace ? '拓扑与延迟赛马' : 'Bento 驾驶舱',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '共 ${hosts.length} 台节点 · 零 Agent 纯 SSH 实时采集',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!_showTopologyRace) ...[
                  Text(
                    autoRefreshSeconds > 0
                        ? '自动刷新 ${autoRefreshSeconds}s'
                        : '自动刷新',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  SizedBox(
                    height: 24,
                    child: FittedBox(
                      child: Switch(
                        value: autoRefreshSeconds > 0,
                        onChanged: (enabled) {
                          final seconds = enabled ? 15 : 0;
                          ref
                              .read(settingsProvider.notifier)
                              .updateSettings(
                                (s) => s.copyWith(autoRefreshSeconds: seconds),
                              );
                          if (enabled) _refreshAll();
                        },
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _refreshAll,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                    ),
                    icon: const Icon(Icons.refresh, size: 14),
                    label: const Text('刷新全部', style: TextStyle(fontSize: 12)),
                  ),
                ],
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _BoardModePill(
                        label: '驾驶舱',
                        selected: !_showTopologyRace,
                        onTap: () => setState(() => _showTopologyRace = false),
                      ),
                      _BoardModePill(
                        label: '拓扑与赛马',
                        selected: _showTopologyRace,
                        onTap: () => setState(() => _showTopologyRace = true),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        if (_showTopologyRace)
          FleetRaceView(
            hosts: hosts,
            onOpenHost: widget.onOpenHost,
          )
        else ...[
          // 1. Hero Bento Row (5:7 Golden Split: Octo Cluster Health + Embedded Live Topology)
          LayoutBuilder(
            builder: (ctx, constraints) {
              final wide = constraints.maxWidth >= 680;
              final heroHealthCard = _BentoClusterHeroCard(
                expandHeight: wide,
                onlineCount: onlineCount,
                offlineCount: offlineCount,
                highLoadCount: highLoadCount,
                totalHosts: hosts.length,
                onlinePct: onlinePct,
                memText: totalMemTotalMb > 0
                    ? '${_formatMb(totalMemUsedMb)} / ${_formatMb(totalMemTotalMb)}'
                    : '等待采集',
                dockerText: totalDockerAll > 0
                    ? '$totalDockerRunning / $totalDockerAll'
                    : '$totalDockerRunning',
                txText: '↑ ${ServerMetrics.formatBytes(totalTxBytes)}',
                rxText: '↓ ${ServerMetrics.formatBytes(totalRxBytes)}',
                commandsRun: stats.commandsRun,
                linesSaved: stats.linesSaved,
              );
              final heroTopoCard = _BentoLiveTopologyCard(
                hosts: hosts,
                metricsMap: metricsMap,
                onStartRace: () => setState(() => _showTopologyRace = true),
                onTapHost: widget.onOpenHost,
              );

              if (wide) {
                return SizedBox(
                  height: 258,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 5, child: heroHealthCard),
                      const SizedBox(width: 14),
                      Expanded(flex: 7, child: heroTopoCard),
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  heroHealthCard,
                  const SizedBox(height: 12),
                  SizedBox(height: 242, child: heroTopoCard),
                ],
              );
            },
          ),
          const SizedBox(height: 14),

          // 2. Host Matrix (3 columns on desktop, 2 on medium, 1 on mobile)
          LayoutBuilder(
            builder: (ctx, constraints) {
              final cols = constraints.maxWidth >= 740
                  ? 3
                  : constraints.maxWidth >= 500
                      ? 2
                      : 1;
              const gap = 14.0;
              final cardWidth =
                  (constraints.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final host in hosts)
                    SizedBox(
                      width: cardWidth,
                      child: _BentoHostCard(
                        host: host,
                        metrics: metricsMap[host.id],
                        refreshing: refreshingMetrics.contains(host.id),
                        onRefresh: () => ref
                            .read(metricsMapProvider.notifier)
                            .refreshHost(host),
                        onOpenWorkspace: () => widget.onOpenHost(host),
                        onOpenTerminal: () => widget.onOpenTerminal(host),
                        onEditHost: () => widget.onEditHost(host),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),

          // 3. Bottom 「触手速达」Quick Commands & Active Tunnels Dock
          if (primaryHost != null &&
              (quickCommands.isNotEmpty || portForwards.isNotEmpty))
            _TentacleQuickDock(
              primaryHost: primaryHost,
              quickCommands: quickCommands,
              portForwards: portForwards,
              tunnelStates: tunnelStates,
              onRunCommand: (cmd) {
                if (widget.onRunQuickCommand != null) {
                  widget.onRunQuickCommand!(primaryHost, cmd);
                } else {
                  widget.onOpenHost(primaryHost);
                }
              },
              onTapTunnel: (rule, running) {
                if (running) {
                  final boundPort =
                      tunnelStates[rule.id]?.boundLocalPort ?? rule.localPort;
                  final scheme = rule.useHttps ? 'https' : 'http';
                  final suffix = rule.path.isEmpty
                      ? ''
                      : (rule.path.startsWith('/') ? rule.path : '/${rule.path}');
                  _openLocalUrl('$scheme://127.0.0.1:$boundPort$suffix');
                } else if (widget.onOpenTunnels != null) {
                  widget.onOpenTunnels!(primaryHost);
                } else {
                  widget.onOpenHost(primaryHost);
                }
              },
            ),
        ],
      ],
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({
    required this.child,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const radius = 13.0;
    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: p.border),
        boxShadow: p.isDarkWorkspace
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.035),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: child,
    );

    if (!p.hasGlassWallpaper) return inner;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: inner,
      ),
    );
  }
}

class _BoardModePill extends StatelessWidget {
  const _BoardModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
        decoration: BoxDecoration(
          color: selected ? p.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: selected ? Border.all(color: p.border) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.textPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }
}

/// Left Hero Bento Card: Octo identity + live availability + 2x2 cluster metrics.
class _BentoClusterHeroCard extends StatelessWidget {
  const _BentoClusterHeroCard({
    this.expandHeight = false,
    required this.onlineCount,
    required this.offlineCount,
    required this.highLoadCount,
    required this.totalHosts,
    required this.onlinePct,
    required this.memText,
    required this.dockerText,
    required this.txText,
    required this.rxText,
    required this.commandsRun,
    required this.linesSaved,
  });

  final bool expandHeight;
  final int onlineCount;
  final int offlineCount;
  final int highLoadCount;
  final int totalHosts;
  final int onlinePct;
  final String memText;
  final String dockerText;
  final String txText;
  final String rxText;
  final int commandsRun;
  final int linesSaved;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final Color statusColor;
    final String statusText;
    if (offlineCount > 0) {
      statusColor = p.danger;
      statusText = '$onlineCount / $totalHosts 在线 · $offlineCount 台离线';
    } else if (highLoadCount > 0) {
      statusColor = p.warning;
      statusText = '$onlineCount / $totalHosts 在线 · $highLoadCount 台高负载';
    } else if (onlineCount > 0) {
      statusColor = p.success;
      statusText = '$onlineCount / $totalHosts 节点全部在线';
    } else {
      statusColor = p.textMuted;
      statusText = '共托管 $totalHosts 台节点 · 等待探测';
    }

    return _GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: expandHeight ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: p.border),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.surface, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      onlineCount > 0 ? '$onlinePct%' : '—',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        letterSpacing: -0.8,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      commandsRun > 0
                          ? '已一键执行 $commandsRun 次 · 少敲 $linesSaved 行命令'
                          : 'Octo 伴航运行中 · 随时执行快捷指令',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (expandHeight)
            const Spacer()
          else
            const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniMetricBox(
                  label: '集群总内存',
                  value: memText,
                  valueColor: p.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniMetricBox(
                  label: 'Docker 运行中',
                  value: dockerText,
                  valueColor: p.secondaryAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _MiniMetricBox(
                  label: '累计出站流量',
                  value: txText,
                  valueColor: p.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniMetricBox(
                  label: '累计入站流量',
                  value: rxText,
                  valueColor: p.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniMetricBox extends StatelessWidget {
  const _MiniMetricBox({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Right Hero Bento Card: Embedded live 45°/90° transit-line mesh topology.
class _BentoLiveTopologyCard extends StatefulWidget {
  const _BentoLiveTopologyCard({
    required this.hosts,
    required this.metricsMap,
    required this.onStartRace,
    required this.onTapHost,
  });

  final List<VpsHost> hosts;
  final Map<String, AsyncValue<ServerMetrics>> metricsMap;
  final VoidCallback onStartRace;
  final void Function(VpsHost host) onTapHost;

  @override
  State<_BentoLiveTopologyCard> createState() => _BentoLiveTopologyCardState();
}

class _BentoLiveTopologyCardState extends State<_BentoLiveTopologyCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final visibleHosts = widget.hosts.take(5).toList();

    // Identify lowest-latency online host for subtle highlight
    String? fastestId;
    int? bestMs;
    for (final h in visibleHosts) {
      final ms = widget.metricsMap[h.id]?.value?.latencyMs;
      if (ms != null && (bestMs == null || ms < bestMs)) {
        bestMs = ms;
        fastestId = h.id;
      }
    }

    return _GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实时节点拓扑与链路延迟',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '45°/90° 规整拓扑 · 点击右侧按钮进入全节点测速赛马',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: widget.onStartRace,
                style: FilledButton.styleFrom(
                  backgroundColor: p.secondaryAccent,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const Icon(Icons.flag_rounded, size: 14),
                label: const Text('全节点赛马', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final sz = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    final hit = _hitTestNode(
                      details.localPosition,
                      sz,
                      visibleHosts,
                    );
                    if (hit != null) widget.onTapHost(hit);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (_, __) => CustomPaint(
                        size: sz,
                        painter: _BentoTopologyPainter(
                          hosts: visibleHosts,
                          metricsMap: widget.metricsMap,
                          fastestId: fastestId,
                          t: _pulseCtrl.value,
                          palette: p,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  VpsHost? _hitTestNode(Offset tap, Size size, List<VpsHost> hosts) {
    final midX = size.width * 0.5;
    final count = hosts.length;
    for (var i = 0; i < count; i++) {
      final y = count == 1
          ? size.height * 0.5
          : 28.0 + (size.height - 56.0) * (i / (count - 1));
      final rect = Rect.fromCenter(
        center: Offset(midX, y),
        width: 116,
        height: 36,
      );
      if (rect.contains(tap)) return hosts[i];
    }
    return null;
  }
}

class _BentoTopologyPainter extends CustomPainter {
  _BentoTopologyPainter({
    required this.hosts,
    required this.metricsMap,
    required this.fastestId,
    required this.t,
    required this.palette,
  });

  final List<VpsHost> hosts;
  final Map<String, AsyncValue<ServerMetrics>> metricsMap;
  final String? fastestId;
  final double t;
  final AppColors palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (hosts.isEmpty || size.width < 160 || size.height < 80) return;
    final leftCenter = Offset(58, size.height * 0.5);
    final rightCenter = Offset(size.width - 62, size.height * 0.5);
    final midX = size.width * 0.5;
    final count = hosts.length;

    for (var i = 0; i < count; i++) {
      final h = hosts[i];
      final y = count == 1
          ? size.height * 0.5
          : 28.0 + (size.height - 56.0) * (i / (count - 1));
      final pos = Offset(midX, y);
      final entry = metricsMap[h.id];
      final ms = entry?.value?.latencyMs;
      final hasErr = entry?.hasError == true;
      final isFastest = h.id == fastestId;

      final linkColor = hasErr
          ? palette.danger
          : ms == null
              ? palette.borderStrong
              : ms < 160
                  ? palette.success
                  : ms < 320
                      ? palette.accent
                      : palette.warning;

      final linePaint = Paint()
        ..color = linkColor.withValues(alpha: isFastest ? 0.85 : 0.55)
        ..strokeWidth = isFastest ? 2.1 : 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final leftStart = Offset(leftCenter.dx + 40, leftCenter.dy);
      final leftEnd = Offset(pos.dx - 54, pos.dy);
      final leftPts = _transitPolyline(leftStart, leftEnd);
      _drawPolyline(canvas, leftPts, linePaint);

      final rightStart = Offset(pos.dx + 54, pos.dy);
      final rightEnd = Offset(rightCenter.dx - 42, rightCenter.dy);
      final rightPts = _transitPolyline(rightStart, rightEnd);
      _drawPolyline(canvas, rightPts, linePaint);

      if (!hasErr) {
        final speed = ms == null
            ? 0.9
            : (240.0 / math.max(60.0, ms.toDouble())).clamp(0.65, 2.0);
        final phase = (t * speed + i * 0.31) % 1.0;
        final pulseColor = isFastest ? palette.success : palette.accent;
        canvas.drawCircle(
          _samplePolyline(leftPts, phase),
          3.2,
          Paint()..color = pulseColor,
        );
        canvas.drawCircle(
          _samplePolyline(rightPts, (phase + 0.5) % 1.0),
          2.8,
          Paint()..color = pulseColor.withValues(alpha: 0.78),
        );
      }

      // Node Pill
      final pill = RRect.fromRectAndRadius(
        Rect.fromCenter(center: pos, width: 108, height: 34),
        const Radius.circular(8),
      );
      canvas.drawRRect(pill, Paint()..color = palette.surface);
      canvas.drawRRect(
        pill,
        Paint()
          ..color = isFastest ? palette.success : linkColor.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isFastest ? 1.6 : 1.1,
      );
      _drawLabel(
        canvas,
        h.name,
        pos + const Offset(0, -5),
        color: palette.textPrimary,
        fontSize: 11,
        weight: FontWeight.w700,
      );
      _drawLabel(
        canvas,
        hasErr
            ? '离线'
            : ms != null
                ? '${ms}ms'
                : '待探测',
        pos + const Offset(0, 8),
        color: hasErr
            ? palette.danger
            : isFastest
                ? palette.success
                : palette.textMuted,
        fontSize: 9.5,
        weight: FontWeight.w600,
        mono: true,
      );
    }

    // Local Endpoint
    final localRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: leftCenter, width: 80, height: 42),
      const Radius.circular(9),
    );
    canvas.drawRRect(localRect, Paint()..color = palette.accentSoft);
    canvas.drawRRect(
      localRect,
      Paint()
        ..color = palette.accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    _drawLabel(
      canvas,
      Platform.isMacOS ? '本机 Mac' : '本机',
      leftCenter + const Offset(0, -5),
      color: palette.accent,
      fontSize: 11,
      weight: FontWeight.w700,
    );
    _drawLabel(
      canvas,
      '起点',
      leftCenter + const Offset(0, 9),
      color: palette.textMuted,
      fontSize: 9.5,
    );

    // Cloudflare Endpoint
    final cfRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: rightCenter, width: 84, height: 42),
      const Radius.circular(9),
    );
    canvas.drawRRect(cfRect, Paint()..color = palette.surface);
    canvas.drawRRect(
      cfRect,
      Paint()
        ..color = palette.borderStrong
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    _drawLabel(
      canvas,
      'Cloudflare',
      rightCenter + const Offset(0, -5),
      color: palette.textPrimary,
      fontSize: 10.5,
      weight: FontWeight.w700,
    );
    _drawLabel(
      canvas,
      '全球出口',
      rightCenter + const Offset(0, 9),
      color: palette.textMuted,
      fontSize: 9.5,
    );
  }

  void _drawPolyline(Canvas canvas, List<Offset> pts, Paint paint) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      path.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(path, paint);
  }

  List<Offset> _transitPolyline(Offset a, Offset b) {
    final dy = b.dy - a.dy;
    final dx = b.dx - a.dx;
    if (dy.abs() < 2.0 || dx.abs() < 8.0) return [a, b];
    final diag = math.min(dy.abs(), dx.abs() * 0.45);
    final midX = (a.dx + b.dx) * 0.5;
    final halfDiag = diag * 0.5 * (dx >= 0 ? 1 : -1);
    return [
      a,
      Offset(midX - halfDiag, a.dy),
      Offset(midX + halfDiag, b.dy),
      b,
    ];
  }

  Offset _samplePolyline(List<Offset> pts, double t) {
    if (pts.length < 2) return pts.first;
    final lens = <double>[];
    var total = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      final len = (pts[i + 1] - pts[i]).distance;
      lens.add(len);
      total += len;
    }
    if (total <= 0) return pts.first;
    var target = t.clamp(0.0, 1.0) * total;
    for (var i = 0; i < lens.length; i++) {
      if (target <= lens[i] || i == lens.length - 1) {
        final f = lens[i] > 0 ? (target / lens[i]).clamp(0.0, 1.0) : 0.0;
        return Offset.lerp(pts[i], pts[i + 1], f)!;
      }
      target -= lens[i];
    }
    return pts.last;
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    double fontSize = 11,
    FontWeight weight = FontWeight.w500,
    bool mono = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: mono ? 'monospace' : null,
          fontSize: fontSize,
          fontWeight: weight,
          color: color,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 98);
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _BentoTopologyPainter oldDelegate) => true;
}

/// Compact 3-Column Bento Host Card with crisp horizontal telemetry bars.
class _BentoHostCard extends StatelessWidget {
  const _BentoHostCard({
    required this.host,
    required this.metrics,
    required this.refreshing,
    required this.onRefresh,
    required this.onOpenWorkspace,
    required this.onOpenTerminal,
    required this.onEditHost,
  });

  final VpsHost host;
  final AsyncValue<ServerMetrics>? metrics;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTerminal;
  final VoidCallback onEditHost;

  Color _barColor(double ratio, Color normal, AppColors p) {
    if (ratio >= 0.85) return p.danger;
    if (ratio >= 0.70) return p.warning;
    return normal;
  }

  String _formatMb(int mb) {
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)}G';
    return '${mb}M';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final m = metrics?.value;
    final hasError = metrics?.hasError == true;
    final isLoading = refreshing || (metrics?.isLoading == true && m == null);

    final statusColor = hasError
        ? p.danger
        : m != null
            ? (m.latencyMs > 300 ? p.warning : p.success)
            : p.textMuted;

    return _GlassCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Container(
                width: 8.5,
                height: 8.5,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: statusColor.withValues(alpha: 0.22),
                      spreadRadius: 2.5,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  host.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (m != null)
                Text(
                  '${m.latencyMs}ms',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: m.latencyMs > 300 ? p.warning : p.success,
                  ),
                )
              else if (hasError)
                Text(
                  '离线',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: p.danger,
                  ),
                ),
              const SizedBox(width: 4),
              SizedBox(
                width: 24,
                height: 24,
                child: IconButton(
                  tooltip: '刷新指标',
                  onPressed: isLoading ? null : onRefresh,
                  padding: EdgeInsets.zero,
                  icon: isLoading
                      ? SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: p.accent,
                          ),
                        )
                      : Icon(
                          Icons.refresh,
                          size: 14.5,
                          color: p.textMuted,
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            m != null
                ? '${host.username}@${host.host} · ${m.cpuCores}C ${m.arch}'
                : '${host.username}@${host.host}:${host.port}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 12),

          if (m != null) ...[
            _MetricProgressRow(
              label: 'CPU',
              valueText: '${(m.cpuPercent * 100).round()}%',
              progress: m.cpuPercent,
              color: _barColor(m.cpuPercent, p.accent, p),
            ),
            const SizedBox(height: 9),
            _MetricProgressRow(
              label: '内存',
              valueText:
                  '${_formatMb(m.memUsedMb)} / ${_formatMb(m.memTotalMb)} (${(m.memPercent * 100).round()}%)',
              progress: m.memPercent,
              color: _barColor(m.memPercent, p.secondaryAccent, p),
            ),
            const SizedBox(height: 9),
            _MetricProgressRow(
              label: '磁盘',
              valueText:
                  '${m.diskUsedLabel} / ${m.diskTotalLabel} (${(m.diskPercent * 100).round()}%)',
              progress: m.diskPercent,
              color: _barColor(m.diskPercent, p.success, p),
            ),
            const SizedBox(height: 11),
            Text(
              'Docker ${m.dockerRunning}/${m.dockerTotal} · TCP ${m.tcpEstablished} · ${m.uptime}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                color: p.textMuted,
              ),
            ),
          ] else if (hasError) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.danger.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SSH 连接失败',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.danger,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${metrics?.error}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: onEditHost,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        child: const Text('修改配置', style: TextStyle(fontSize: 11)),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: onRefresh,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        child: const Text('重试', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else ...[
            Container(
              height: 98,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: TextButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('点击探测节点指标', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],

          const SizedBox(height: 12),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 10),

          // Footer Actions
          Row(
            children: [
              Expanded(
                child: Text(
                  m != null && m.osName.isNotEmpty ? m.osName : 'Linux VPS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: onOpenTerminal,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: const Text('终端', style: TextStyle(fontSize: 11.5)),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: onOpenWorkspace,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                child: const Text('工作台', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricProgressRow extends StatelessWidget {
  const _MetricProgressRow({
    required this.label,
    required this.valueText,
    required this.progress,
    required this.color,
  });

  final String label;
  final String valueText;
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: p.textSecondary,
              ),
            ),
            const Spacer(),
            Text(
              valueText,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 6,
            child: Stack(
              children: [
                Container(color: p.surfaceSubtle),
                FractionallySizedBox(
                  widthFactor: progress.clamp(0.03, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom 「触手速达」Dock: One-click pinned commands + active SSH tunnels.
class _TentacleQuickDock extends StatelessWidget {
  const _TentacleQuickDock({
    required this.primaryHost,
    required this.quickCommands,
    required this.portForwards,
    required this.tunnelStates,
    required this.onRunCommand,
    required this.onTapTunnel,
  });

  final VpsHost primaryHost;
  final List<QuickCommand> quickCommands;
  final List<PortForwardRule> portForwards;
  final Map<String, TunnelRuntimeState> tunnelStates;
  final void Function(QuickCommand cmd) onRunCommand;
  final void Function(PortForwardRule rule, bool running) onTapTunnel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final activeTunnels = portForwards
        .where((r) => tunnelStates[r.id]?.isRunning == true)
        .toList();
    final shownTunnels = activeTunnels.isNotEmpty
        ? activeTunnels.take(3).toList()
        : portForwards.take(3).toList();

    return _GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (quickCommands.isNotEmpty) ...[
            Text(
              '触手速达 (${primaryHost.name})',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.textMuted,
              ),
            ),
            for (var i = 0; i < quickCommands.length; i++)
              _DockActionPill(
                icon: Icons.bolt_rounded,
                label: quickCommands[i].title,
                highlighted: i == 0,
                onTap: () => onRunCommand(quickCommands[i]),
              ),
          ],
          if (quickCommands.isNotEmpty && shownTunnels.isNotEmpty)
            Container(width: 1, height: 18, color: p.border),
          if (shownTunnels.isNotEmpty) ...[
            Text(
              activeTunnels.isNotEmpty ? '活跃隧道' : '快捷隧道',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.textMuted,
              ),
            ),
            for (final rule in shownTunnels) ...[
              Builder(
                builder: (_) {
                  final running = tunnelStates[rule.id]?.isRunning == true;
                  final port =
                      tunnelStates[rule.id]?.boundLocalPort ?? rule.localPort;
                  return _DockActionPill(
                    icon: running
                        ? Icons.open_in_new_rounded
                        : Icons.swap_horiz_rounded,
                    label: '${rule.name} :$port',
                    dotColor: running ? p.success : p.textMuted,
                    mono: true,
                    onTap: () => onTapTunnel(rule, running),
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _DockActionPill extends StatelessWidget {
  const _DockActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.dotColor,
    this.mono = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;
  final Color? dotColor;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: highlighted ? p.accentSoft : p.surfaceSubtle,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: highlighted ? p.accent.withValues(alpha: 0.35) : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ] else ...[
              Icon(
                icon,
                size: 13.5,
                color: highlighted ? p.accent : p.textSecondary,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontFamily: mono ? 'monospace' : null,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: highlighted ? p.accent : p.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
