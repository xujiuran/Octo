import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/server_metrics.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../network/fleet_race_view.dart';
import '../pet/cyber_pet_widget.dart';

class FleetDashboardView extends ConsumerStatefulWidget {
  const FleetDashboardView({
    super.key,
    required this.hosts,
    required this.onOpenHost,
    required this.onOpenTerminal,
    required this.onEditHost,
    required this.onScanHost,
    required this.onAddHost,
  });

  final List<VpsHost> hosts;
  final void Function(VpsHost host) onOpenHost;
  final void Function(VpsHost host) onOpenTerminal;
  final void Function(VpsHost host) onEditHost;
  final VoidCallback onScanHost;
  final VoidCallback onAddHost;

  @override
  ConsumerState<FleetDashboardView> createState() => _FleetDashboardViewState();
}

class _FleetDashboardViewState extends ConsumerState<FleetDashboardView> {
  bool _showTopologyRace = false;
  bool _isRacing = false;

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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final metricsMap = ref.watch(metricsMapProvider);
    final refreshingMetrics = ref.watch(metricsRefreshingProvider);
    // Shared with HomeShell's global refresh timer so there is only one
    // polling loop instead of two competing ones.
    final autoRefreshSeconds =
        ref.watch(settingsProvider).value?.autoRefreshSeconds ?? 0;
    final hosts = widget.hosts;

