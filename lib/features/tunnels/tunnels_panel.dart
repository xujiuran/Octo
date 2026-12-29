import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/port_forward_rule.dart';
import '../../core/models/vps_host.dart';
import '../../core/services/update_service.dart';
import '../../core/ssh/tunnel_manager.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class TunnelsPanel extends ConsumerWidget {
  const TunnelsPanel({
    super.key,
    required this.host,
  });

  final VpsHost? host;

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    PortForwardRule? existing,
  }) async {
    final saved = await showDialog<PortForwardRule>(
      context: context,
      builder: (_) => _TunnelEditorDialog(
        existing: existing,
        currentHostId: host?.id,
      ),
    );
    if (saved != null) {
      await ref.read(portForwardsProvider.notifier).upsertRule(saved);
      final currentHost = host;
      final st = ref.read(tunnelStatesProvider)[saved.id];
      if (currentHost != null && st != null && st.isRunning) {
        await ref
            .read(tunnelStatesProvider.notifier)
            .startTunnel(saved, currentHost);
      }
    }
  }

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

    final allRules = ref.watch(portForwardsProvider).value ?? const [];
    final tunnelStates = ref.watch(tunnelStatesProvider);

    final rules = allRules
        .where((r) => r.hostId == null || r.hostId == currentHost.id)
        .toList();

    final runningCount = rules.where((r) {
      final st = tunnelStates[r.id];
      return st != null && st.isRunning && st.hostId == currentHost.id;
    }).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
      children: [
        Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SSH 本地端口转发（ssh -L）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '将 VPS 上仅监听 127.0.0.1 的面板/服务安全映射到本机 · 运行中 $runningCount / ${rules.length}',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () => _openEditor(context, ref),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 29),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.add, size: 14),
              label: const Text('新建隧道', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (rules.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Text(
              '还没有配置端口转发规则，点击右上角「新建隧道」添加',
              style: TextStyle(fontSize: 12.5, color: p.textMuted),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < rules.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.border),
                  _TunnelRuleRow(
                    rule: rules[i],
                    host: currentHost,
                    state: tunnelStates[rules[i].id] ??
                        const TunnelRuntimeState(),
                    onStart: () => ref
                        .read(tunnelStatesProvider.notifier)
                        .startTunnel(rules[i], currentHost),
                    onStop: () => ref
                        .read(tunnelStatesProvider.notifier)
                        .stopTunnel(rules[i].id),
                    onOpenBrowser: () {
                      final st = tunnelStates[rules[i].id];
                      final url = st?.boundLocalPort != null
                          ? rules[i]
                              .copyWith(localPort: st!.boundLocalPort)
                              .localUrl
                          : rules[i].localUrl;
                      UpdateService.openPathOrUrl(url);
                    },
                    onCopyUrl: () {
                      final st = tunnelStates[rules[i].id];
                      final url = st?.boundLocalPort != null
                          ? rules[i]
                              .copyWith(localPort: st!.boundLocalPort)
                              .localUrl
                          : rules[i].localUrl;
                      Clipboard.setData(ClipboardData(text: url));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已复制 $url')),
                      );
                    },
                    onEdit: () => _openEditor(
                      context,
                      ref,
                      existing: rules[i],
                    ),
                    onDelete: () => ref
                        .read(portForwardsProvider.notifier)
                        .deleteRule(rules[i].id),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _TunnelRuleRow extends StatelessWidget {
  const _TunnelRuleRow({
    required this.rule,
    required this.host,
    required this.state,
    required this.onStart,
    required this.onStop,
    required this.onOpenBrowser,
    required this.onCopyUrl,
    required this.onEdit,
    required this.onDelete,
  });

  final PortForwardRule rule;
  final VpsHost host;
  final TunnelRuntimeState state;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onOpenBrowser;
  final VoidCallback onCopyUrl;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final runningOnThisHost = state.isRunning && state.hostId == host.id;
    final runningOnOtherHost = state.isRunning && state.hostId != host.id;
    final effectivePort =
        runningOnThisHost && state.boundLocalPort != null
            ? state.boundLocalPort!
            : rule.localPort;
    final portSwitched =
        runningOnThisHost && effectivePort != rule.localPort;
    final effectiveRule = rule.copyWith(localPort: effectivePort);

    final dotColor = state.isStarting
        ? p.warning
        : runningOnThisHost
            ? p.success
            : state.error != null
                ? p.danger
                : p.textMuted;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        rule.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        effectiveRule.mappingLabel,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    if (runningOnThisHost) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: p.success.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          state.activeConnections > 0
                              ? '活跃 ${state.activeConnections}'
                              : '监听中',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: p.success,
                          ),
                        ),
                      ),
                    ] else if (runningOnOtherHost) ...[
                      const SizedBox(width: 6),
                      Text(
                        '（已在其他主机运行）',
                        style: TextStyle(fontSize: 11, color: p.warning),
                      ),
                    ],
                  ],
                ),
                if (state.error != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    state.error!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.danger),
                  ),
                ] else ...[
                  const SizedBox(height: 2),
                  Text(
                    portSwitched
                        ? '${effectiveRule.localUrl}  ·  原 ${rule.localPort} 被占用，已自动切换'
                        : effectiveRule.localUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: portSwitched ? p.warning : p.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (runningOnThisHost) ...[
                FilledButton.icon(
                  onPressed: onOpenBrowser,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.open_in_browser, size: 14),
                  label: const Text('打开', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: onStop,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.danger,
                    side: BorderSide(color: p.danger.withValues(alpha: 0.4)),
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('停止', style: TextStyle(fontSize: 12)),
                ),
              ] else ...[
                OutlinedButton.icon(
                  onPressed: state.isStarting ? null : onStart,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: state.isStarting
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 15),
                  label: Text(
                    state.isStarting ? '连接中' : '开启',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                tooltip: '更多操作',
                offset: const Offset(0, 26),
                icon: Icon(Icons.more_vert, size: 16, color: p.textMuted),
                onSelected: (v) {
                  if (v == 'copy') onCopyUrl();
                  if (v == 'edit') onEdit();
                  if (v == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'copy',
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.copy, size: 14, color: p.textSecondary),
                        const SizedBox(width: 8),
                        Text(
                          '复制本地地址',
                          style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'edit',
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: p.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '编辑规则',
                          style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(height: 6),
                  PopupMenuItem(
                    value: 'delete',
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.delete_outline, size: 14, color: p.danger),
                        const SizedBox(width: 8),
                        Text(
                          '删除',
                          style: TextStyle(fontSize: 12.5, color: p.danger),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TunnelEditorDialog extends StatefulWidget {
  const _TunnelEditorDialog({
    this.existing,
    this.currentHostId,
  });

  final PortForwardRule? existing;
  final String? currentHostId;

  @override
  State<_TunnelEditorDialog> createState() => _TunnelEditorDialogState();
}

class _TunnelEditorDialogState extends State<_TunnelEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _localPortCtrl;
  late final TextEditingController _remoteHostCtrl;
  late final TextEditingController _remotePortCtrl;
  late final TextEditingController _pathCtrl;
  late bool _useHttps;
  late bool _onlyCurrentHost;

  @override
  void initState() {
    super.initState();
    final r = widget.existing;
    _nameCtrl = TextEditingController(text: r?.name ?? '');
    _localPortCtrl =
        TextEditingController(text: (r?.localPort ?? 8080).toString());
    _remoteHostCtrl = TextEditingController(text: r?.remoteHost ?? '127.0.0.1');
    _remotePortCtrl =
        TextEditingController(text: (r?.remotePort ?? 8080).toString());
    _pathCtrl = TextEditingController(text: r?.path ?? '');
    _useHttps = r?.useHttps ?? false;
    _onlyCurrentHost = r?.hostId != null;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _localPortCtrl.dispose();
    _remoteHostCtrl.dispose();
    _remotePortCtrl.dispose();
    _pathCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final lp = int.tryParse(_localPortCtrl.text.trim()) ?? 8080;
    final rp = int.tryParse(_remotePortCtrl.text.trim()) ?? lp;
    final rh = _remoteHostCtrl.text.trim().isEmpty
        ? '127.0.0.1'
        : _remoteHostCtrl.text.trim();
    final rule = PortForwardRule(
      id: widget.existing?.id ?? const Uuid().v4(),
      name: _nameCtrl.text.trim().isEmpty ? '端口 $rp' : _nameCtrl.text.trim(),
      localPort: lp,
      remoteHost: rh,
      remotePort: rp,
      hostId: _onlyCurrentHost
          ? (widget.existing?.hostId ?? widget.currentHostId)
          : null,
      useHttps: _useHttps,
      path: _pathCtrl.text.trim(),
    );
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isEdit = widget.existing != null;
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      color: p.textPrimary,
    );

    InputDecoration deco(String hint) => InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12, color: p.textMuted),
          filled: true,
          fillColor: p.surfaceSubtle,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(color: p.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(color: p.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(color: p.accent, width: 1.4),
          ),
        );

    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: p.textSecondary,
            ),
          ),
        );

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      child: SizedBox(
        width: 450,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 10, 11),
              child: Row(
                children: [
                  Icon(Icons.swap_horiz, size: 17, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    isEdit ? '编辑端口转发规则' : '新建端口转发规则',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close, size: 17, color: p.textMuted),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label('名称'),
                    TextFormField(
                      controller: _nameCtrl,
                      style: TextStyle(fontSize: 13, color: p.textPrimary),
                      decoration: deco('如：3x-ui 面板 / Glance / 测试服务'),
                    ),
                    const SizedBox(height: 11),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label('本机端口 *'),
                              TextFormField(
                                controller: _localPortCtrl,
                                style: mono,
                                keyboardType: TextInputType.number,
                                decoration: deco('8080'),
                                validator: (v) {
                                  final n = int.tryParse((v ?? '').trim());
                                  if (n == null || n < 1 || n > 65535) {
                                    return '无效端口';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label('远程目标地址'),
                              TextFormField(
                                controller: _remoteHostCtrl,
                                style: mono,
                                decoration: deco('127.0.0.1'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label('远程端口 *'),
                              TextFormField(
                                controller: _remotePortCtrl,
                                style: mono,
                                keyboardType: TextInputType.number,
                                decoration: deco('8080'),
                                validator: (v) {
                                  final n = int.tryParse((v ?? '').trim());
                                  if (n == null || n < 1 || n > 65535) {
                                    return '无效端口';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    label('打开路径（可选）'),
                    TextFormField(
                      controller: _pathCtrl,
                      style: mono,
                      decoration: deco('如 /panel 或留空'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Checkbox(
                          value: _useHttps,
                          onChanged: (v) =>
                              setState(() => _useHttps = v ?? false),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                        Text(
                          '使用 HTTPS 打开',
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                        const SizedBox(width: 16),
                        if (widget.currentHostId != null) ...[
                          Checkbox(
                            value: _onlyCurrentHost,
                            onChanged: (v) =>
                                setState(() => _onlyCurrentHost = v ?? false),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                          Text(
                            '仅当前主机可见',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
