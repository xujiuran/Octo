import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/server_metrics.dart';
import '../../../core/models/vps_host.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/app_theme.dart';

class OrbHostTelemetryCard extends ConsumerStatefulWidget {
  const OrbHostTelemetryCard({
    super.key,
    required this.host,
    required this.metrics,
    required this.onRefresh,
    required this.onOpenTerminal,
    required this.onEditHost,
  });

  final VpsHost host;
  final AsyncValue<ServerMetrics>? metrics;
  final VoidCallback onRefresh;
  final VoidCallback onOpenTerminal;
  final VoidCallback onEditHost;

  @override
  ConsumerState<OrbHostTelemetryCard> createState() =>
      OrbHostTelemetryCardState();
}

class OrbHostTelemetryCardState
    extends ConsumerState<OrbHostTelemetryCard> {
  bool _expanded = false;

  String _formatMb(int mb) {
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)}G';
    }
    return '${mb}M';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final metrics = widget.metrics;
    final host = widget.host;
    final refreshing = ref.watch(metricsRefreshingProvider).contains(host.id);
    final statusColor = metrics == null
        ? p.textMuted
        : metrics.isLoading
            ? p.warning
            : metrics.hasError
                ? p.danger
                : p.success;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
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
                Text(
                  host.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    metrics?.value != null
                        ? '${host.addressLabel}  ·  ${metrics!.value!.cpuCores}C ${metrics.value!.arch}'
                        : host.addressLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: p.textMuted,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                  ),
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 15,
                  ),
                  label: Text(
                    _expanded ? '收起' : '详情',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: widget.onOpenTerminal,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('终端', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: widget.onRefresh,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('刷新', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          if (refreshing) const LinearProgressIndicator(minHeight: 2),
          if (metrics == null || metrics.isLoading)
            const LinearProgressIndicator(minHeight: 2)
          else
            metrics.when(
              loading: () => const LinearProgressIndicator(minHeight: 2),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 15, color: p.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '连接失败：$e',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.danger),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: widget.onEditHost,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 27),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.tune, size: 13.5),
                      label: const Text(
                        '修改配置',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              data: (m) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final useFourCols = constraints.maxWidth >= 740;
                        final cols = useFourCols ? 4 : 2;
                        const gap = 14.0;
                        final cellWidth =
                            (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: cellWidth,
                              child: TelemetryCell(
                                label: 'CPU (${m.cpuCores}核)',
                                value:
                                    '${(m.cpuPercent * 100).toStringAsFixed(0)}%',
                                subLabel: '负载 ${m.loadAvg}',
                                progress: m.cpuPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: TelemetryCell(
                                label: '内存',
                                value:
                                    '${_formatMb(m.memUsedMb)} / ${_formatMb(m.memTotalMb)}',
                                subLabel:
                                    '${(m.memPercent * 100).toStringAsFixed(0)}% 已用',
                                progress: m.memPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: TelemetryCell(
                                label: '磁盘 (/)',
                                value: '${m.diskUsedLabel} / ${m.diskTotalLabel}',
                                subLabel:
                                    '${(m.diskPercent * 100).toStringAsFixed(0)}% 已用',
                                progress: m.diskPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'Docker · 延迟',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        '${m.dockerRunning}/${m.dockerTotal} · ${m.latencyMs}ms',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: m.dockerRunning > 0
                                              ? p.success
                                              : p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '↓ ${ServerMetrics.formatBytes(m.rxBytes)}   ↑ ${ServerMetrics.formatBytes(m.txBytes)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (_expanded) ...[
                    Divider(height: 1, color: p.border),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle.withValues(alpha: 0.65),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(11),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 20,
                            runSpacing: 8,
                            children: [
                              DetailKv(label: '系统', value: m.osName),
                              DetailKv(
                                label: '内核',
                                value: '${m.kernel} (${m.arch})',
                              ),
                              DetailKv(label: '运行时间', value: m.uptime),
                              DetailKv(
                                label: 'Swap',
                                value: m.swapTotalMb > 0
                                    ? '${_formatMb(m.swapUsedMb)} / ${_formatMb(m.swapTotalMb)}'
                                    : '未启用',
                              ),
                              DetailKv(
                                label: 'TCP 连接',
                                value: '${m.tcpEstablished} 个',
                              ),
                              DetailKv(
                                label: '进程数',
                                value: '${m.processCount}',
                              ),
                            ],
                          ),
                          if (m.topProcesses.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              '资源占用 Top 3 进程',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final proc in m.topProcesses)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.surface,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Text(
                                      proc,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class DetailKv extends StatelessWidget {
  const DetailKv({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label：',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }
}

class TelemetryCell extends StatelessWidget {
  const TelemetryCell({
    super.key,
    required this.label,
    required this.value,
    required this.subLabel,
    required this.progress,
  });

  final String label;
  final String value;
  final String subLabel;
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
            Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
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
            minHeight: 4.5,
            backgroundColor: p.surfaceSubtle,
            color: barColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: p.textMuted,
          ),
        ),
      ],
    );
  }
}
