import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

enum _RaceViewMode { arcade, topology }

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
  _RaceViewMode _mode = _RaceViewMode.arcade;
  bool _racing = false;
  int _countdown = 0; // 3, 2, 1, 0
  String? _betHostId;
  int _winStreak = 0;
  int _totalBets = 0;
  int _wonBets = 0;
  bool? _lastBetWon;
  String _commentary = '点击任意赛道押注你心中的冠军节点，再按「发车开跑」开始实测大奖赛！';
  Map<String, _RaceNodeResult> _results = {};
  DateTime? _celebrateUntil;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _selectBet(VpsHost host) {
    if (_racing) return;
    setState(() {
      _betHostId = _betHostId == host.id ? null : host.id;
      _lastBetWon = null;
      _commentary = _betHostId == null
          ? '已取消押注，随时点击赛道重新选择你的冠军！'
          : '🎯 已押注「${host.name}」夺冠！按下「发车开跑」验证眼光！';
    });
  }

  Future<void> _startRace() async {
    final hosts = widget.hosts;
    if (hosts.isEmpty || _racing) return;

    setState(() {
      _racing = true;
      _lastBetWon = null;
      _celebrateUntil = null;
      _countdown = 3;
      _commentary = '🔴 各就各位... 3';
      _results = {
        for (final h in hosts) h.id: _RaceNodeResult(host: h, progress: 0.02),
      };
    });
    widget.onRacingChanged?.call(true);
    unawaited(ref.read(opsStatsProvider.notifier).recordRaceRun());

    // Start real SSH races right away in parallel with the punchy F1 lights!
    final pool = ref.read(sshPoolProvider);
    final storage = ref.read(appStorageProvider);

    final countdownFuture = () async {
      await Future<void>.delayed(const Duration(milliseconds: 340));
      if (!mounted) return;
      setState(() {
        _countdown = 2;
        _commentary = '🟡 引擎预热中... 2';
      });
      await Future<void>.delayed(const Duration(milliseconds: 340));
      if (!mounted) return;
      setState(() {
        _countdown = 1;
        _commentary = '🟡 涡轮充能完毕... 1';
      });
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (!mounted) return;
      setState(() {
        _countdown = 0;
        _commentary = '🟢 GO！全节点火力全开，10MB 极速赛道冲刺中！';
      });
    }();

    final raceFuture = Future.wait(
      hosts.map((host) async {
        try {
          // 1. Local Mac -> VPS TCP Ping
          final localPing = await pool.pingHostTcp(host, attempts: 3);
          if (!mounted) return;
          setState(() {
            _results[host.id] = _results[host.id]!.copyWith(
              localPingMs: localPing.avgMs,
              progress: 0.38,
            );
            if (_countdown == 0) {
              _commentary =
                  '⚡ ${host.name} 率先通过起跑检测（本机 ${localPing.avgMs}ms），进入 10MB 冲刺段！';
            }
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
            if (dlMbps != null) {
              _commentary =
                  '🏁 ${host.name} 冲过终点线！实测 ${dlMbps.toStringAsFixed(1)} Mbps！';
            }
          });
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _results[host.id] = _results[host.id]!.copyWith(
              progress: 0.25,
              done: true,
              error: e.toString(),
            );
            _commentary = '💥 ${host.name} 引擎熄火退赛，其余选手继续冲刺！';
          });
        }
      }),
    );

    await Future.wait([countdownFuture, raceFuture]);
    if (!mounted) return;

    // Determine winner and settle bet
    final finishers = _results.values
        .where((r) => r.done && r.error == null)
        .toList()
      ..sort((a, b) {
        final dlCmp = (b.downloadMbps ?? -1).compareTo(a.downloadMbps ?? -1);
        if (dlCmp != 0) return dlCmp;
        return (a.localPingMs ?? 99999).compareTo(b.localPingMs ?? 99999);
      });

    final winner = finishers.firstOrNull;
    setState(() {
      _racing = false;
      _countdown = 0;
      if (winner != null) {
        _celebrateUntil = DateTime.now().add(const Duration(seconds: 6));
        final speedText = winner.downloadMbps != null
            ? '${winner.downloadMbps!.toStringAsFixed(1)} Mbps'
            : '${winner.localPingMs ?? "-"}ms';
        if (_betHostId != null) {
          _totalBets++;
          if (_betHostId == winner.host.id) {
            _wonBets++;
            _winStreak++;
            _lastBetWon = true;
            _commentary =
                '🎉 神预言！你押注的「${winner.host.name}」以 $speedText 夺冠！（连胜 $_winStreak 场）';
          } else {
            _winStreak = 0;
            _lastBetWon = false;
            _commentary =
                '🏆 本轮冠军是「${winner.host.name}」($speedText)！差一点猜中，再来一局翻盘！';
          }
        } else {
          _commentary = '🏆 冲线揭晓！「${winner.host.name}」以 $speedText 拿下本轮全场冠军！';
        }
      } else {
        _commentary = '💥 全部节点本轮未能完赛，请检查 SSH 连接或代理设置。';
      }
    });
    widget.onRacingChanged?.call(false);
  }

  /// Computes best direct or 1-hop relay suggestion when peer pings exist.
  String? _computeBestRouteHint() {
    if (_results.length < 2) return null;
    final doneList = _results.values
        .where((r) => r.done && r.error == null && r.localPingMs != null)
        .toList();
    if (doneList.isEmpty) return null;

    String? bestRelay;
    var bestSaving = 15.0;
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
    final celebrating = _celebrateUntil != null &&
        DateTime.now().isBefore(_celebrateUntil!) &&
        championId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Main Game / Topology Arena Card
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _lastBetWon == true
                  ? p.success.withValues(alpha: 0.65)
                  : p.border,
            ),
          ),
          child: Column(
            children: [
              // Arena Header
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(
                  children: [
                    Icon(
                      _mode == _RaceViewMode.arcade
                          ? Icons.sports_score_rounded
                          : Icons.hub_outlined,
                      size: 16,
                      color: p.accent,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      _mode == _RaceViewMode.arcade
                          ? 'VPS 极速大奖赛'
                          : '实时节点拓扑连线',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    if (_winStreak > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.warning.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: p.warning.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          '🔥 连胜 $_winStreak',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: p.warning,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    // Mode switcher pill
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ModePill(
                            label: '极速赛马',
                            selected: _mode == _RaceViewMode.arcade,
                            onTap: () =>
                                setState(() => _mode = _RaceViewMode.arcade),
                          ),
                          _ModePill(
                            label: '拓扑图',
                            selected: _mode == _RaceViewMode.topology,
                            onTap: () =>
                                setState(() => _mode = _RaceViewMode.topology),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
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
                        _racing
                            ? (_countdown > 0 ? '倒计时 $_countdown...' : '极速冲刺中...')
                            : '发车开跑',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.border),

              if (_mode == _RaceViewMode.arcade) ...[
                // Play-by-play commentary & F1 lights strip
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  color: p.consoleHeader,
                  child: Row(
                    children: [
                      _F1StartLights(
                        racing: _racing,
                        countdown: _countdown,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _commentary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: _lastBetWon == true
                                ? p.success
                                : p.consoleText,
                          ),
                        ),
                      ),
                      if (_totalBets > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '猜中 $_wonBets/$_totalBets',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Interactive Multi-lane Cyber Grand Prix Track
                SizedBox(
                  height: math.max(196.0, hosts.length * 64.0 + 34.0),
                  width: double.infinity,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (_, __) => CustomPaint(
                            painter: _ArcadeRacetrackPainter(
                              hosts: hosts,
                              results: _results,
                              maxMbps: maxMbps,
                              championId: championId,
                              betHostId: _betHostId,
                              racing: _racing,
                              countdown: _countdown,
                              celebrating: celebrating,
                              t: _pulseCtrl.value,
                              palette: p,
                            ),
                          ),
                        ),
                      ),
                      // Invisible tap targets per lane for 1-click betting!
                      Column(
                        children: [
                          const SizedBox(height: 22),
                          for (final h in hosts)
                            Expanded(
                              child: MouseRegion(
                                cursor: _racing
                                    ? SystemMouseCursors.basic
                                    : SystemMouseCursors.click,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () => _selectBet(h),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else ...[
                // Classic Live Mesh Topology View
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
              ],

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

        // Speed Race Leaderboard with Fun Post-Race Badges
        Row(
          children: [
            Text(
              '赛后战绩榜（并发 10MB 下载 + 本机延迟）',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
            const Spacer(),
            Text(
              '点击赛道可押注 · 点击排行进工作台',
              style: TextStyle(fontSize: 11, color: p.textMuted),
            ),
          ],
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
                  isBet: ranked[i].host.id == _betHostId,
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

class _ModePill extends StatelessWidget {
  const _ModePill({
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
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? p.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? p.accent : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _F1StartLights extends StatelessWidget {
  const _F1StartLights({
    required this.racing,
    required this.countdown,
  });

  final bool racing;
  final int countdown;

  @override
  Widget build(BuildContext context) {
    Color lampColor(int index) {
      if (!racing) return const Color(0xFF334155);
      if (countdown == 0) return const Color(0xFF22C55E); // all green GO!
      if (countdown == 3) {
        return index == 0 ? const Color(0xFFEF4444) : const Color(0xFF334155);
      }
      if (countdown == 2) {
        return index <= 1 ? const Color(0xFFF59E0B) : const Color(0xFF334155);
      }
      return const Color(0xFFF59E0B);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF060911),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lampColor(i),
                boxShadow: racing
                    ? [
                        BoxShadow(
                          color: lampColor(i).withValues(alpha: 0.7),
                          blurRadius: 5,
                        ),
                      ]
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ArcadeRacetrackPainter extends CustomPainter {
  _ArcadeRacetrackPainter({
    required this.hosts,
    required this.results,
    required this.maxMbps,
    required this.championId,
    required this.betHostId,
    required this.racing,
    required this.countdown,
    required this.celebrating,
    required this.t,
    required this.palette,
  });

  final List<VpsHost> hosts;
  final Map<String, _RaceNodeResult> results;
  final double maxMbps;
  final String? championId;
  final String? betHostId;
  final bool racing;
  final int countdown;
  final bool celebrating;
  final double t;
  final AppColors palette;

  static const _laneColors = [
    Color(0xFF00E5FF),
    Color(0xFFA78BFA),
    Color(0xFF34D399),
    Color(0xFFFB923C),
    Color(0xFFF43F5E),
    Color(0xFF38BDF8),
  ];

  void _drawText(
    Canvas canvas,
    String text,
    Offset pos, {
    required Color color,
    double fontSize = 11,
    FontWeight weight = FontWeight.w600,
    bool centerY = true,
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
      Offset(pos.dx, centerY ? pos.dy - tp.height / 2 : pos.dy),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final topPad = 22.0;
    final bottomPad = 12.0;
    final leftPad = 112.0;
    final rightPad = 56.0;
    final trackW = math.max(120.0, size.width - leftPad - rightPad);
    final trackH = size.height - topPad - bottomPad;

    // Dark stadium track background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = palette.consoleBg,
    );

    // Distance marker grid lines (START, 25%, 50%, 75%)
    for (final frac in [0.0, 0.25, 0.50, 0.75]) {
      final gx = leftPad + trackW * frac;
      canvas.drawLine(
        Offset(gx, topPad),
        Offset(gx, size.height - bottomPad),
        Paint()
          ..color = Colors.white.withValues(alpha: frac == 0 ? 0.22 : 0.08)
          ..strokeWidth = frac == 0 ? 1.5 : 1.0,
      );
      _drawText(
        canvas,
        frac == 0 ? 'START' : '${(frac * 100).toInt()}%',
        Offset(gx - 12, 11),
        color: Colors.white.withValues(alpha: 0.42),
        fontSize: 9,
        weight: FontWeight.w600,
      );
    }

    // Checkered Finish Line column
    final finishX = leftPad + trackW;
    const cell = 6.0;
    final rows = (trackH / cell).ceil();
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < 2; c++) {
        final isWhite = (r + c) % 2 == 0;
        canvas.drawRect(
          Rect.fromLTWH(
            finishX + c * cell,
            topPad + r * cell,
            cell,
            math.min(cell, size.height - bottomPad - (topPad + r * cell)),
          ),
          Paint()
            ..color = isWhite
                ? Colors.white.withValues(alpha: 0.85)
                : const Color(0xFF0F172A),
        );
      }
    }
    _drawText(
      canvas,
      '🏁',
      Offset(finishX - 1, 10),
      color: Colors.white,
      fontSize: 11,
    );

    if (hosts.isEmpty) return;
    final laneH = trackH / hosts.length;

    for (var i = 0; i < hosts.length; i++) {
      final h = hosts[i];
      final res = results[h.id];
      final laneTop = topPad + i * laneH;
      final laneCy = laneTop + laneH / 2;
      final color = _laneColors[i % _laneColors.length];
      final isBet = h.id == betHostId;
      final isChamp = h.id == championId;
      final hasErr = res?.error != null;

      // Subtle alternating lane stripe / bet highlight
      if (isBet || isChamp) {
        canvas.drawRect(
          Rect.fromLTWH(0, laneTop + 1, size.width, laneH - 2),
          Paint()
            ..color = (isChamp ? palette.success : palette.accent)
                .withValues(alpha: 0.10),
        );
      } else if (i.isOdd) {
        canvas.drawRect(
          Rect.fromLTWH(0, laneTop, size.width, laneH),
          Paint()..color = Colors.white.withValues(alpha: 0.025),
        );
      }

      // Dashed lane divider
      if (i > 0) {
        final dashPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.12)
          ..strokeWidth = 1.0;
        for (double dx = leftPad; dx < finishX; dx += 14) {
          canvas.drawLine(
            Offset(dx, laneTop),
            Offset(math.min(dx + 7, finishX), laneTop),
            dashPaint,
          );
        }
      }

      // Left Lane Label (Host Name + Bet Tag)
      final badgeColor = isChamp
          ? palette.success
          : isBet
              ? palette.accent
              : color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10, laneCy - 17, leftPad - 20, 34),
          const Radius.circular(7),
        ),
        Paint()..color = badgeColor.withValues(alpha: isBet || isChamp ? 0.18 : 0.08),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10, laneCy - 17, leftPad - 20, 34),
          const Radius.circular(7),
        ),
        Paint()
          ..color = badgeColor.withValues(alpha: isBet || isChamp ? 0.75 : 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isBet || isChamp ? 1.3 : 1.0,
      );
      _drawText(
        canvas,
        h.name.length > 9 ? '${h.name.substring(0, 8)}…' : h.name,
        Offset(18, laneCy - 6),
        color: Colors.white,
        fontSize: 11,
        weight: FontWeight.w700,
      );
      _drawText(
        canvas,
        isChamp
            ? '👑 冠军'
            : isBet
                ? '🎯 已押注'
                : '点我押注',
        Offset(18, laneCy + 8),
        color: isChamp
            ? const Color(0xFFFACC15)
            : isBet
                ? palette.accent
                : Colors.white.withValues(alpha: 0.45),
        fontSize: 9.5,
        weight: FontWeight.w500,
      );

      // Compute visual car position along the track!
      double posFrac;
      if (res == null) {
        posFrac = 0.03;
      } else if (hasErr) {
        posFrac = 0.22;
      } else if (res.done && res.downloadMbps != null) {
        // Champion crosses the finish line; others settle proportionally to their speed!
        posFrac = isChamp
            ? 0.96
            : (0.28 + 0.64 * (res.downloadMbps! / maxMbps)).clamp(0.28, 0.92);
      } else if (racing) {
        // Smooth live racing glide while SSH download runs
        final base = countdown > 0 ? 0.04 : math.max(0.14, res.progress);
        final wobble = countdown > 0
            ? 0.0
            : 0.06 * math.sin(t * math.pi * 2 * 2 + i * 1.7);
        posFrac = (base + wobble).clamp(0.04, 0.88);
      } else {
        posFrac = 0.03;
      }

      final carX = leftPad + trackW * posFrac;
      final bounce = (racing && !hasErr)
          ? math.sin(t * math.pi * 2 * 4 + i * 1.3) * 1.8
          : 0.0;
      final carY = laneCy + bounce;

      // Glowing progress speed trail behind racer
      if (posFrac > 0.05) {
        final trailRect = Rect.fromLTRB(leftPad, carY - 3, carX - 10, carY + 3);
        if (trailRect.width > 0) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(trailRect, const Radius.circular(3)),
            Paint()
              ..shader = LinearGradient(
                colors: [
                  color.withValues(alpha: 0.02),
                  (hasErr ? palette.danger : color).withValues(alpha: 0.55),
                ],
              ).createShader(trailRect),
          );
        }
      }

      // Draw Cyber Turbo Racer Vehicle
      _drawRacerCraft(
        canvas,
        Offset(carX, carY),
        color: hasErr ? palette.danger : color,
        isNitro: (res?.downloadMbps ?? 0) >= 300 || (racing && countdown == 0),
        isChamp: isChamp,
        hasErr: hasErr,
        t: t,
        laneIndex: i,
      );

      // Speed readout pill next to finished or active racer
      if (res != null && (res.downloadMbps != null || hasErr)) {
        final label = hasErr
            ? '💥 退赛'
            : '${res.downloadMbps!.toStringAsFixed(0)}M';
        _drawText(
          canvas,
          label,
          Offset(finishX + 16, laneCy),
          color: hasErr
              ? palette.danger
              : isChamp
                  ? const Color(0xFF4ADE80)
                  : Colors.white.withValues(alpha: 0.78),
          fontSize: 10.5,
          weight: FontWeight.w700,
        );
      }
    }

    // Celebratory Confetti Burst when champion crosses finish line!
    if (celebrating) {
      const confettiColors = [
        Color(0xFF00E5FF),
        Color(0xFFFACC15),
        Color(0xFFFF2E93),
        Color(0xFF4ADE80),
        Color(0xFFA78BFA),
      ];
      for (var k = 0; k < 28; k++) {
        final seed = k * 37.3;
        final cx = leftPad +
            trackW * (0.25 + 0.72 * ((math.sin(seed) * 0.5 + 0.5)));
        final fallY = (topPad + ((t * size.height * 1.4 + k * 29.0) % size.height));
        final sway = math.sin(t * math.pi * 4 + k) * 6.0;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(cx + sway, fallY),
              width: 5.5,
              height: 3.2,
            ),
            const Radius.circular(1),
          ),
          Paint()..color = confettiColors[k % confettiColors.length],
        );
      }
    }
  }

  void _drawRacerCraft(
    Canvas canvas,
    Offset c, {
    required Color color,
    required bool isNitro,
    required bool isChamp,
    required bool hasErr,
    required double t,
    required int laneIndex,
  }) {
    // Turbo exhaust flame when sprinting / nitro
    if (isNitro && !hasErr) {
      final flicker = 8.0 + 7.0 * math.sin(t * math.pi * 16 + laneIndex);
      final flame = Path()
        ..moveTo(c.dx - 13, c.dy - 4.5)
        ..lineTo(c.dx - 15 - flicker, c.dy)
        ..lineTo(c.dx - 13, c.dy + 4.5)
        ..close();
      canvas.drawPath(
        flame,
        Paint()
          ..shader = LinearGradient(
            colors: [
              const Color(0xFFFACC15),
              color,
              color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(c.dx - 34, c.dy - 6, 22, 12)),
      );
    }

    // Sleek cyber rocket / F1 racer hull
    final hull = Path()
      ..moveTo(c.dx + 16, c.dy) // nose cone
      ..quadraticBezierTo(c.dx + 8, c.dy - 8.5, c.dx - 11, c.dy - 7.5)
      ..lineTo(c.dx - 15, c.dy - 11) // top tail fin
      ..lineTo(c.dx - 12, c.dy - 4)
      ..lineTo(c.dx - 12, c.dy + 4)
      ..lineTo(c.dx - 15, c.dy + 11) // bottom tail fin
      ..lineTo(c.dx - 11, c.dy + 7.5)
      ..quadraticBezierTo(c.dx + 8, c.dy + 8.5, c.dx + 16, c.dy)
      ..close();

    // Soft neon underglow
    canvas.drawPath(
      hull,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(hull, Paint()..color = color);
    canvas.drawPath(
      hull,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Glowing glass cockpit visor
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx + 2, c.dy), width: 10, height: 5.5),
      Paint()..color = const Color(0xFF07111F),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx + 3, c.dy - 0.8), width: 5, height: 2),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // Golden crown floating above champion craft
    if (isChamp) {
      final bob = math.sin(t * math.pi * 4) * 1.5;
      _drawText(
        canvas,
        '👑',
        Offset(c.dx - 7, c.dy - 17 + bob),
        color: const Color(0xFFFACC15),
        fontSize: 12,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ArcadeRacetrackPainter oldDelegate) => true;
}

class _RaceTrackRow extends StatelessWidget {
  const _RaceTrackRow({
    required this.rank,
    required this.result,
    required this.maxMbps,
    required this.isChampion,
    required this.isBet,
    required this.onTap,
  });

  final int rank;
  final _RaceNodeResult result;
  final double maxMbps;
  final bool isChampion;
  final bool isBet;
  final VoidCallback onTap;

  String? _funBadge() {
    if (result.error != null) return '💥 爆胎退赛';
    final mbps = result.downloadMbps;
    if (mbps == null) return null;
    if (isChampion && mbps >= 300) return '🚀 涡轮战神';
    if (isChampion) return '🏆 赛道冠军';
    if (mbps >= 200) return '⚡ 极速先锋';
    if (mbps >= 80) return '🏎️ 稳健巡航';
    return '🐢 养生慢跑';
  }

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
    final badge = _funBadge();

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
                if (isBet) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '🎯 押注',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                  ),
                ],
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: barColor.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: barColor,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    result.host.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: p.textMuted,
                    ),
                  ),
                ),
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
        ..color = linkColor.withValues(alpha: 0.55)
        ..strokeWidth = h.id == championId ? 2.2 : 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      // Disciplined 45°/90° transit-line geometry (left -> node -> right)
      final leftStart = Offset(leftCenter.dx + 34, leftCenter.dy);
      final leftEnd = Offset(pos.dx - 46, pos.dy);
      final leftPts = _transitPolyline(leftStart, leftEnd);
      final p1 = Path()..moveTo(leftPts.first.dx, leftPts.first.dy);
      for (final pt in leftPts.skip(1)) {
        p1.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(p1, linePaint);

      final rightStart = Offset(pos.dx + 46, pos.dy);
      final rightEnd = Offset(rightCenter.dx - 38, rightCenter.dy);
      final rightPts = _transitPolyline(rightStart, rightEnd);
      final p2 = Path()..moveTo(rightPts.first.dx, rightPts.first.dy);
      for (final pt in rightPts.skip(1)) {
        p2.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(p2, linePaint);

      if (!hasErr) {
        final speedFactor = pingMs == null
            ? 1.0
            : (260.0 / math.max(55.0, pingMs.toDouble())).clamp(0.7, 2.2);
        final phase = (t * speedFactor + i * 0.27) % 1.0;

        final dot1 = _samplePolyline(leftPts, phase);
        final dot2 = _samplePolyline(rightPts, (phase + 0.5) % 1.0);
        final pulseColor =
            h.id == championId ? palette.success : palette.accent;
        canvas.drawCircle(dot1, 3.2, Paint()..color = pulseColor);
        canvas.drawCircle(
          dot2,
          2.8,
          Paint()..color = pulseColor.withValues(alpha: 0.8),
        );
      }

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
    _drawLabel(
      canvas,
      '本机',
      leftCenter + const Offset(0, -5),
      color: palette.accent,
    );
    _drawLabel(
      canvas,
      '起点',
      leftCenter + const Offset(0, 9),
      color: palette.textMuted,
      fontSize: 9.5,
      weight: FontWeight.w400,
    );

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

  /// Builds a crisp 45°/90° transit-line polyline between [a] and [b].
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

  /// Samples a point at normalized progress [t] (0..1) along [pts].
  Offset _samplePolyline(List<Offset> pts, double t) {
    if (pts.length < 2) return pts.first;
    final segLens = <double>[];
    var total = 0.0;
    for (var i = 0; i < pts.length - 1; i++) {
      final len = (pts[i + 1] - pts[i]).distance;
      segLens.add(len);
      total += len;
    }
    if (total <= 0) return pts.first;
    var target = t.clamp(0.0, 1.0) * total;
    for (var i = 0; i < segLens.length; i++) {
      final len = segLens[i];
      if (target <= len || i == segLens.length - 1) {
        final frac = len > 0 ? (target / len).clamp(0.0, 1.0) : 0.0;
        return Offset.lerp(pts[i], pts[i + 1], frac)!;
      }
      target -= len;
    }
    return pts.last;
  }

  @override
  bool shouldRepaint(covariant _MeshTopologyPainter oldDelegate) => true;
}
