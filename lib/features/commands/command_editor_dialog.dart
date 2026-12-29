import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/quick_command.dart';
import '../../core/state/app_providers.dart';

class CommandEditorDialog extends ConsumerStatefulWidget {
  const CommandEditorDialog({super.key, this.existing});

  final QuickCommand? existing;

  @override
  ConsumerState<CommandEditorDialog> createState() =>
      _CommandEditorDialogState();
}

class _CommandEditorDialogState extends ConsumerState<CommandEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _workDirCtrl;
  late final TextEditingController _cmdCtrl;
  late CommandCategory _category;
  late CommandOutputMode _outputMode;
  late bool _confirmBeforeRun;
  late bool _pinned;

  @override
  void initState() {
    super.initState();
    final c = widget.existing;
    _titleCtrl = TextEditingController(text: c?.title ?? '');
    _descCtrl = TextEditingController(text: c?.description ?? '');
    _workDirCtrl = TextEditingController(text: c?.workingDir ?? '');
    _cmdCtrl = TextEditingController(text: c?.command ?? '');
    _category = c?.category ?? CommandCategory.blog;
    _outputMode = c?.outputMode ?? CommandOutputMode.stream;
    _confirmBeforeRun = c?.confirmBeforeRun ?? false;
    _pinned = c?.pinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _workDirCtrl.dispose();
    _cmdCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final cmd = QuickCommand(
      id: widget.existing?.id ?? const Uuid().v4(),
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      workingDir: _workDirCtrl.text.trim().isEmpty
          ? null
          : _workDirCtrl.text.trim(),
      command: _cmdCtrl.text.trim(),
      category: _category,
      outputMode: _outputMode,
      confirmBeforeRun: _confirmBeforeRun,
      pinned: _pinned,
      hostId: widget.existing?.hostId,
    );
    await ref.read(commandsProvider.notifier).upsertCommand(cmd);
    if (mounted) Navigator.of(context).pop(cmd);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新建快捷指令' : '编辑快捷指令'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText: '指令名称 *',
                    hintText: '如：博客一键构建并部署',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入名称' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  decoration: const InputDecoration(
                    labelText: '简要说明',
                    hintText: '方便以后快速想起这条指令干什么用',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<CommandCategory>(
                        initialValue: _category,
                        decoration: const InputDecoration(labelText: '分类'),
                        items: CommandCategory.values
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child: Text(c.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _category = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<CommandOutputMode>(
                        initialValue: _outputMode,
                        decoration: const InputDecoration(labelText: '展示模式'),
                        items: CommandOutputMode.values
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(m.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _outputMode = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _workDirCtrl,
                  decoration: const InputDecoration(
                    labelText: '工作目录（可选，支持变量）',
                    hintText: '如：/var/www/blog 或 {{目录:/opt/docker}}',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _cmdCtrl,
                  maxLines: 4,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'Shell 命令 *',
                    hintText: '支持 {{变量名:默认值}}，例如：docker restart {{容器名:nginx}}',
                    alignLabelWithHint: true,
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? '请输入命令' : null,
                ),
                const SizedBox(height: 8),
                Text(
                  '提示：使用 {{变量名:默认值}} 可在每次点击执行时自动弹出参数表单。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('执行前二次确认（防误触）'),
                  value: _confirmBeforeRun,
                  onChanged: (v) => setState(() => _confirmBeforeRun = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('置顶到常用区'),
                  value: _pinned,
                  onChanged: (v) => setState(() => _pinned = v),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存指令'),
        ),
      ],
    );
  }
}
