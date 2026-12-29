import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/host_snapshot.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class SnapshotPanel extends ConsumerStatefulWidget {
  const SnapshotPanel({
    super.key,
    required this.host,
  });

  final VpsHost? host;

  @override
  ConsumerState<SnapshotPanel> createState() => _SnapshotPanelState();
}

class _SnapshotPanelState extends ConsumerState<SnapshotPanel> {
  bool _capturing = false;
  String? _beforeId;
  String? _afterId;

  Future<void> _captureSnapshot(VpsHost host) async {
    final label = await showDialog<String>(
      context: context,
      builder: (_) => const _SnapshotLabelDialog(),
    );
    if (label == null || !mounted) return;

    setState(() => _capturing = true);
    try {
      final snap = await ref
          .read(snapshotsProvider.notifier)
          .captureHost(host, label: label);
      if (!mounted) return;
      final hostSnaps = (ref.read(snapshotsProvider).value ?? const [])
          .where((s) => s.hostId == host.id)
          .toList();
      setState(() {
        _afterId = snap.id;
        if (hostSnaps.length >= 2) {
          _beforeId = hostSnaps[1].id;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已拍下快照「${snap.label}」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('快照采集失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final host = widget.host;
    if (host == null) {
      return Center(
        child: Text(
          '请先选择一台 VPS 主机',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
      );
    }

    final allSnaps = ref.watch(snapshotsProvider).value ?? const <HostSnapshot>[];
    final snaps = allSnaps.where((s) => s.hostId == host.id).toList();

    HostSnapshot? afterSnap;
    HostSnapshot? beforeSnap;
    if (snaps.isNotEmpty) {
      afterSnap = snaps.where((s) => s.id == _afterId).firstOrNull ?? snaps.first;
    }
    if (snaps.length >= 2) {
      beforeSnap = snaps.where((s) => s.id == _beforeId).firstOrNull ??
          snaps.firstWhere(
            (s) => s.id != afterSnap?.id,
            orElse: () => snaps[1],
          );
    }

    final diff = (beforeSnap != null && afterSnap != null && beforeSnap.id != afterSnap.id)
        ? SnapshotDiff.compare(beforeSnap, afterSnap)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '节点快照与变更对比 (Diff)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '折腾实验前拍一张，改完再拍一张，自动高亮端口、容器与服务差异',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _capturing ? null : () => _captureSnapshot(host),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 29),
                padding: const EdgeInsets.symmetric(horizontal: 11),
              ),
              icon: _capturing
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.camera_alt_outlined, size: 15),
              label: Text(
                _capturing ? '采集中...' : '拍一张快照',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (snaps.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Icon(Icons.history_toggle_off, size: 34, color: p.textMuted),
                const SizedBox(height: 10),
                Text(
                  '还没有为 ${host.name} 拍过快照',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '记录当前的监听端口、Docker 容器、Systemd 服务与内存水位，方便随时排查变更',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          )
        else ...[
          // Snapshot history chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in snaps)
                _SnapshotChip(
                  snapshot: s,
                  roleBadge: s.id == afterSnap?.id
                      ? '对比后'
                      : s.id == beforeSnap?.id
                          ? '对比前'
                          : null,
                  onTap: () {
                    setState(() {
                      if (snaps.length == 1) {
                        _afterId = s.id;
                      } else if (s.id != afterSnap?.id) {
                        _beforeId = s.id;
                      }
                    });
                  },
                  onDelete: () =>
                      ref.read(snapshotsProvider.notifier).deleteSnapshot(s.id),
                ),
            ],
          ),
          const SizedBox(height: 14),

          if (snaps.length == 1)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.border),
              ),
              child: Text(
                '已保存第 1 张快照「${snaps.first.label}」（${snaps.first.ports.length} 个端口 · ${snaps.first.containers.length} 个容器）。等你改完配置再拍第 2 张，就会自动生成 Diff 对比！',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
            )
          else if (diff != null) ...[
            // Diff selector header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.compare_arrows, size: 16, color: p.accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '对比：「${beforeSnap!.label}」 → 「${afterSnap!.label}」',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '内存 ${diff.memDeltaMb >= 0 ? "+" : ""}${diff.memDeltaMb}MB · 延迟 ${diff.latencyDeltaMs >= 0 ? "+" : ""}${diff.latencyDeltaMs}ms',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (!diff.hasChanges)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: p.success.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        '两次快照的监听端口、Docker 容器与关键服务完全一致，无异常变动。',
                        style: TextStyle(fontSize: 12, color: p.success),
                      ),
                    )
                  else ...[
                    if (diff.addedPorts.isNotEmpty ||
                        diff.removedPorts.isNotEmpty) ...[
                      _DiffGroupTitle(title: '监听端口变化'),
                      for (final item in diff.addedPorts)
                        _DiffLine(prefix: '+', text: item, color: p.success),
                      for (final item in diff.removedPorts)
                        _DiffLine(prefix: '-', text: item, color: p.danger),
                      const SizedBox(height: 8),
                    ],
                    if (diff.addedContainers.isNotEmpty ||
                        diff.removedContainers.isNotEmpty ||
                        diff.changedContainers.isNotEmpty) ...[
                      _DiffGroupTitle(title: 'Docker 容器变化'),
                      for (final item in diff.addedContainers)
                        _DiffLine(prefix: '+', text: item, color: p.success),
                      for (final item in diff.removedContainers)
                        _DiffLine(prefix: '-', text: item, color: p.danger),
                      for (final (name, b, a) in diff.changedContainers)
                        _DiffLine(
                          prefix: '~',
                          text: '$name：$b → $a',
                          color: p.warning,
                        ),
                      const SizedBox(height: 8),
                    ],
                    if (diff.changedServices.isNotEmpty) ...[
                      _DiffGroupTitle(title: 'Systemd 服务变化'),
                      for (final (name, b, a) in diff.changedServices)
                        _DiffLine(
                          prefix: '~',
                          text: '$name：$b → $a',
                          color: p.warning,
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _SnapshotChip extends StatelessWidget {
  const _SnapshotChip({
    required this.snapshot,
    required this.roleBadge,
    required this.onTap,
    required this.onDelete,
  });

  final HostSnapshot snapshot;
  final String? roleBadge;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final selected = roleBadge != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: 0.4) : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (roleBadge != null) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  roleBadge!,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              '${snapshot.label} (${snapshot.ports.length}端口)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: onDelete,
              child: Icon(Icons.close, size: 13, color: p.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiffGroupTitle extends StatelessWidget {
  const _DiffGroupTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
    );
  }
}

class _DiffLine extends StatelessWidget {
  const _DiffLine({
    required this.prefix,
    required this.text,
    required this.color,
  });

  final String prefix;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$prefix  $text',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}

class _SnapshotLabelDialog extends StatefulWidget {
  const _SnapshotLabelDialog();

  @override
  State<_SnapshotLabelDialog> createState() => _SnapshotLabelDialogState();
}

class _SnapshotLabelDialogState extends State<_SnapshotLabelDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('拍一张节点快照'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '快照备注（可选，留空自动用时间）',
          hintText: '例如：修改 nginx 前 / 安装新服务后',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('立即采集'),
        ),
      ],
    );
  }
}
