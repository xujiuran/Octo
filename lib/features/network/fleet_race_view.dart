import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class _RaceNodeResult {
  const _RaceNodeResult({
    required this.host,
    this.progress = 0,
    this.localPingMs,
    this.cfPingMs,
    this.downloadMbps,
    this.peerPingsMs = const {},
    this.done = false,
    this.error,
  });

  final VpsHost host;
  final double progress;
  final int? localPingMs;
  final double? cfPingMs;
  final double? downloadMbps;
  final Map<String, double> peerPingsMs;
  final bool done;
  final String? error;

  _RaceNodeResult copyWith({
    double? progress,
    int? localPingMs,
    double? cfPingMs,
    double? downloadMbps,
    Map<String, double>? peerPingsMs,
    bool? done,
    String? error,
  }) {
    return _RaceNodeResult(
      host: host,
      progress: progress ?? this.progress,
      localPingMs: localPingMs ?? this.localPingMs,
      cfPingMs: cfPingMs ?? this.cfPingMs,
      downloadMbps: downloadMbps ?? this.downloadMbps,
      peerPingsMs: peerPingsMs ?? this.peerPingsMs,
      done: done ?? this.done,
      error: error ?? this.error,
    );
  }
}

class FleetRaceView extends ConsumerStatefulWidget {
  const FleetRaceView({
    super.key,
    required this.hosts,
    required this.onOpenHost,
    this.onRacingChanged,
  });

  final List<VpsHost> hosts;
  final void Function(VpsHost host) onOpenHost;
  final ValueChanged<bool>? onRacingChanged;

  @override
  ConsumerState<FleetRaceView> createState() => _FleetRaceViewState();
}

