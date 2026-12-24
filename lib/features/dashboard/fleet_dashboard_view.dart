import 'dart:async';

import 'package:flutter/material.dart';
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
  bool _autoRefresh = false;
  bool _showTopologyRace = false;
  bool _isRacing = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleAutoRefresh(bool enabled) {
    setState(() => _autoRefresh = enabled);
    _timer?.cancel();
    if (enabled) {
      _refreshAll();
      _timer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) _refreshAll();
      });
    }
  }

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
    final hosts = widget.hosts;

    if (hosts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.dashboard_outlined, size: 42, color: p.textMuted),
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
                    icon: const Icon(Icons.radar, size: 16),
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

    // Aggregate KPI stats across hosts that have fetched data.
    var onlineCount = 0;
    var totalDockerRunning = 0;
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
        totalMemUsedMb += m.memUsedMb;
        totalMemTotalMb += m.memTotalMb;
        totalLatencyMs += m.latencyMs;
        totalRxBytes += m.rxBytes;
        totalTxBytes += m.txBytes;
      }
    }

    final avgLatency =
        onlineCount > 0 ? (totalLatencyMs / onlineCount).round() : 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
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

        // Cyber Ops Companion Banner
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
                '自动刷新 15s',
                style: TextStyle(fontSize: 12, color: p.textSecondary),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 26,
                child: FittedBox(
                  child: Switch(
                    value: _autoRefresh,
                    onChanged: _toggleAutoRefresh,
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

        // Top 4 KPI summary cards
        LayoutBuilder(
          builder: (ctx, constraints) {
            final cols = constraints.maxWidth >= 700 ? 4 : 2;
            const gap = 10.0;
            final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: w,
                  child: _KpiSummaryTile(
                    label: '在线节点',
                    value: '$onlineCount / ${hosts.length}',
                    sub: onlineCount == hosts.length ? '全部在线' : '点击刷新探测全部',
                    valueColor: onlineCount > 0 ? p.success : p.textPrimary,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiSummaryTile(
                    label: '总内存占用',
                    value: totalMemTotalMb > 0
                        ? '${_formatMb(totalMemUsedMb)} / ${_formatMb(totalMemTotalMb)}'
                        : '-',
                    sub: totalMemTotalMb > 0
                        ? '利用率 ${(totalMemUsedMb * 100 / totalMemTotalMb).toStringAsFixed(0)}%'
                        : '等待采集',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiSummaryTile(
                    label: 'Docker 运行中',
                    value: '$totalDockerRunning',
                    sub: avgLatency > 0 ? '平均延迟 ${avgLatency}ms' : '跨节点汇总',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _KpiSummaryTile(
                    label: '累计流量汇总',
                    value: '↑ ${ServerMetrics.formatBytes(totalTxBytes)}',
                    sub: '↓ ${ServerMetrics.formatBytes(totalRxBytes)}',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),

        // Per-host board cards grid
        LayoutBuilder(
          builder: (ctx, constraints) {
            final cols = constraints.maxWidth >= 740 ? 2 : 1;
            const gap = 12.0;
            final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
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
            color: selected ? p.textPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _KpiSummaryTile extends StatelessWidget {
  const _KpiSummaryTile({
    required this.label,
    required this.value,
    required this.sub,
    this.valueColor,
  });

  final String label;
  final String value;
  final String sub;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: valueColor ?? p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _HostBoardCard extends StatelessWidget {
  const _HostBoardCard({
    required this.host,
    required this.metrics,
    required this.onRefresh,
    required this.onOpenWorkspace,
    required this.onOpenTerminal,
    required this.onEditHost,
  });

  final VpsHost host;
  final AsyncValue<ServerMetrics>? metrics;
  final VoidCallback onRefresh;
  final VoidCallback onOpenWorkspace;
  final VoidCallback onOpenTerminal;
  final VoidCallback onEditHost;

  String _formatMb(int mb) {
    if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)}G';
    return '${mb}M';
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

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 8),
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
                                fontSize: 14,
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
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: p.surfaceSubtle,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${metrics!.value!.cpuCores}C · ${metrics!.value!.arch}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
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
                if (metrics?.value != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: p.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '${metrics!.value!.latencyMs}ms',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.success,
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
          Divider(height: 1, color: p.border),

          // Body
          Padding(
            padding: const EdgeInsets.all(14),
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
                      padding: EdgeInsets.symmetric(vertical: 18),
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
                        _BoardBarRow(
                          label: 'CPU',
                          value:
                              '${(m.cpuPercent * 100).toStringAsFixed(0)}%  (负载 ${m.loadAvg})',
                          progress: m.cpuPercent,
                        ),
                        const SizedBox(height: 10),
                        _BoardBarRow(
                          label: '内存',
                          value:
                              '${_formatMb(m.memUsedMb)} / ${_formatMb(m.memTotalMb)} (${(m.memPercent * 100).toStringAsFixed(0)}%)',
                          progress: m.memPercent,
                        ),
                        const SizedBox(height: 10),
                        _BoardBarRow(
                          label: '磁盘',
                          value:
                              '${m.diskUsedLabel} / ${m.diskTotalLabel} (${(m.diskPercent * 100).toStringAsFixed(0)}%)',
                          progress: m.diskPercent,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: [
                            _MiniStat(
                              icon: Icons.swap_vert,
                              text:
                                  '↓${ServerMetrics.formatBytes(m.rxBytes)} ↑${ServerMetrics.formatBytes(m.txBytes)}',
                            ),
                            _MiniStat(
                              icon: Icons.widgets_outlined,
                              text: 'Docker ${m.dockerRunning}/${m.dockerTotal}',
                            ),
                            _MiniStat(
                              icon: Icons.hub_outlined,
                              text: 'TCP ${m.tcpEstablished}',
                            ),
                            _MiniStat(
                              icon: Icons.schedule,
                              text: m.uptime,
                            ),
                          ],
                        ),
                        if (m.topProcesses.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Top: ${m.topProcesses.take(2).join("  ·  ")}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),

          // Footer actions
          Divider(height: 1, color: p.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (metrics?.value != null)
                  Expanded(
                    child: Text(
                      metrics!.value!.osName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  )
                else
                  const Spacer(),
                TextButton(
                  onPressed: onOpenTerminal,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('终端', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: onOpenWorkspace,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                  ),
                  child: const Text('进入工作台', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardBarRow extends StatelessWidget {
  const _BoardBarRow({
    required this.label,
    required this.value,
    required this.progress,
  });

  final String label;
  final String value;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final barColor = progress > 0.85
        ? p.danger
        : progress > 0.65
            ? p.warning
            : p.accent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: p.surfaceSubtle,
            color: barColor,
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: p.textMuted),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: p.textSecondary,
          ),
        ),
      ],
    );
  }
}
