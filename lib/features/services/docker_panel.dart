import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class DockerPanel extends ConsumerWidget {
  const DockerPanel({
    super.key,
    required this.host,
    required this.onExecuted,
  });

  final VpsHost? host;
  final void Function(ExecutionLogEntry entry) onExecuted;

  Future<void> _runDockerAction(
    WidgetRef ref,
    VpsHost target,
    DockerContainerInfo c,
    String actionLabel,
    String shellCmd, {
    bool refreshAfter = true,
  }) async {
    final entry = await ref.read(executionLogsProvider.notifier).runRawCommand(
          host: target,
          commandId: 'docker-${c.id}-$actionLabel',
          title: 'Docker $actionLabel · ${c.name}',
          shellCommand: shellCmd,
        );
    onExecuted(entry);
    if (refreshAfter) {
      ref.read(dockerMapProvider.notifier).refreshHost(target);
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
    final dockerAsync = ref.watch(dockerMapProvider)[target.id];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Text(
                'Docker 容器',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              if (dockerAsync?.value != null)
                Text(
                  '${dockerAsync!.value!.where((c) => c.isRunning).length} 运行中 / 共 ${dockerAsync.value!.length}',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () =>
                    ref.read(dockerMapProvider.notifier).refreshHost(target),
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('刷新容器'),
              ),
            ],
          ),
        ),
        Expanded(
          child: dockerAsync == null
              ? _EmptyActionPrompt(
                  icon: Icons.widgets_outlined,
                  title: '尚未拉取容器列表',
                  subtitle: '通过 SSH 获取该主机上的所有 Docker 容器并一键启停或看日志',
                  buttonLabel: '立即拉取',
                  onPressed: () =>
                      ref.read(dockerMapProvider.notifier).refreshHost(target),
                )
              : dockerAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  error: (e, _) => _EmptyActionPrompt(
                    icon: Icons.error_outline,
                    title: '获取 Docker 容器失败',
                    subtitle: '$e',
                    buttonLabel: '重试',
                    onPressed: () => ref
                        .read(dockerMapProvider.notifier)
                        .refreshHost(target),
                  ),
                  data: (containers) {
                    if (containers.isEmpty) {
                      return Center(
                        child: Text(
                          '当前主机没有 Docker 容器',
                          style: TextStyle(color: p.textMuted),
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
                              for (var i = 0; i < containers.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: p.border),
                                _DockerRow(
                                  container: containers[i],
                                  onStart: () => _runDockerAction(
                                    ref,
                                    target,
                                    containers[i],
                                    '启动',
                                    "docker start '${containers[i].name}'",
                                  ),
                                  onStop: () => _runDockerAction(
                                    ref,
                                    target,
                                    containers[i],
                                    '停止',
                                    "docker stop '${containers[i].name}'",
                                  ),
                                  onRestart: () => _runDockerAction(
                                    ref,
                                    target,
                                    containers[i],
                                    '重启',
                                    "docker restart '${containers[i].name}'",
                                  ),
                                  onLogs: () => _runDockerAction(
                                    ref,
                                    target,
                                    containers[i],
                                    '日志',
                                    "docker logs --tail 100 '${containers[i].name}'",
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

class _DockerRow extends StatelessWidget {
  const _DockerRow({
    required this.container,
    required this.onStart,
    required this.onStop,
    required this.onRestart,
    required this.onLogs,
  });

  final DockerContainerInfo container;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRestart;
  final VoidCallback onLogs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final statusColor = container.isRunning ? p.success : p.textMuted;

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
                    Flexible(
                      child: Text(
                        container.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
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
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        container.status,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  container.ports.isEmpty
                      ? container.image
                      : '${container.image}  ·  ${container.ports}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!container.isRunning)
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

class _EmptyActionPrompt extends StatelessWidget {
  const _EmptyActionPrompt({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: p.textMuted),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: p.textMuted),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: onPressed,
              child: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