class _FleetRaceViewState extends ConsumerState<FleetRaceView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  bool _racing = false;
  Map<String, _RaceNodeResult> _results = {};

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

  Future<void> _startRace() async {
    final hosts = widget.hosts;
    if (hosts.isEmpty || _racing) return;

    setState(() {
      _racing = true;
      _results = {
        for (final h in hosts) h.id: _RaceNodeResult(host: h, progress: 0.12),
      };
    });
    widget.onRacingChanged?.call(true);
    unawaited(ref.read(opsStatsProvider.notifier).recordRaceRun());

    final pool = ref.read(sshPoolProvider);
    final storage = ref.read(appStorageProvider);

    await Future.wait(
      hosts.map((host) async {
        try {
          // 1. Local Mac -> VPS TCP Ping
          final localPing = await pool.pingHostTcp(host, attempts: 3);
          if (!mounted) return;
          setState(() {
            _results[host.id] = _results[host.id]!.copyWith(
              localPingMs: localPing.avgMs,
              progress: 0.42,
            );
          });

          // 2. VPS -> Cloudflare 10MB fast download + peer pings
          final secret = await storage.loadHostSecret(host.id);
          final peers = hosts
              .where((other) => other.id != host.id && other.host.isNotEmpty)
              .toList();
          final peerLines = peers
              .where((p) => RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(p.host))
              .map((p) => '${p.id}|${p.host}')
              .join('\n');

          final script = '''
LC_ALL=C sh -c '
CF=\$(ping -c 2 -W 2 1.1.1.1 2>/dev/null | awk -F"/" "/rtt|round-trip/{print \\\$5}" | head -n 1)
echo "CF:\$CF"
DL=\$(curl -4 -sS -m 15 -o /dev/null -w "%{speed_download}" "https://speed.cloudflare.com/__down?bytes=10000000" 2>/dev/null || echo "0")
echo "DL:\$DL"
cat << "EOF_PEERS" | while IFS="|" read -r PID PHOST; do
  [ -z "\$PHOST" ] && continue
  AVG=\$(ping -c 2 -W 2 "\$PHOST" 2>/dev/null | awk -F"/" "/rtt|round-trip/{print \\\$5}" | head -n 1)
  echo "PEER:\$PID||\$AVG"
done
$peerLines
EOF_PEERS
'
''';

          final res = await pool.runCommand(
            host: host,
            secret: secret,
            command: script,
          );

          double? cfPing;
          double? dlMbps;
          final peerPings = <String, double>{};

          for (final line in res.output.split('\n')) {
            if (line.startsWith('CF:')) {
              cfPing = double.tryParse(line.substring(3).trim());
            } else if (line.startsWith('DL:')) {
              final bps = double.tryParse(line.substring(3).trim()) ?? 0;
              if (bps > 0) dlMbps = (bps * 8) / 1000000.0;
            } else if (line.startsWith('PEER:')) {
              final parts = line.substring(5).split('||');
              if (parts.length == 2) {
                final v = double.tryParse(parts[1].trim());
                if (v != null) peerPings[parts[0].trim()] = v;
              }
            }
          }

          if (!mounted) return;
          setState(() {
            _results[host.id] = _results[host.id]!.copyWith(
              cfPingMs: cfPing,
              downloadMbps: dlMbps,
              peerPingsMs: peerPings,
              progress: 1.0,
              done: true,
            );
          });
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _results[host.id] = _results[host.id]!.copyWith(
              progress: 1.0,
              done: true,
              error: e.toString(),
            );
          });
        }
      }),
    );

    if (!mounted) return;
    setState(() => _racing = false);
    widget.onRacingChanged?.call(false);
  }

  /// Computes best direct or 1-hop relay suggestion when peer pings exist.
  String? _computeBestRouteHint() {
    if (_results.length < 2) return null;
    final doneList = _results.values
        .where((r) => r.done && r.error == null && r.localPingMs != null)
        .toList();
    if (doneList.isEmpty) return null;

    // Find best relay improvement: Local -> A -> B < Local -> B
    String? bestRelay;
    var bestSaving = 15.0; // only mention if saves >= 15ms
    for (final relay in doneList) {
      for (final target in doneList) {
        if (relay.host.id == target.host.id) continue;
        final hopMs = relay.peerPingsMs[target.host.id];
        if (hopMs == null) continue;
        final viaTotal = relay.localPingMs! + hopMs;
        final direct = target.localPingMs!.toDouble();
        final saving = direct - viaTotal;
        if (saving > bestSaving) {
          bestSaving = saving;
          bestRelay =
              '最优中转发现：本机 → ${relay.host.name} → ${target.host.name} 预计 ${viaTotal.toStringAsFixed(0)}ms（比直连快 ${saving.toStringAsFixed(0)}ms）';
        }
      }
    }
    return bestRelay;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hosts = widget.hosts;
    final metricsMap = ref.watch(metricsMapProvider);

    // Rank hosts by download speed first, then lowest local ping.
    final ranked = hosts.map((h) {
      return _results[h.id] ??
          _RaceNodeResult(
            host: h,
            localPingMs: metricsMap[h.id]?.value?.latencyMs,
          );
    }).toList()
      ..sort((a, b) {
        final aOk = a.error == null;
        final bOk = b.error == null;
        if (aOk != bOk) return aOk ? -1 : 1;
        final dlCmp = (b.downloadMbps ?? -1).compareTo(a.downloadMbps ?? -1);
        if (dlCmp != 0) return dlCmp;
        return (a.localPingMs ?? 99999).compareTo(b.localPingMs ?? 99999);
      });

    final maxMbps = ranked.fold<double>(
      100.0,
      (prev, r) => math.max(prev, r.downloadMbps ?? 0),
    );
    final championId =
        ranked.isNotEmpty && ranked.first.done && ranked.first.error == null
            ? ranked.first.host.id
            : null;
    final relayHint = _computeBestRouteHint();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Live Mesh Topology Card
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
                child: Row(
                  children: [
                    Icon(Icons.hub_outlined, size: 16, color: p.accent),
                    const SizedBox(width: 7),
                    Text(
                      '实时节点拓扑与延迟赛马',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _racing ? null : _startRace,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 29),
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                      ),
                      icon: _racing
                          ? const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.flag_rounded, size: 15),
                      label: Text(
                        _racing ? '赛马测速中...' : '全节点开跑',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.border),
              SizedBox(
                height: math.max(210.0, hosts.length * 64.0 + 36.0),
                width: double.infinity,
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) => CustomPaint(
                    painter: _MeshTopologyPainter(
                      hosts: hosts,
                      results: _results,
                      metricsMap: metricsMap,
                      championId: championId,
                      t: _pulseCtrl.value,
                      palette: p,
                    ),
                  ),
                ),
              ),
              if (relayHint != null) ...[
                Divider(height: 1, color: p.border),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(11),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.bolt, size: 15, color: p.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          relayHint,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Speed Race Leaderboard
        Text(
          '赛马排行榜（并发 10MB 下载 + 本机延迟）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < ranked.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.border),
                _RaceTrackRow(
                  rank: i + 1,
                  result: ranked[i],
                  maxMbps: maxMbps,
                  isChampion: ranked[i].host.id == championId,
                  onTap: () => widget.onOpenHost(ranked[i].host),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RaceTrackRow extends StatelessWidget {
  const _RaceTrackRow({
    required this.rank,
    required this.result,
    required this.maxMbps,
    required this.isChampion,
    required this.onTap,
  });

  final int rank;
  final _RaceNodeResult result;
  final double maxMbps;
  final bool isChampion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasSpeed = result.downloadMbps != null;
    final ratio = hasSpeed
        ? (result.downloadMbps! / maxMbps).clamp(0.06, 1.0)
        : result.progress;
    final barColor = result.error != null
        ? p.danger
        : isChampion
            ? p.success
            : p.accent;

    final medal = switch (rank) {
      1 when isChampion => '👑',
      1 => '#1',
      2 => '#2',
      3 => '#3',
      _ => '#$rank',
    };

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    medal,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isChampion ? p.warning : p.textMuted,
                    ),
                  ),
                ),
                Text(
                  result.host.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  result.host.host,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: p.textMuted,
                  ),
                ),
                const Spacer(),
                if (result.error != null)
                  Text(
                    '测速失败',
                    style: TextStyle(fontSize: 11.5, color: p.danger),
                  )
                else ...[
                  if (result.localPingMs != null)
                    Text(
                      '本机 ${result.localPingMs}ms',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: p.textSecondary,
                      ),
                    ),
                  if (result.cfPingMs != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      'CF ${result.cfPingMs!.toStringAsFixed(1)}ms',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 92,
                    child: Text(
                      hasSpeed
                          ? '${result.downloadMbps!.toStringAsFixed(1)} Mbps'
                          : (result.progress > 0 ? '测速中...' : '待开跑'),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: hasSpeed ? barColor : p.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: p.surfaceSubtle,
                color: barColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeshTopologyPainter extends CustomPainter {
  _MeshTopologyPainter({
    required this.hosts,
    required this.results,
    required this.metricsMap,
    required this.championId,
    required this.t,
    required this.palette,
  });

  final List<VpsHost> hosts;
  final Map<String, _RaceNodeResult> results;
  final Map<String, AsyncValue<dynamic>> metricsMap;
  final String? championId;
  final double t;
  final AppColors palette;

  Offset _quadBezier(Offset p0, Offset p1, Offset p2, double u) {
    final inv = 1 - u;
    return Offset(
      inv * inv * p0.dx + 2 * inv * u * p1.dx + u * u * p2.dx,
      inv * inv * p0.dy + 2 * inv * u * p1.dy + u * u * p2.dy,
    );
  }

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    double fontSize = 11,
    FontWeight weight = FontWeight.w600,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: weight,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final leftCenter = Offset(72, size.height * 0.5);
    final rightCenter = Offset(size.width - 78, size.height * 0.5);
    final midX = size.width * 0.5;

    final nodePositions = <String, Offset>{};
    final count = hosts.length;
    for (var i = 0; i < count; i++) {
      final y = count == 1
          ? size.height * 0.5
          : 44.0 + (size.height - 88.0) * (i / (count - 1));
      nodePositions[hosts[i].id] = Offset(midX, y);
    }

    // Draw peer-to-peer dashed arcs between VPS nodes
    final peerLinePaint = Paint()
      ..color = palette.borderStrong
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < hosts.length; i++) {
      for (var j = i + 1; j < hosts.length; j++) {
        final a = hosts[i];
        final b = hosts[j];
        final pa = nodePositions[a.id]!;
        final pb = nodePositions[b.id]!;
        final ctrl = Offset(midX + 54, (pa.dy + pb.dy) / 2);
        final path = Path()
          ..moveTo(pa.dx, pa.dy)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, pb.dx, pb.dy);
        canvas.drawPath(path, peerLinePaint);

        final peerMs = results[a.id]?.peerPingsMs[b.id] ??
            results[b.id]?.peerPingsMs[a.id];
        if (peerMs != null) {
          final midPt = _quadBezier(pa, ctrl, pb, 0.5);
          _drawLabel(
            canvas,
            '${peerMs.toStringAsFixed(0)}ms',
            midPt + const Offset(18, 0),
            color: palette.textMuted,
            fontSize: 9.5,
            weight: FontWeight.w500,
          );
        }
      }
    }

    // Draw Local -> VPS and VPS -> Cloudflare curves + animated pulses
    for (var i = 0; i < hosts.length; i++) {
      final h = hosts[i];
      final pos = nodePositions[h.id]!;
      final res = results[h.id];
      final hasErr = res?.error != null || metricsMap[h.id]?.hasError == true;
      final pingMs = res?.localPingMs;

      final linkColor = hasErr
          ? palette.danger
          : pingMs == null
              ? palette.borderStrong
              : pingMs < 100
                  ? palette.success
                  : pingMs < 240
                      ? palette.warning
                      : palette.danger;

      final linePaint = Paint()
        ..color = linkColor.withValues(alpha: 0.45)
        ..strokeWidth = h.id == championId ? 2.2 : 1.5
        ..style = PaintingStyle.stroke;

      // Left -> Mid
      final c1 = Offset((leftCenter.dx + pos.dx) * 0.5, pos.dy);
      final p1 = Path()
        ..moveTo(leftCenter.dx + 34, leftCenter.dy)
        ..quadraticBezierTo(c1.dx, c1.dy, pos.dx - 46, pos.dy);
      canvas.drawPath(p1, linePaint);

      // Mid -> Right
      final c2 = Offset((pos.dx + rightCenter.dx) * 0.5, pos.dy);
      final p2 = Path()
        ..moveTo(pos.dx + 46, pos.dy)
        ..quadraticBezierTo(c2.dx, c2.dy, rightCenter.dx - 38, rightCenter.dy);
      canvas.drawPath(p2, linePaint);

      // Animated data pulse dots (faster when ping is lower!)
      if (!hasErr) {
        final speedFactor = pingMs == null
            ? 1.0
            : (260.0 / math.max(55.0, pingMs.toDouble())).clamp(0.7, 2.2);
        final phase = (t * speedFactor + i * 0.27) % 1.0;

        final dot1 = _quadBezier(
          Offset(leftCenter.dx + 34, leftCenter.dy),
          c1,
          Offset(pos.dx - 46, pos.dy),
          phase,
        );
        final dot2 = _quadBezier(
          Offset(pos.dx + 46, pos.dy),
          c2,
          Offset(rightCenter.dx - 38, rightCenter.dy),
          (phase + 0.5) % 1.0,
        );
        final pulseColor =
            h.id == championId ? palette.success : palette.accent;
        canvas.drawCircle(dot1, 3.2, Paint()..color = pulseColor);
        canvas.drawCircle(
          dot2,
          2.8,
          Paint()..color = pulseColor.withValues(alpha: 0.8),
        );
      }

      // Draw VPS node pill
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: pos, width: 92, height: 34),
        const Radius.circular(8),
      );
      canvas.drawRRect(pillRect, Paint()..color = palette.surface);
      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = h.id == championId ? palette.success : linkColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = h.id == championId ? 1.8 : 1.1,
      );
      _drawLabel(
        canvas,
        h.id == championId ? '👑 ${h.name}' : h.name,
        pos + const Offset(0, -4),
        color: palette.textPrimary,
        fontSize: 11.5,
      );
      _drawLabel(
        canvas,
        hasErr
            ? '离线'
            : pingMs != null
                ? '${pingMs}ms'
                : '待测',
        pos + const Offset(0, 9),
        color: hasErr ? palette.danger : palette.textMuted,
        fontSize: 9.5,
        weight: FontWeight.w500,
      );
    }

    // Draw Left Node (Local Mac)
    final macRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: leftCenter, width: 68, height: 42),
      const Radius.circular(9),
    );
    canvas.drawRRect(macRect, Paint()..color = palette.accentSoft);
    canvas.drawRRect(
      macRect,
      Paint()
        ..color = palette.accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    _drawLabel(canvas, '本机', leftCenter + const Offset(0, -5), color: palette.accent);
    _drawLabel(
      canvas,
      '起点',
      leftCenter + const Offset(0, 9),
      color: palette.textMuted,
      fontSize: 9.5,
      weight: FontWeight.w400,
    );

    // Draw Right Node (Cloudflare / Internet)
    final cfRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: rightCenter, width: 76, height: 42),
      const Radius.circular(9),
    );
    canvas.drawRRect(cfRect, Paint()..color = palette.surfaceSubtle);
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
    );
    _drawLabel(
      canvas,
      '全球出口',
      rightCenter + const Offset(0, 9),
      color: palette.textMuted,
      fontSize: 9.5,
      weight: FontWeight.w400,
    );
  }

  @override
  bool shouldRepaint(covariant _MeshTopologyPainter oldDelegate) => true;
}
