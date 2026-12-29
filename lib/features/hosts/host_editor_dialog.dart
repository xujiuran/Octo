import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/ssh/ssh_pool.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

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
  late final TextEditingController _fallbackPortsCtrl;
  late final TextEditingController _fallbackHostCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _passphraseCtrl;
  late final TextEditingController _identityPathCtrl;
  late SshAuthType _authType;

  bool _testing = false;
  ConnectionTestResult? _testResult;

  static String _stripQuotes(String? raw) {
    if (raw == null) return '';
    var s = raw.trim();
    if (s.length >= 2 &&
        ((s.startsWith('"') && s.endsWith('"')) ||
            (s.startsWith("'") && s.endsWith("'")))) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }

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
    _fallbackPortsCtrl = TextEditingController(
      text: h == null || h.fallbackPorts.isEmpty
          ? ''
          : h.fallbackPorts.join(', '),
    );
    _fallbackHostCtrl = TextEditingController(text: h?.fallbackHost ?? '');
    _passwordCtrl = TextEditingController();
    _keyCtrl = TextEditingController();
    _passphraseCtrl = TextEditingController();
    _identityPathCtrl =
        TextEditingController(text: _stripQuotes(h?.identityFilePath));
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
    _fallbackPortsCtrl.dispose();
    _fallbackHostCtrl.dispose();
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
        _identityPathCtrl.text = _stripQuotes(parsed.identityFilePath);
        _authType = SshAuthType.privateKey;
      }
    });
  }

  Future<void> _pickPrivateKeyFile() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;
    final path = files.first.path;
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
    final primaryPort = int.tryParse(_portCtrl.text.trim()) ?? 22;
    final parsedFallbacks = VpsHost.parsePortList(_fallbackPortsCtrl.text)
        .where((p) => p != primaryPort)
        .toList();
    final fallbackHost = _fallbackHostCtrl.text.trim();
    final cleanedIdentity = _stripQuotes(_identityPathCtrl.text);
    final host = VpsHost(
      id: id,
      name: _nameCtrl.text.trim().isEmpty
          ? _hostCtrl.text.trim()
          : _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      port: primaryPort,
      username: _userCtrl.text.trim().isEmpty ? 'root' : _userCtrl.text.trim(),
      authType: _authType,
      group: _groupCtrl.text.trim().isEmpty ? '默认分组' : _groupCtrl.text.trim(),
      tags: widget.existing?.tags ?? const [],
      note: widget.existing?.note ?? '',
      identityFilePath: cleanedIdentity.isEmpty ? null : cleanedIdentity,
      fallbackPorts: parsedFallbacks,
      fallbackHost: fallbackHost.isEmpty ? null : fallbackHost,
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

  InputDecoration _fieldDecoration(
    AppColors p, {
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(fontSize: 12.5, color: p.textMuted),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: p.surfaceSubtle,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: p.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: p.danger, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isEdit = widget.existing != null;
    final fieldStyle = TextStyle(fontSize: 13, color: p.textPrimary);
    final monoStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      color: p.textPrimary,
    );

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 530, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Crisp macOS-style dialog header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 10, 11),
              child: Row(
                children: [
                  Icon(
                    isEdit ? Icons.tune : Icons.add_box_outlined,
                    size: 16.5,
                    color: p.accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isEdit ? '编辑 VPS 主机' : '添加 VPS 主机',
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

            // Form body
            Flexible(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!isEdit) ...[
                        _FieldLabel(label: '快速粘贴 SSH 命令自动识别'),
                        TextField(
                          controller: _quickPasteCtrl,
                          style: monoStyle,
                          decoration: _fieldDecoration(
                            p,
                            hintText:
                                'ssh -p 2222 root@1.2.3.4 -i ~/.ssh/id_ed25519',
                            prefixIcon: Icon(
                              Icons.auto_fix_high,
                              size: 15,
                              color: p.textMuted,
                            ),
                            suffixIcon: TextButton(
                              onPressed: () =>
                                  _applyQuickPaste(_quickPasteCtrl.text),
                              child: const Text(
                                '解析',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          onChanged: _applyQuickPaste,
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Row 1: Display name + Group
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '显示名称'),
                                TextFormField(
                                  controller: _nameCtrl,
                                  style: fieldStyle,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: '如：博客主机 / 香港节点',
                                  ),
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
                                const _FieldLabel(label: '分组'),
                                TextFormField(
                                  controller: _groupCtrl,
                                  style: fieldStyle,
                                  decoration: _fieldDecoration(p),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 11),

                      // Row 2: Host + Port + Username
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 4,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: 'IP 或域名 *'),
                                TextFormField(
                                  controller: _hostCtrl,
                                  style: monoStyle,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: '1.2.3.4',
                                  ),
                                  validator: (v) =>
                                      (v == null || v.trim().isEmpty)
                                          ? '请输入地址'
                                          : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 82,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '端口'),
                                TextFormField(
                                  controller: _portCtrl,
                                  style: monoStyle,
                                  keyboardType: TextInputType.number,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: '22',
                                  ),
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
                                const _FieldLabel(label: '用户名'),
                                TextFormField(
                                  controller: _userCtrl,
                                  style: monoStyle,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: 'root',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 11),

                      // Row 3: Fallback ports + Fallback host
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '备用端口（可选）'),
                                TextFormField(
                                  controller: _fallbackPortsCtrl,
                                  style: monoStyle,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: '如 2222, 2022',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _FieldLabel(label: '备用地址（可选）'),
                                TextFormField(
                                  controller: _fallbackHostCtrl,
                                  style: monoStyle,
                                  decoration: _fieldDecoration(
                                    p,
                                    hintText: '如 Tailscale IP',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Clean macOS-style segmented control for auth type
                      const _FieldLabel(label: '认证方式'),
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _AuthSegment(
                                icon: Icons.key,
                                label: 'SSH 私钥',
                                selected: _authType == SshAuthType.privateKey,
                                onTap: () => setState(
                                  () => _authType = SshAuthType.privateKey,
                                ),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: _AuthSegment(
                                icon: Icons.password,
                                label: '密码认证',
                                selected: _authType == SshAuthType.password,
                                onTap: () => setState(
                                  () => _authType = SshAuthType.password,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_authType == SshAuthType.password) ...[
                        const _FieldLabel(label: 'SSH 密码'),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: true,
                          style: fieldStyle,
                          decoration: _fieldDecoration(
                            p,
                            hintText: '输入登录密码',
                          ),
                        ),
                      ] else ...[
                        const _FieldLabel(label: '本地私钥路径（可选）'),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _identityPathCtrl,
                                style: monoStyle,
                                decoration: _fieldDecoration(
                                  p,
                                  hintText: '~/.ssh/id_ed25519',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _pickPrivateKeyFile,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 35),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.folder_open_outlined,
                                  size: 15),
                              label: const Text(
                                '选文件导入',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const _FieldLabel(label: '私钥内容（可选，导入后保存在本机）'),
                        TextFormField(
                          controller: _keyCtrl,
                          maxLines: 2,
                          style: monoStyle.copyWith(fontSize: 11.5),
                          decoration: _fieldDecoration(
                            p,
                            hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                          ),
                        ),
                        const SizedBox(height: 10),
                        const _FieldLabel(label: '私钥密码 Passphrase（如无可留空）'),
                        TextFormField(
                          controller: _passphraseCtrl,
                          obscureText: true,
                          style: fieldStyle,
                          decoration: _fieldDecoration(p, hintText: '留空表示无密码'),
                        ),
                      ],

                      if (_testResult != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: _testResult!.success
                                ? p.success.withValues(alpha: 0.1)
                                : p.danger.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _testResult!.success
                                  ? p.success.withValues(alpha: 0.35)
                                  : p.danger.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _testResult!.success
                                    ? Icons.check_circle_outline
                                    : Icons.error_outline,
                                size: 15,
                                color: _testResult!.success
                                    ? p.success
                                    : p.danger,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _testResult!.success
                                      ? '连接成功${_testResult!.connectedEndpoint != null ? "（${_testResult!.connectedEndpoint}）" : ""} · 主机名 ${_testResult!.hostname}（${_testResult!.duration.inMilliseconds} ms）'
                                      : '连接失败：${_testResult!.error}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _testResult!.success
                                        ? p.success
                                        : p.danger,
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
              ),
            ),

            // Footer
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering, size: 15),
                    label: Text(_testing ? '测试中...' : '测试连接'),
                  ),
                  const Spacer(),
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

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: p.textSecondary,
        ),
      ),
    );
  }
}

class _AuthSegment extends StatelessWidget {
  const _AuthSegment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 30,
        decoration: BoxDecoration(
          color: selected ? p.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: selected ? Border.all(color: p.border) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? p.accent : p.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? p.textPrimary : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
