import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class OutputConsolePane extends StatefulWidget {
  const OutputConsolePane({
    super.key,
    required this.logs,
    required this.onAbort,
    required this.onClear,
    this.compactHeader = false,
    this.onClose,
  });

  final List<ExecutionLogEntry> logs;
  final void Function(String entryId) onAbort;
  final VoidCallback onClear;
  final bool compactHeader;
  final VoidCallback? onClose;

  @override
  State<OutputConsolePane> createState() => _OutputConsolePaneState();
}

class _OutputConsolePaneState extends State<OutputConsolePane> {
  final ScrollController _outputScrollCtrl = ScrollController();
  String? _selectedEntryId;

  @override
  void didUpdateWidget(covariant OutputConsolePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.logs.isNotEmpty &&
        (oldWidget.logs.isEmpty ||
            widget.logs.first.id != oldWidget.logs.first.id)) {
      _selectedEntryId = widget.logs.first.id;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_outputScrollCtrl.hasClients) {
        _outputScrollCtrl.jumpTo(_outputScrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _outputScrollCtrl.dispose();
    super.dispose();
  }

  void _openFullscreenLog(ExecutionLogEntry entry) {
    final p = context.palette;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          body: Column(
            children: [
              Container(
                height: 40,
                padding: EdgeInsets.only(
                  left: Platform.isMacOS ? 76 : 8,
                  right: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(ctx).pop(),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close, size: 16, color: p.textSecondary),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '${entry.commandTitle} · ${entry.hostName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '复制全部输出',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: entry.output));
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('已复制输出')),
                        );
                      },
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.copy, size: 16, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  color: p.consoleBg,
                  padding: const EdgeInsets.all(16),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      '\$ ${entry.renderedCommand}\n\n${entry.output.isEmpty ? "(无输出)" : entry.output}',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.5,
                        color: p.consoleText,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final logs = widget.logs;
    final active = logs.isEmpty
        ? null
        : logs.firstWhere(
            (e) => e.id == _selectedEntryId,
            orElse: () => logs.first,
          );

    return Container(
      color: p.consoleBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.consoleHeader,
              border: Border(bottom: BorderSide(color: p.consoleBorder)),
            ),
            child: Row(
              children: [
                const Icon(Icons.terminal, size: 14, color: Color(0xFF94A3B8)),
                const SizedBox(width: 6),
                const Text(
                  '输出控制台',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE2E8F0),
                  ),
                ),
                const SizedBox(width: 10),
                if (logs.isNotEmpty)
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: logs.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (ctx, i) {
                        final item = logs[i];
                        final selected = item.id == active?.id;
                        final dotColor = item.isRunning
                            ? Colors.amber
                            : item.aborted
                                ? Colors.orange
                                : item.exitCode == 0
                                    ? const Color(0xFF22C55E)
                                    : const Color(0xFFEF4444);
                        return Center(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(5),
                            onTap: () =>
                                setState(() => _selectedEntryId = item.id),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? const Color(0xFF1E293B)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: dotColor,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    item.commandTitle,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: selected
                                          ? Colors.white
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  )
                else
                  const Spacer(),
                if (active != null && active.isRunning)
                  TextButton.icon(
                    onPressed: () => widget.onAbort(active.id),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 26),
                    ),
                    icon: const Icon(Icons.stop, size: 14),
                    label: const Text('停止', style: TextStyle(fontSize: 11.5)),
                  ),
                if (active != null) ...[
                  IconButton(
                    tooltip: '复制',
                    icon: const Icon(
                      Icons.copy,
                      size: 14,
                      color: Color(0xFF94A3B8),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: active.output));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制输出')),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: '全屏',
                    icon: const Icon(
                      Icons.open_in_full,
                      size: 14,
                      color: Color(0xFF94A3B8),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openFullscreenLog(active),
                  ),
                ],
                if (logs.isNotEmpty)
                  IconButton(
                    tooltip: '清空',
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 15,
                      color: Color(0xFF94A3B8),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClear,
                  ),
                if (widget.onClose != null)
                  IconButton(
                    tooltip: '收起控制台',
                    icon: const Icon(
                      Icons.keyboard_arrow_down,
                      size: 18,
                      color: Color(0xFF94A3B8),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Expanded(
            child: active == null
                ? const Center(
                    child: Text(
                      '点击任意快捷指令、Docker 或服务按钮，输出会实时显示在这里',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '\$ ${active.renderedCommand}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: Color(0xFF38BDF8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (!active.isRunning)
                              Text(
                                active.aborted
                                    ? '已中止'
                                    : 'exit ${active.exitCode ?? "-"}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: active.aborted
                                      ? Colors.orangeAccent
                                      : active.exitCode == 0
                                          ? const Color(0xFF4ADE80)
                                          : const Color(0xFFF87171),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _outputScrollCtrl,
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                          child: SelectableText(
                            active.output.isEmpty
                                ? (active.isRunning ? '正在执行...' : '(无输出)')
                                : active.output,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              height: 1.48,
                              color: p.consoleText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
