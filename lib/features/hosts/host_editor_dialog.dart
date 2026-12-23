import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/ssh/ssh_pool.dart';
import '../../core/state/app_providers.dart';

class HostEditorDialog extends ConsumerStatefulWidget {
  const HostEditorDialog({super.key, this.existing});

  final VpsHost? existing;

  @override
  ConsumerState<HostEditorDialog> createState() => _HostEditorDialogState();
}

class _HostEditorDialogState extends ConsumerState<HostEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _quickPasteCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _groupCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _passphraseCtrl;
  late final TextEditingController _identityPathCtrl;
  late SshAuthType _authType;

  bool _testing = false;
  ConnectionTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    final h = widget.existing;
    _quickPasteCtrl = TextEditingController();
    _nameCtrl = TextEditingController(text: h?.name ?? '');
    _hostCtrl = TextEditingController(text: h?.host ?? '');
    _portCtrl = TextEditingController(text: (h?.port ?? 22).toString());
    _userCtrl = TextEditingController(text: h?.username ?? 'root');
    _groupCtrl = TextEditingController(text: h?.group ?? '默认分组');
    _passwordCtrl = TextEditingController();
    _keyCtrl = TextEditingController();
    _passphraseCtrl = TextEditingController();
    _identityPathCtrl = TextEditingController(text: h?.identityFilePath ?? '');
    _authType = h?.authType ?? SshAuthType.privateKey;

    if (h != null) {
      _loadSecret(h.id);
    }
  }

  Future<void> _loadSecret(String hostId) async {
    final secret = await ref.read(appStorageProvider).loadHostSecret(hostId);
    if (!mounted) return;
    setState(() {
      _passwordCtrl.text = secret.password ?? '';
      _keyCtrl.text = secret.privateKey ?? '';
      _passphraseCtrl.text = secret.passphrase ?? '';
    });
  }

  @override
  void dispose() {
    _quickPasteCtrl.dispose();
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _groupCtrl.dispose();
    _passwordCtrl.dispose();
    _keyCtrl.dispose();
    _passphraseCtrl.dispose();
    _identityPathCtrl.dispose();
    super.dispose();
  }

  void _applyQuickPaste(String raw) {
    final parsed = ParsedSshQuickInput.tryParse(raw);
    if (parsed == null) return;
    setState(() {
      _hostCtrl.text = parsed.host;
      _portCtrl.text = parsed.port.toString();
      _userCtrl.text = parsed.username;
      if (_nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = parsed.host;
      }
      if (parsed.identityFilePath != null) {
        _identityPathCtrl.text = parsed.identityFilePath!;
        _authType = SshAuthType.privateKey;
      }
    });
  }

  Future<void> _pickPrivateKeyFile() async {
    final res = await FilePicker.pickFiles(type: FileType.any);
    final path = res?.files.single.path;
    if (path == null) return;
    final content = await File(path).readAsString();
    if (!mounted) return;
    setState(() {
      _identityPathCtrl.text = path;
      _keyCtrl.text = content;
    });
  }

  (VpsHost, HostSecret) _buildDraft() {
    final id = widget.existing?.id ?? const Uuid().v4();
    final host = VpsHost(
      id: id,
      name: _nameCtrl.text.trim().isEmpty
          ? _hostCtrl.text.trim()
          : _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 22,
      username: _userCtrl.text.trim().isEmpty ? 'root' : _userCtrl.text.trim(),
      authType: _authType,
      group: _groupCtrl.text.trim().isEmpty ? '默认分组' : _groupCtrl.text.trim(),
      identityFilePath: _identityPathCtrl.text.trim().isEmpty
          ? null
          : _identityPathCtrl.text.trim(),
    );
    final secret = HostSecret(
      password: _authType == SshAuthType.password ? _passwordCtrl.text : null,
      privateKey: _authType == SshAuthType.privateKey ? _keyCtrl.text : null,
      passphrase:
          _authType == SshAuthType.privateKey ? _passphraseCtrl.text : null,
    );
    return (host, secret);
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final (host, secret) = _buildDraft();
    final res = await ref.read(sshPoolProvider).testConnection(host, secret);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final (host, secret) = _buildDraft();
    await ref.read(hostsProvider.notifier).upsertHost(host, secret: secret);
    if (mounted) Navigator.of(context).pop(host);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.existing == null ? '添加 VPS 主机' : '编辑 VPS 主机'),
      content: SizedBox(
        width: 500,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.existing == null) ...[
                  TextField(
                    controller: _quickPasteCtrl,
                    decoration: InputDecoration(
                      labelText: '快速粘贴 SSH 命令自动识别',
                      hintText: 'ssh -p 2222 root@1.2.3.4 -i ~/.ssh/id_ed25519',
                      prefixIcon: const Icon(Icons.auto_fix_high, size: 18),
                      suffixIcon: TextButton(
                        onPressed: () => _applyQuickPaste(_quickPasteCtrl.text),
                        child: const Text('解析'),
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: _applyQuickPaste,
                  ),
                  const SizedBox(height: 14),
                ],
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '显示名称',
                    hintText: '如：博客主机 / 香港代理节点',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _hostCtrl,
                        decoration: const InputDecoration(
                          labelText: 'IP 或域名 *',
                          hintText: '1.2.3.4',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? '请输入地址' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _portCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: '端口'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _userCtrl,
                        decoration: const InputDecoration(labelText: '用户名'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _groupCtrl,
                        decoration: const InputDecoration(labelText: '分组'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SegmentedButton<SshAuthType>(
                  segments: const [
                    ButtonSegment(
                      value: SshAuthType.privateKey,
                      label: Text('SSH 私钥'),
                      icon: Icon(Icons.key),
                    ),
                    ButtonSegment(
                      value: SshAuthType.password,
                      label: Text('密码认证'),
                      icon: Icon(Icons.password),
                    ),
                  ],
                  selected: {_authType},
                  onSelectionChanged: (s) =>
                      setState(() => _authType = s.first),
                ),
                const SizedBox(height: 12),
                if (_authType == SshAuthType.password)
                  TextFormField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'SSH 密码'),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _identityPathCtrl,
                          decoration: const InputDecoration(
                            labelText: '本地私钥路径（可选）',
                            hintText: '~/.ssh/id_ed25519',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _pickPrivateKeyFile,
                        icon: const Icon(Icons.file_open, size: 18),
                        label: const Text('选文件导入'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _keyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: '私钥内容 (推荐点「选文件导入」，可避免 macOS 沙盒拦截)',
                      hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _passphraseCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '私钥密码 Passphrase（如无可留空）',
                    ),
                  ),
                ],
                if (_testResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _testResult!.success
                          ? Colors.green.withValues(alpha: 0.14)
                          : scheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _testResult!.success
                          ? '连接成功！主机名：${_testResult!.hostname}（耗时 ${_testResult!.duration.inMilliseconds} ms）'
                          : '连接失败：${_testResult!.error}',
                      style: TextStyle(
                        fontSize: 12,
                        color: _testResult!.success
                            ? Colors.green.shade700
                            : scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _testing ? null : _testConnection,
          icon: _testing
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.wifi_tethering, size: 18),
          label: const Text('测试连接'),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
