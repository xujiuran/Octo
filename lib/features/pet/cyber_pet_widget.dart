import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/host_snapshot.dart';
import '../../core/models/server_metrics.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

enum PetMood { idle, sleeping, working, fever, alert }

class _PetSnapshot {
  const _PetSnapshot({
    required this.mood,
    required this.headline,
    required this.subline,
  });

  final PetMood mood;
  final String headline;
  final String subline;
}

_PetSnapshot _evaluateMood({
  required List<VpsHost> hosts,
  required Map<String, AsyncValue<ServerMetrics>> metricsMap,
  required List<ExecutionLogEntry> logs,
  required bool anySpeedTesting,
}) {
  final runningCmd = logs.where((l) => l.isRunning).firstOrNull;
  if (runningCmd != null) {
    return _PetSnapshot(
      mood: PetMood.working,
      headline: '正在全力执行「${runningCmd.commandTitle}」...',
      subline: '戴好安全帽干活中 · 目标 ${runningCmd.hostName}',
    );
  }
  if (anySpeedTesting) {
    return _PetSnapshot(
      mood: PetMood.working,
      headline: '节点测速赛马进行中...',
      subline: '正在实时采集延迟与吞吐，马上揭晓最快节点',
    );
  }
  if (hosts.isEmpty) {
    return const _PetSnapshot(
      mood: PetMood.idle,
      headline: '待命中 · 还没有发现 VPS 节点',
      subline: '点右上角雷达图标一键扫描本机 SSH 配置吧',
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
    return _PetSnapshot(
      mood: PetMood.alert,
      headline: '${offlineHosts.join("、")} 失联了！',
      subline: '检查端口/代理设置，或在卡片上点「修改配置」排查',
    );
  }
  if (feverHosts.isNotEmpty) {
    return _PetSnapshot(
      mood: PetMood.fever,
      headline: '${feverHosts.join("、")} 有点发烧（负载偏高）',
      subline: 'CPU 或内存占用超过警戒线，建议去工作台看看 Top 进程',
    );
  }
  if (onlineCount == 0) {
    return _PetSnapshot(
      mood: PetMood.idle,
      headline: '已就绪 · 共守候 ${hosts.length} 台节点',
      subline: '点「刷新全部」或切换「拓扑与赛马」看看节点状态',
    );
  }
  return _PetSnapshot(
    mood: PetMood.sleeping,
    headline: '全部 $onlineCount 台节点风平浪静 · 摸鱼打盹中 zzZ',
    subline: 'CPU 与内存水位健康，适合安心做实验',
  );
}

/// Full horizontal Cyber Ops Companion banner for the Fleet Dashboard.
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

    final state = _evaluateMood(
      hosts: hosts,
      metricsMap: metricsMap,
      logs: logs,
      anySpeedTesting: anySpeed,
    );

    final accentColor = switch (state.mood) {
      PetMood.sleeping => p.success,
      PetMood.working => p.accent,
      PetMood.fever => p.warning,
      PetMood.alert => p.danger,
      PetMood.idle => p.textSecondary,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: state.mood == PetMood.alert || state.mood == PetMood.fever
              ? accentColor.withValues(alpha: 0.45)
              : p.border,
        ),
      ),
      child: Row(
        children: [
          CyberPetAvatar(mood: state.mood, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  state.subline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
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
                color: p.success,
              ),
              if (stats.snapshotsTaken > 0)
                _StatBadge(
                  label: '快照',
                  value: '${stats.snapshotsTaken}',
                  color: p.textSecondary,
                ),
            ],
          ),
        ],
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: p.textMuted)),
          const SizedBox(width: 5),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated geometric cyber-core pet rendered with CustomPainter.
class CyberPetAvatar extends StatefulWidget {
  const CyberPetAvatar({
    super.key,
    required this.mood,
    this.size = 40,
  });

  final PetMood mood;
  final double size;

  @override
  State<CyberPetAvatar> createState() => _CyberPetAvatarState();
}

class _CyberPetAvatarState extends State<CyberPetAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => CustomPaint(
          painter: _CyberPetPainter(
            mood: widget.mood,
            t: _ctrl.value,
            palette: p,
          ),
        ),
      ),
    );
  }
}

class _CyberPetPainter extends CustomPainter {
  _CyberPetPainter({
    required this.mood,
    required this.t,
    required this.palette,
  });

  final PetMood mood;
  final double t;
  final AppColors palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bob = math.sin(t * math.pi * 2) * (mood == PetMood.working ? 2.2 : 1.1);

