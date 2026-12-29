import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class SpeedTestPanel extends ConsumerWidget {
  const SpeedTestPanel({
    super.key,
    required this.host,
    required this.allHosts,
  });

  final VpsHost? host;
  final List<VpsHost> allHosts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currentHost = host;
    if (currentHost == null) {
      return Center(
        child: Text(
          '请先选择一台 VPS 主机',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
      );
    }

    final speedAsync = ref.watch(speedMapProvider)[currentHost.id];
    final isRunning = speedAsync?.isLoading == true;

    void startTest() {
      ref.read(speedMapProvider.notifier).runForHost(currentHost, allHosts);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'VPS 网络测速与延迟诊断',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '零安装依赖：基于 curl + ping 实测 Cloudflare 上下行带宽、出口 IP 与线路延迟',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: isRunning ? null : startTest,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 29),
                padding: const EdgeInsets.symmetric(horizontal: 11),
              ),
              icon: isRunning
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.speed, size: 15),
              label: Text(
                isRunning ? '测速中...' : '开始测速',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (speedAsync == null)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Icon(Icons.speed_outlined, size: 34, color: p.textMuted),
                const SizedBox(height: 10),
                Text(
                  '一键测试 ${currentHost.name} 的网络性能',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '将自动探测：本机 → VPS 延迟、Cloudflare 25MB 下行 / 5MB 上行带宽、出口 IP 与地区、以及常用目标/节点间 Ping',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: startTest,
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('立即测速（约 8~15 秒）'),
                ),
              ],
            ),
          )
        else if (speedAsync.isLoading)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                const SizedBox(height: 12),
                Text(
                  '正在测速中（下载 25MB + 上传 5MB + 多目标延迟探测）...',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
              ],
            ),
          )
        else if (speedAsync.hasError)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Text(
              '测速失败：${speedAsync.error}',
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          )
        else
          _SpeedReportView(report: speedAsync.value!),
      ],
    );
  }
}

class _SpeedReportView extends StatelessWidget {
  const _SpeedReportView({required this.report});

  final NetworkSpeedReport report;

  String _fmtMbps(double? v) => v == null ? '-' : '${v.toStringAsFixed(1)} Mbps';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lp = report.localPing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 3 KPI cards side-by-side even on standard desktop widths
        LayoutBuilder(
          builder: (ctx, constraints) {
            final cols = constraints.maxWidth >= 420 ? 3 : 1;
            const gap = 8.0;
            final w = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: w,
                  child: _SpeedKpiCard(
                    icon: Icons.south_rounded,
                    iconColor: p.success,
                    label: '下行带宽',
                    value: _fmtMbps(report.downloadMbps),
                    sub: report.ttfbMs != null
                        ? 'TTFB ${report.ttfbMs}ms · CF'
                        : 'Cloudflare 25MB',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _SpeedKpiCard(
                    icon: Icons.north_rounded,
                    iconColor: p.accent,
                    label: '上行带宽',
                    value: _fmtMbps(report.uploadMbps),
                    sub: 'Cloudflare 5MB',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: _SpeedKpiCard(
                    icon: Icons.network_ping,
                    iconColor: (lp?.avgMs ?? 999) < 120
                        ? p.success
                        : (lp?.avgMs ?? 999) < 250
                            ? p.warning
                            : p.danger,
                    label: '本机 → VPS',
                    value: lp?.avgMs != null ? '${lp!.avgMs} ms' : '超时',
                    sub: lp != null && lp.minMs != null
                        ? '${lp.minMs}~${lp.maxMs}ms · 丢包 ${lp.lossPercent}%'
                        : 'TCP 握手采样',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),

        // Exit IP & ASN info card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Icon(Icons.public, size: 17, color: p.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '出口 IP：${report.exitIp}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          report.exitLocation,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '运营商 / ASN：${report.exitOrg}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              if (report.exitIp != '-')
                IconButton(
                  tooltip: '复制出口 IP',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: report.exitIp));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已复制出口 IP：${report.exitIp}')),
                    );
                  },
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.copy, size: 14.5, color: p.textSecondary),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Outbound latency table
        if (report.latencyTargets.isNotEmpty) ...[
          Text(
            'VPS 出站延迟（Ping 3 次均值）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 7),
          Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < report.latencyTargets.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.border),
                  _LatencyRow(item: report.latencyTargets[i]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SpeedKpiCard extends StatelessWidget {
  const _SpeedKpiCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13.5, color: iconColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

class _LatencyRow extends StatelessWidget {
  const _LatencyRow({required this.item});

  final LatencyTargetResult item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ms = item.avgMs;
    final color = ms == null
        ? p.danger
        : ms < 60
            ? p.success
            : ms < 180
                ? p.warning
                : p.danger;
    final barRatio = ms == null ? 0.0 : (ms / 300.0).clamp(0.05, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 116,
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: p.textPrimary,
              ),
            ),
          ),
          SizedBox(
            width: 126,
            child: Text(
              item.target,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: p.textMuted,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: barRatio,
                minHeight: 5,
                backgroundColor: p.surfaceSubtle,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 82,
            child: Text(
              ms == null ? '超时' : '${ms.toStringAsFixed(1)} ms',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
