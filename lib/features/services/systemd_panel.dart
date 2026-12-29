import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class SystemdPanel extends ConsumerWidget {
  const SystemdPanel({
    super.key,
    required this.host,
    required this.onExecuted,
  });

  final VpsHost? host;
  final void Function(ExecutionLogEntry entry) onExecuted;

  Future<void> _addServiceDialog(
    BuildContext context,
    WidgetRef ref,
    VpsHost target,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _AddServiceDialog(),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(watchedServicesProvider.notifier).addService(name);
      ref.read(servicesMapProvider.notifier).refreshHost(target);
    }
  }

  Future<void> _runServiceAction(
    WidgetRef ref,
    VpsHost target,
    SystemServiceInfo s,
    String actionLabel,
    String shellCmd, {
    bool refreshAfter = true,
  }) async {
    final entry = await ref.read(executionLogsProvider.notifier).runRawCommand(
          host: target,
          commandId: 'svc-${s.name}-$actionLabel',
          title: '服务 $actionLabel · ${s.name}',
          shellCommand: shellCmd,
        );
    onExecuted(entry);
    if (refreshAfter) {
      ref.read(servicesMapProvider.notifier).refreshHost(target);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    if (host == null) {
      return Center(
        child: Text('请先在左侧选择一台 VPS 主机', style: TextStyle(color: p.textMuted)),
      );
    }

    final target = host!;
    final servicesAsync = ref.watch(servicesMapProvider)[target.id];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Text(
                '代理与常用服务',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => _addServiceDialog(context, ref, target),
                icon: const Icon(Icons.add, size: 15),
                label: const Text('添加服务'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () =>
                    ref.read(servicesMapProvider.notifier).refreshHost(target),
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('探测'),
              ),
            ],
          ),
        ),
        Expanded(
          child: servicesAsync == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shield_outlined, size: 32, color: p.textMuted),
                      const SizedBox(height: 10),
                      Text(
                        '自动探测 sing-box / xray / mihomo / nginx / caddy 等服务',
                        style: TextStyle(fontSize: 12.5, color: p.textMuted),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => ref
                            .read(servicesMapProvider.notifier)
                            .refreshHost(target),
                        child: const Text('立即探测'),
                      ),
                    ],
                  ),
                )
              : servicesAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  error: (e, _) => Center(
                    child: Text('探测服务失败：$e', style: TextStyle(color: p.danger)),
                  ),
                  data: (services) {
                    if (services.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '未检测到默认关注的已安装服务',
                              style: TextStyle(color: p.textMuted),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _addServiceDialog(context, ref, target),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('手动添加你的服务名'),
                            ),
                          ],
                        ),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < services.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: p.border),
                                _ServiceRow(
                                  service: services[i],
                                  onStart: () => _runServiceAction(
                                    ref,
                                    target,
                                    services[i],
                                    '启动',
                                    'systemctl start ${services[i].name}',
                                  ),
                                  onStop: () => _runServiceAction(
                                    ref,
                                    target,
                                    services[i],
                                    '停止',
                                    'systemctl stop ${services[i].name}',
                                  ),
                                  onRestart: () => _runServiceAction(
                                    ref,
                                    target,
                                    services[i],
                                    '重启',
                                    'systemctl restart ${services[i].name}',
                                  ),
                                  onReload: () => _runServiceAction(
                                    ref,
                                    target,
                                    services[i],
                                    '重载',
                                    'systemctl reload ${services[i].name}',
                                  ),
                                  onLogs: () => _runServiceAction(
                                    ref,
                                    target,
                                    services[i],
                                    '日志',
                                    'journalctl -u ${services[i].name} -n 60 --no-pager',
                                    refreshAfter: false,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.service,
    required this.onStart,
    required this.onStop,
    required this.onRestart,
    required this.onReload,
    required this.onLogs,
  });

  final SystemServiceInfo service;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRestart;
  final VoidCallback onReload;
  final VoidCallback onLogs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final statusColor = service.isActive
        ? p.success
        : service.isFailed
            ? p.danger
            : p.textMuted;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      service.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '${service.activeState} (${service.subState})',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                if (service.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    service.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!service.isActive)
                IconButton(
                  tooltip: '启动',
                  onPressed: onStart,
                  icon: Icon(Icons.play_arrow_rounded, color: p.success, size: 19),
                  visualDensity: VisualDensity.compact,
                )
              else
                IconButton(
                  tooltip: '停止',
                  onPressed: onStop,
                  icon: Icon(Icons.stop_rounded, color: p.danger, size: 19),
                  visualDensity: VisualDensity.compact,
                ),
              IconButton(
                tooltip: '重启',
                onPressed: onRestart,
                icon: Icon(Icons.restart_alt, color: p.textSecondary, size: 18),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                tooltip: '重载配置',
                onPressed: onReload,
                icon: Icon(Icons.sync, color: p.textSecondary, size: 17),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 2),
              OutlinedButton(
                onPressed: onLogs,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 28),
                ),
                child: const Text('日志', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddServiceDialog extends StatefulWidget {
  const _AddServiceDialog();

  @override
  State<_AddServiceDialog> createState() => _AddServiceDialogState();
}

class _AddServiceDialogState extends State<_AddServiceDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加关注的 Systemd 服务'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '服务名（不含 .service）',
          hintText: '例如：sing-box / xray / caddy / cloudflared',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('添加'),
        ),
      ],
    );
  }
}
