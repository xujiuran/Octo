import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/quick_command.dart';
import '../../../core/models/vps_host.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../console/output_console_pane.dart';

/// Watches only the execution logs, so streamed command output never rebuilds
/// the whole HomeShell tree.
class LogsConsolePane extends ConsumerWidget {
  const LogsConsolePane({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OutputConsolePane(
      logs: ref.watch(executionLogsProvider),
      onAbort: (id) => ref.read(executionLogsProvider.notifier).abort(id),
      onClear: () => ref.read(executionLogsProvider.notifier).clear(),
      onClose: onClose,
    );
  }
}

class BottomConsoleDock extends ConsumerWidget {
  const BottomConsoleDock({
    super.key,
    required this.isOpen,
    required this.onToggle,
  });

  final bool isOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    if (isOpen) {
      return SizedBox(
        height: 230,
        child: LogsConsolePane(onClose: onToggle),
      );
    }

    final latest = ref.watch(executionLogsProvider).firstOrNull;
    return InkWell(
      onTap: onToggle,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: p.surface,
          border: Border(top: BorderSide(color: p.border)),
        ),
        child: Row(
          children: [
            Icon(Icons.terminal, size: 14, color: p.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                latest == null
                    ? '输出控制台（点击展开）'
                    : '最近执行：${latest.commandTitle} · ${latest.isRunning ? "执行中..." : latest.aborted ? "已中止" : "exit ${latest.exitCode}"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: p.textSecondary),
              ),
            ),
            Icon(Icons.keyboard_arrow_up, size: 17, color: p.textMuted),
          ],
        ),
      ),
    );
  }
}

class RunConfirmDialog extends StatefulWidget {
  const RunConfirmDialog({
    super.key,
    required this.host,
    required this.command,
    required this.vars,
    required this.values,
  });

  final VpsHost host;
  final QuickCommand command;
  final List<CommandVariable> vars;
  final Map<String, String> values;

  @override
  State<RunConfirmDialog> createState() => RunConfirmDialogState();
}

class RunConfirmDialogState extends State<RunConfirmDialog> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final v in widget.vars)
        v.name: TextEditingController(
          text: widget.values[v.name] ?? v.defaultValue,
        ),
    };
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final currentMap = {
      for (final e in _controllers.entries) e.key: e.value.text,
    };
    final preview = widget.command.render(currentMap);

    return AlertDialog(
      title: Text('执行：${widget.command.title}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.host.name} · ${widget.host.addressLabel}',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
              if (widget.vars.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final v in widget.vars) ...[
                  TextField(
                    controller: _controllers[v.name],
                    decoration: InputDecoration(
                      labelText: v.name,
                      helperText: '执行后自动为当前主机记住此参数',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
              const SizedBox(height: 8),
              Text(
                '命令预览',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.consoleBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  preview,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: Color(0xFF38BDF8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: () {
            for (final e in _controllers.entries) {
              widget.values[e.key] = e.value.text;
            }
            Navigator.of(context).pop(true);
          },
          icon: const Icon(Icons.play_arrow, size: 16),
          label: const Text('立即执行'),
        ),
      ],
    );
  }
}