    final bodyColor = switch (mood) {
      PetMood.sleeping => palette.success,
      PetMood.working => palette.accent,
      PetMood.fever => palette.warning,
      PetMood.alert => palette.danger,
      PetMood.idle => palette.textSecondary,
    };

    // Soft halo background
    final bgPaint = Paint()..color = bodyColor.withValues(alpha: 0.13);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1, 1, w - 2, h - 2),
        Radius.circular(w * 0.28),
      ),
      bgPaint,
    );

    // Subtle border
    final borderPaint = Paint()
      ..color = bodyColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1, 1, w - 2, h - 2),
        Radius.circular(w * 0.28),
      ),
      borderPaint,
    );

    // Core head (rounded square visor)
    final headRect = Rect.fromCenter(
      center: Offset(w * 0.5, h * 0.54 + bob),
      width: w * 0.62,
      height: h * 0.48,
    );
    final headPaint = Paint()..color = palette.consoleBg;
    canvas.drawRRect(
      RRect.fromRectAndRadius(headRect, Radius.circular(w * 0.14)),
      headPaint,
    );

    // Antenna
    final antPaint = Paint()
      ..color = bodyColor
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final antBase = Offset(w * 0.5, headRect.top);
    final antTip = Offset(w * 0.5, headRect.top - h * 0.13);
    canvas.drawLine(antBase, antTip, antPaint);
    canvas.drawCircle(antTip, 2.2, Paint()..color = bodyColor);

    // Eyes / expression inside visor
    final eyePaint = Paint()
      ..color = bodyColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fillEye = Paint()..color = bodyColor;

    final leftX = headRect.left + headRect.width * 0.3;
    final rightX = headRect.right - headRect.width * 0.3;
    final eyeY = headRect.center.dy;

    switch (mood) {
      case PetMood.sleeping:
        // Closed calm arc eyes (u u)
        canvas.drawLine(
          Offset(leftX - 3, eyeY),
          Offset(leftX + 3, eyeY),
          eyePaint,
        );
        canvas.drawLine(
          Offset(rightX - 3, eyeY),
          Offset(rightX + 3, eyeY),
          eyePaint,
        );
        // Floating z
        final zAlpha = (0.35 + 0.65 * math.sin(t * math.pi)).clamp(0.0, 1.0);
        final tp = TextPainter(
          text: TextSpan(
            text: 'z',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: bodyColor.withValues(alpha: zAlpha),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(w * 0.72, h * 0.08 - t * 3));
      case PetMood.working:
        // Bright focused > < eyes
        canvas.drawCircle(Offset(leftX, eyeY), 2.3, fillEye);
        canvas.drawCircle(Offset(rightX, eyeY), 2.3, fillEye);
        // Busy spark dot orbiting
        final sparkX = w * 0.5 + math.cos(t * math.pi * 2) * (w * 0.34);
        final sparkY = h * 0.22 + math.sin(t * math.pi * 2) * 2.5;
        canvas.drawCircle(Offset(sparkX, sparkY), 2.0, fillEye);
      case PetMood.fever:
        // Worried eyes + sweat drop
        canvas.drawCircle(Offset(leftX, eyeY), 2.2, fillEye);
        canvas.drawCircle(Offset(rightX, eyeY), 2.2, fillEye);
        canvas.drawCircle(
          Offset(headRect.right - 2, headRect.top + 3 + t * 3),
          1.9,
          Paint()..color = palette.accent,
        );
      case PetMood.alert:
        // X X alert eyes
        for (final cx in [leftX, rightX]) {
          canvas.drawLine(
            Offset(cx - 2.5, eyeY - 2.5),
            Offset(cx + 2.5, eyeY + 2.5),
            eyePaint,
          );
          canvas.drawLine(
            Offset(cx + 2.5, eyeY - 2.5),
            Offset(cx - 2.5, eyeY + 2.5),
            eyePaint,
          );
        }
      case PetMood.idle:
        // Blink occasionally
        final blinking = t > 0.90 && t < 0.96;
        if (blinking) {
          canvas.drawLine(
            Offset(leftX - 2.5, eyeY),
            Offset(leftX + 2.5, eyeY),
            eyePaint,
          );
          canvas.drawLine(
            Offset(rightX - 2.5, eyeY),
            Offset(rightX + 2.5, eyeY),
            eyePaint,
          );
        } else {
          canvas.drawCircle(Offset(leftX, eyeY), 2.1, fillEye);
          canvas.drawCircle(Offset(rightX, eyeY), 2.1, fillEye);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _CyberPetPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.mood != mood ||
      oldDelegate.palette != palette;
}