    if (hosts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(p.icons.dashboard, size: 42, color: p.textMuted),
              const SizedBox(height: 12),
              Text(
                '暂无监控主机',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '扫描本机 SSH 配置或添加 VPS 后，可在此一屏总览所有节点状态',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const SizedBox(height: 16),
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
    var totalDockerRunning = 0;
    var totalDockerAll = 0;
    var totalMemUsedMb = 0;
    var totalMemTotalMb = 0;
    var totalLatencyMs = 0;
    var totalRxBytes = 0;
    var totalTxBytes = 0;

    for (final h in hosts) {
      final m = metricsMap[h.id]?.value;
      if (m != null) {
        onlineCount++;
        totalDockerRunning += m.dockerRunning;
        totalDockerAll += m.dockerTotal;
        totalMemUsedMb += m.memUsedMb;
        totalMemTotalMb += m.memTotalMb;
        totalLatencyMs += m.latencyMs;
        totalRxBytes += m.rxBytes;
        totalTxBytes += m.txBytes;
      }
    }

    final avgLatency =
        onlineCount > 0 ? (totalLatencyMs / onlineCount).round() : 0;
    final onlineRatio = hosts.isEmpty ? 0.0 : onlineCount / hosts.length;
    final memRatio =
        totalMemTotalMb > 0 ? (totalMemUsedMb / totalMemTotalMb) : 0.0;
    final totalTraffic = totalRxBytes + totalTxBytes;
    final txRatio = totalTraffic > 0 ? totalTxBytes / totalTraffic : 0.5;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
      children: [
        // Dashboard header bar (responsive, zero horizontal overflow)
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '节点监控看板',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    '共 ${hosts.length} 台主机 · 实时通过 SSH 采集，无需服务端 Agent',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _BoardModePill(
                    label: '监控卡片',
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
        const SizedBox(height: 12),

        // Anthropomorphic Ops Companion Banner
        CyberPetBanner(hosts: hosts, isRacing: _isRacing),
        const SizedBox(height: 12),

        if (_showTopologyRace)
          FleetRaceView(
            hosts: hosts,
            onOpenHost: widget.onOpenHost,
            onRacingChanged: (v) {
              if (mounted) setState(() => _isRacing = v);
            },
          )
        else ...[
          Row(
            children: [
              Text(
                '实时概览',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                autoRefreshSeconds > 0
                    ? '自动刷新 ${autoRefreshSeconds}s'
                    : '自动刷新 15s',
                style: TextStyle(fontSize: 12, color: p.textSecondary),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 26,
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
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _refreshAll,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 29),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('刷新全部', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Unified Single-Row Hairline Telemetry Strip (wraps to 2x2 on narrow widths)
          _UnifiedKpiStrip(
            onlineCount: onlineCount,
            totalHosts: hosts.length,
            onlineRatio: onlineRatio,
            memLabel: totalMemTotalMb > 0
                ? '${_formatMb(totalMemUsedMb)} / ${_formatMb(totalMemTotalMb)}'
                : '-',
            memSub: totalMemTotalMb > 0
                ? '集群平均利用率 ${(memRatio * 100).toStringAsFixed(0)}%'
                : '等待采集',
            memRatio: totalMemTotalMb > 0 ? memRatio : null,
            dockerLabel: totalDockerAll > 0
                ? '$totalDockerRunning / $totalDockerAll'
                : '$totalDockerRunning',
            dockerSub: avgLatency > 0 ? '平均响应 ${avgLatency}ms' : '跨节点汇总',
            txLabel: '↑ ${ServerMetrics.formatBytes(totalTxBytes)}',
            rxSub: '↓ ${ServerMetrics.formatBytes(totalRxBytes)}',
            txRatio: txRatio,
          ),
          const SizedBox(height: 16),

          // Per-host command deck cards grid
          LayoutBuilder(
            builder: (ctx, constraints) {
              final cols = constraints.maxWidth >= 760 ? 2 : 1;
              const gap = 12.0;
              final cardWidth =
                  (constraints.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final host in hosts)
                    SizedBox(
                      width: cardWidth,
                      child: _HostBoardCard(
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
        ],
      ],
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({
    required this.child,
    this.borderRadius = 12,
    this.accentTint,
  });

  final Widget child;
  final double borderRadius;
  final Color? accentTint;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final inner = Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: p.border),
        boxShadow: p.isDarkWorkspace
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: child,
    );

    if (!p.hasGlassWallpaper) return inner;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: inner,
      ),
    );
  }
}

class _UnifiedKpiStrip extends StatelessWidget {
  const _UnifiedKpiStrip({
    required this.onlineCount,
    required this.totalHosts,
    required this.onlineRatio,
    required this.memLabel,
    required this.memSub,
    required this.memRatio,
    required this.dockerLabel,
    required this.dockerSub,
    required this.txLabel,
    required this.rxSub,
    required this.txRatio,
  });

  final int onlineCount;
  final int totalHosts;
  final double onlineRatio;
  final String memLabel;
  final String memSub;
  final double? memRatio;
  final String dockerLabel;
  final String dockerSub;
  final String txLabel;
  final String rxSub;
  final double txRatio;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cells = [
      _StripKpiCell(
        label: '在线节点',
        value: '$onlineCount / $totalHosts',
        valueColor: onlineCount > 0 ? p.success : p.textPrimary,
        footer: onlineCount == totalHosts ? '全部节点在线' : '点击刷新探测全部',
        badgeText: '${(onlineRatio * 100).round()}%',
        badgeColor: p.success,
      ),
      _StripKpiCell(
        label: '总内存占用',
        value: memLabel,
        footer: memSub,
        badgeText: memRatio != null ? '${(memRatio! * 100).round()}%' : null,
        badgeColor: p.accent,
      ),
      _StripKpiCell(
        label: 'Docker 运行中',
        value: dockerLabel,
        footer: dockerSub,
        badgeText: 'CONTAINERS',
        badgeColor: p.secondaryAccent,
      ),
      _StripKpiCell(
        label: '累计流量汇总',
        value: txLabel,
        footer: rxSub,
        dualBarRatio: txRatio,
      ),
    ];

    return _GlassCard(
      borderRadius: 12,
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          if (constraints.maxWidth >= 680) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cells.length; i++) ...[
                    Expanded(child: cells[i]),
                    if (i < cells.length - 1)
                      VerticalDivider(width: 1, color: p.border),
                  ],
                ],
              ),
            );
          }
          return Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cells[0]),
                    VerticalDivider(width: 1, color: p.border),
                    Expanded(child: cells[1]),
                  ],
                ),
              ),
              Divider(height: 1, color: p.border),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cells[2]),
                    VerticalDivider(width: 1, color: p.border),
                    Expanded(child: cells[3]),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StripKpiCell extends StatelessWidget {
  const _StripKpiCell({
    required this.label,
    required this.value,
    required this.footer,
    this.valueColor,
    this.badgeText,
    this.badgeColor,
    this.dualBarRatio,
  });

  final String label;
  final String value;
  final String footer;
  final Color? valueColor;
  final String? badgeText;
  final Color? badgeColor;
  final double? dualBarRatio;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: p.textMuted,
                  ),
                ),
              ),
              if (badgeText != null)
                Text(
                  badgeText!,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: badgeColor ?? p.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: valueColor ?? p.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            footer,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: p.textMuted,
            ),
          ),
          if (dualBarRatio != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 4,
                child: Row(
                  children: [
                    Expanded(
                      flex: (dualBarRatio! * 100).round().clamp(5, 95),
                      child: Container(color: p.accent),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: ((1 - dualBarRatio!) * 100).round().clamp(5, 95),
                      child: Container(color: p.secondaryAccent),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
            color: selected ? p.accent : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _HostBoardCard extends StatelessWidget {
  const _HostBoardCard({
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

  /// True while a newer reading is being fetched but the previous one is
  /// still displayed.
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTerminal;
  final VoidCallback onEditHost;

  String _formatMb(int mb) {
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)}G';
    return '${mb}M';
  }

  String _compactLoad(String loadAvg) {
    final first = loadAvg.trim().split(RegExp(r'\s+')).firstOrNull;
    return first == null || first.isEmpty ? loadAvg : '负载 $first';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final statusColor = metrics == null
        ? p.textMuted
        : metrics!.isLoading
            ? p.warning
            : metrics!.hasError
                ? p.danger
                : p.success;

    final latency = metrics?.value?.latencyMs;
    final latencyColor = latency == null
        ? p.textMuted
        : latency < 120
            ? p.success
            : latency < 350
                ? p.warning
                : p.accent;

    return _GlassCard(
      borderRadius: 13,
      accentTint: metrics?.hasError == true ? p.danger : p.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            child: Row(
              children: [
                // Themed Host Icon Tile with live corner status dot
                SizedBox(
                  width: 32,
                  height: 32,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              p.accent.withValues(alpha: 0.22),
                              p.secondaryAccent.withValues(alpha: 0.16),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Icon(p.icons.host, size: 16, color: p.accent),
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 9.5,
                          height: 9.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor,
                            border: Border.all(color: p.surface, width: 1.8),
                            boxShadow: [
                              BoxShadow(
                                color: statusColor.withValues(alpha: 0.6),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              host.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          if (metrics?.value != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: p.surfaceSubtle,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: p.border.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                '${metrics!.value!.cpuCores}C · ${metrics!.value!.arch}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        host.addressLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (latency != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: latencyColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: latencyColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '${latency}ms',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: latencyColor,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: '刷新节点',
                  onPressed: onRefresh,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.refresh, size: 16, color: p.textSecondary),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border.withValues(alpha: 0.45)),

          // Body
          if (refreshing) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: metrics == null
                ? Row(
                    children: [
                      Text(
                        '尚未采集该节点状态',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                      const Spacer(),
                      OutlinedButton(
                        onPressed: onRefresh,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text('立即采集', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  )
                : metrics!.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                    error: (e, _) => Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            '采集失败：$e',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: p.danger),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: onEditHost,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 27),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text(
                            '修改配置',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    data: (m) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 3 Radial Speedometer Gauges for CPU / Memory / Disk
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: p.border.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _RadialMetricDial(
                                  label: 'CPU',
                                  progress: m.cpuPercent,
                                  detail: _compactLoad(m.loadAvg),
                                  accent: p.accent,
                                ),
                              ),
                              Expanded(
                                child: _RadialMetricDial(
                                  label: '内存',
                                  progress: m.memPercent,
                                  detail:
                                      '${_formatMb(m.memUsedMb)}/${_formatMb(m.memTotalMb)}',
                                  accent: p.secondaryAccent,
                                ),
                              ),
                              Expanded(
                                child: _RadialMetricDial(
                                  label: '磁盘',
                                  progress: m.diskPercent,
                                  detail:
                                      '${m.diskUsedLabel}/${m.diskTotalLabel}',
                                  accent: p.success,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 11),

                        // Structured Telemetry Chips
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _StatChip(
                              icon: Icons.swap_vert_rounded,
                              text:
                                  '↓${ServerMetrics.formatBytes(m.rxBytes)} ↑${ServerMetrics.formatBytes(m.txBytes)}',
                            ),
                            _StatChip(
                              icon: p.icons.tabDocker,
                              text: 'Docker ${m.dockerRunning}/${m.dockerTotal}',
                              accentColor: m.dockerRunning > 0
                                  ? p.success
                                  : null,
                            ),
                            _StatChip(
                              icon: Icons.hub_outlined,
                              text: 'TCP ${m.tcpEstablished}',
                            ),
                            _StatChip(
                              icon: Icons.schedule_rounded,
                              text: m.uptime,
                            ),
                          ],
                        ),
                        if (m.topProcesses.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 6,
                            runSpacing: 5,
                            children: [
                              for (final proc in m.topProcesses.take(2))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.consoleBg.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: p.border.withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: p.accent,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          proc,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 10.5,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
          ),

          // Footer actions
          Divider(height: 1, color: p.border.withValues(alpha: 0.45)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (metrics?.value != null)
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.developer_board_rounded,
                          size: 13,
                          color: p.textMuted,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            metrics!.value!.osName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Spacer(),
                OutlinedButton.icon(
                  onPressed: onOpenTerminal,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                  ),
                  icon: Icon(p.icons.terminal, size: 13),
                  label: const Text('终端', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: onOpenWorkspace,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 13.5),
                  label: const Text('工作台', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RadialMetricDial extends StatelessWidget {
  const _RadialMetricDial({
    required this.label,
    required this.progress,
    required this.detail,
    required this.accent,
  });

  final String label;
  final double progress;
  final String detail;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final clamped = progress.clamp(0.0, 1.0);
    final dialColor = clamped > 0.85
        ? p.danger
        : clamped > 0.65
            ? p.warning
            : accent;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 76,
          height: 64,
          child: CustomPaint(
            painter: _ArcGaugePainter(
              progress: clamped,
              color: dialColor,
              trackColor: p.border.withValues(alpha: 0.35),
              strokeWidth: 4.8,
              fullCircle: false,
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  '${(clamped * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: dialColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            color: p.textMuted,
          ),
        ),
      ],
    );
  }
}

class _ArcGaugePainter extends CustomPainter {
  _ArcGaugePainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
    required this.fullCircle,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;
  final bool fullCircle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + (fullCircle ? 0 : 3));
    final radius = math.min(size.width, size.height) / 2 - strokeWidth;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final startAngle = fullCircle ? -math.pi / 2 : math.pi * 0.78;
    final totalSweep = fullCircle ? math.pi * 2 : math.pi * 1.44;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, totalSweep, false, trackPaint);

    if (progress > 0.005) {
      final sweep = totalSweep * progress.clamp(0.02, 1.0);
      // Soft neon glow behind active arc
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 3
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawArc(rect, startAngle, sweep, false, glowPaint);

      final fgPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, sweep, false, fgPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArcGaugePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.text,
    this.accentColor,
  });

  final IconData icon;
  final String text;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      decoration: BoxDecoration(
        color: p.surfaceSubtle.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accentColor != null
              ? accentColor!.withValues(alpha: 0.35)
              : p.border.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: accentColor ?? p.textMuted),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
