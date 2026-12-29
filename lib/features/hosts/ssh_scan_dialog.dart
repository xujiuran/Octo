import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/lan_ssh_scanner.dart';
import '../../core/utils/ssh_config_parser.dart';

class SshScanDialog extends ConsumerStatefulWidget {
  const SshScanDialog({super.key});

  @override
  ConsumerState<SshScanDialog> createState() => _SshScanDialogState();
}

class _SshScanDialogState extends ConsumerState<SshScanDialog> {
  bool get _isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  late int _mode; // 0: 本机 SSH 配置, 1: 局域网 SSH

  bool _localScanning = false;
  String? _localMessage;
  List<VpsHost> _localHosts = [];
  final Set<String> _selectedLocalIds = {};

  final TextEditingController _subnetCtrl =
      TextEditingController(text: '192.168.1');
  final TextEditingController _portCtrl = TextEditingController(text: '22');
  bool _lanScanning = false;
  bool _lanCancelled = false;
  double _lanProgress = 0;
  int _lanScannedCount = 0;
  int _lanTotalCount = 254;
  List<int> _lanScanPorts = const [22];
  List<VpsHost> _lanHosts = [];
  final Set<String> _selectedLanIds = {};
  StreamSubscription<LanScanProgress>? _lanSub;

  @override
  void initState() {
    super.initState();
    _mode = _isDesktop ? 0 : 1;
    _initSubnet();
    if (_isDesktop) {
      _scanLocalSshConfig();
    }
  }

  Future<void> _initSubnet() async {
    final subnets = await LanSshScanner.detectLocalSubnets();
    if (!mounted || subnets.isEmpty) return;
    setState(() => _subnetCtrl.text = subnets.first);
  }

  @override
  void dispose() {
    _lanCancelled = true;
    _lanSub?.cancel();
    _subnetCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  bool _alreadyExists(VpsHost candidate) {
    final existing = ref.read(hostsProvider).value ?? const <VpsHost>[];
    return existing.any(
      (h) =>
          h.host == candidate.host &&
          h.port == candidate.port &&
          h.username == candidate.username,
    );
  }

  bool _isLikelyGitHost(VpsHost h) {
    final lower = '${h.name} ${h.host}'.toLowerCase();
    return lower.contains('github.com') ||
        lower.contains('gitlab.com') ||
        lower.contains('gitee.com') ||
        lower.contains('bitbucket.org');
  }

  Future<void> _scanLocalSshConfig() async {
    setState(() {
      _localScanning = true;
      _localMessage = null;
    });

    final sshDir = SshConfigParser.defaultDesktopSshDir();
    final configPath = SshConfigParser.defaultDesktopSshConfigPath();
    if (sshDir == null || configPath == null) {
      setState(() {
        _localScanning = false;
        _localMessage = '当前平台无默认 ~/.ssh 目录，可切换「局域网设备」或手动选择配置文件。';
      });
      return;
    }

    try {
      final defaultKey = await SshConfigParser.findDefaultPrivateKeyPath();
      final discovered = <VpsHost>[];
      final sources = <String>[];

      final configFile = File(configPath);
      if (await configFile.exists()) {
        final content = await configFile.readAsString();
        final parsed = SshConfigParser.parseOpenSshConfig(content).map((h) {
          if (h.identityFilePath == null && defaultKey != null) {
            return h.copyWith(identityFilePath: defaultKey);
          }
          return h;
        }).toList();
        discovered.addAll(parsed);
        sources.add('~/.ssh/config (${parsed.length})');
      }

      final sep = Platform.isWindows ? '\\' : '/';
      final knownFile = File('$sshDir${sep}known_hosts');
      if (await knownFile.exists()) {
        final knownContent = await knownFile.readAsString();
        final fromKnown = SshConfigParser.parseKnownHosts(
          knownContent,
          defaultKeyPath: defaultKey,
        );
        var addedFromKnown = 0;
        for (final kh in fromKnown) {
          final dup = discovered.any(
            (d) => d.host == kh.host && d.port == kh.port,
          );
          if (!dup) {
            discovered.add(kh);
            addedFromKnown++;
          }
        }
        if (addedFromKnown > 0) {
          sources.add('known_hosts ($addedFromKnown)');
        }
      }

      final autoSelected = <String>{
        for (final h in discovered)
          if (!_alreadyExists(h) && !_isLikelyGitHost(h)) h.id,
      };
      if (!mounted) return;
      setState(() {
        _localScanning = false;
        _localHosts = discovered;
        _selectedLocalIds
          ..clear()
          ..addAll(autoSelected);
        _localMessage = discovered.isEmpty
            ? '未在 $sshDir 中发现主机配置'
            : '${sources.join(" + ")}${defaultKey != null ? " · 已自动匹配默认私钥" : ""}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localScanning = false;
        _localMessage = '扫描失败：$e';
      });
    }
  }

  Future<void> _pickAndScanSshConfig() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择 SSH Config 文件',
      type: FileType.any,
    );
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null) return;
    try {
      final content = await File(path).readAsString();
      final parsed = SshConfigParser.parseOpenSshConfig(content);
      final autoSelected = <String>{
        for (final h in parsed)
          if (!_alreadyExists(h) && !_isLikelyGitHost(h)) h.id,
      };
      if (!mounted) return;
      setState(() {
        _localHosts = parsed;
        _selectedLocalIds
          ..clear()
          ..addAll(autoSelected);
        _localMessage = '已从所选文件解析 ${parsed.length} 台主机';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _localMessage = '读取失败：$e');
    }
  }

  void _startLanScan() {
    final prefix = _subnetCtrl.text.trim();
    if (!RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(prefix)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('网段格式应为类似 192.168.1')),
      );
      return;
    }
    final rawPorts = _portCtrl.text.trim();
    final ports = rawPorts.isEmpty ? [22] : VpsHost.parsePortList(rawPorts);
    if (ports.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('端口格式无效，支持单个或多个端口如 22,2222')),
      );
      return;
    }

    _lanSub?.cancel();
    setState(() {
      _lanScanning = true;
      _lanCancelled = false;
      _lanProgress = 0;
      _lanScannedCount = 0;
      _lanTotalCount = 254 * ports.length;
      _lanScanPorts = ports;
      _lanHosts = [];
      _selectedLanIds.clear();
    });

    _lanSub = LanSshScanner.scanSubnet(
      subnetPrefix: prefix,
      ports: ports,
      isCancelled: () => _lanCancelled,
    ).listen(
      (progress) {
        if (!mounted) return;
        setState(() {
          _lanProgress = progress.ratio;
          _lanScannedCount = progress.scanned;
          _lanTotalCount = progress.total;
          _lanHosts = progress.found;
          for (final h in progress.found) {
            if (!_alreadyExists(h)) {
              _selectedLanIds.add(h.id);
            }
          }
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _lanScanning = false);
      },
    );
  }

  void _stopLanScan() {
    _lanCancelled = true;
    _lanSub?.cancel();
    setState(() => _lanScanning = false);
  }

  Future<void> _confirmAddSelected() async {
    final selected = _mode == 0
        ? _localHosts.where((h) => _selectedLocalIds.contains(h.id)).toList()
        : _lanHosts.where((h) => _selectedLanIds.contains(h.id)).toList();

    if (selected.isEmpty) {
      Navigator.of(context).pop(0);
      return;
    }

    final added = await ref.read(hostsProvider.notifier).importHosts(selected);
    if (mounted) {
      Navigator.of(context).pop(added);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final currentSelectedCount =
        _mode == 0 ? _selectedLocalIds.length : _selectedLanIds.length;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      child: SizedBox(
        width: 540,
        height: 490,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Clean header matching main workspace style
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
              child: Row(
                children: [
                  Icon(Icons.radar, size: 17, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    '扫描 SSH 主机',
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

            // Underline tabs consistent with HomeShell
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                children: [
                  _DialogTab(
                    label: '本机 SSH 配置',
                    selected: _mode == 0,
                    onTap: () => setState(() => _mode = 0),
                  ),
                  const SizedBox(width: 18),
                  _DialogTab(
                    label: '局域网设备',
                    selected: _mode == 1,
                    onTap: () => setState(() => _mode = 1),
                  ),
                  const Spacer(),
                  if (_mode == 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: TextButton.icon(
                        onPressed: _pickAndScanSshConfig,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: const Icon(Icons.folder_open_outlined, size: 14),
                        label: const Text('换个文件', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: _mode == 0 ? _buildLocalScanTab() : _buildLanScanTab(),
              ),
            ),

            // Footer
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                children: [
                  Text(
                    currentSelectedCount > 0
                        ? '已选 $currentSelectedCount 台待添加'
                        : '勾选需要添加的主机',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed:
                        currentSelectedCount == 0 ? null : _confirmAddSelected,
                    icon: const Icon(Icons.add, size: 15),
                    label: Text('添加选中 ($currentSelectedCount)'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalScanTab() {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _localMessage ?? '正在扫描本机 ~/.ssh/config ...',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _localScanning
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _localHosts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '暂未扫描到本机 SSH 配置',
                            style: TextStyle(fontSize: 12.5, color: p.textMuted),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _pickAndScanSshConfig,
                            icon: const Icon(Icons.folder_open_outlined, size: 15),
                            label: const Text('选择 ~/.ssh/config'),
                          ),
                        ],
                      ),
                    )
                  : _HostCheckboxContainer(
                      hosts: _localHosts,
                      selectedIds: _selectedLocalIds,
                      alreadyExists: _alreadyExists,
                      onToggle: (id, checked) {
                        setState(() {
                          if (checked) {
                            _selectedLocalIds.add(id);
                          } else {
                            _selectedLocalIds.remove(id);
                          }
                        });
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildLanScanTab() {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: _InlineLabeledInput(
                label: '网段',
                controller: _subnetCtrl,
                hintText: '192.168.1',
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 146,
              child: _InlineLabeledInput(
                label: '端口',
                controller: _portCtrl,
                hintText: '22,2222',
                keyboardType: TextInputType.text,
              ),
            ),
            const SizedBox(width: 8),
            if (_lanScanning)
              FilledButton.icon(
                onPressed: _stopLanScan,
                style: FilledButton.styleFrom(
                  backgroundColor: p.danger,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 34),
                  maximumSize: const Size(double.infinity, 34),
                ),
                icon: const Icon(Icons.stop, size: 15),
                label: const Text('停止'),
              )
            else
              FilledButton.icon(
                onPressed: _startLanScan,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  maximumSize: const Size(double.infinity, 34),
                ),
                icon: const Icon(Icons.radar, size: 15),
                label: const Text('开始扫描'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_lanScanning || _lanScannedCount > 0) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: _lanScanning ? _lanProgress : 1.0,
              minHeight: 3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _lanScanning
                ? '正在探测 ${_subnetCtrl.text}.1~254 · 端口 ${_lanScanPorts.join(",")}（$_lanScannedCount/$_lanTotalCount），已发现 ${_lanHosts.length} 台...'
                : '扫描完成：共发现 ${_lanHosts.length} 台开放 SSH 的局域网设备',
            style: TextStyle(fontSize: 11.5, color: p.textMuted),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: _lanHosts.isEmpty
              ? Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: p.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.wifi_find,
                            size: 28,
                            color: p.textMuted,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '点击「开始扫描」探测局域网内开放 SSH 的设备',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '适合发现同网段内的 NAS / 软路由 / 树莓派 / 本地虚拟机',
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : _HostCheckboxContainer(
                  hosts: _lanHosts,
                  selectedIds: _selectedLanIds,
                  alreadyExists: _alreadyExists,
                  onToggle: (id, checked) {
                    setState(() {
                      if (checked) {
                        _selectedLanIds.add(id);
                      } else {
                        _selectedLanIds.remove(id);
                      }
                    });
                  },
                ),
        ),
      ],
    );
  }
}

class _InlineLabeledInput extends StatelessWidget {
  const _InlineLabeledInput({
    required this.label,
    required this.controller,
    required this.hintText,
    this.keyboardType,
  });

  final String label;
  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: p.textMuted,
            ),
          ),
          Container(
            width: 1,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            color: p.border,
          ),
          Expanded(
            child: Transform.translate(
              offset: const Offset(0, -1),
              child: TextField(
                controller: controller,
                keyboardType: keyboardType,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.0,
                  color: p.textPrimary,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: hintText,
                  hintStyle: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    height: 1.0,
                    color: p.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogTab extends StatelessWidget {
  const _DialogTab({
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
      onTap: onTap,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? p.accent : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accent : p.textMuted,
          ),
        ),
      ),
    );
  }
}

class _HostCheckboxContainer extends StatelessWidget {
  const _HostCheckboxContainer({
    required this.hosts,
    required this.selectedIds,
    required this.alreadyExists,
    required this.onToggle,
  });

  final List<VpsHost> hosts;
  final Set<String> selectedIds;
  final bool Function(VpsHost) alreadyExists;
  final void Function(String id, bool checked) onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ListView.separated(
          itemCount: hosts.length,
          separatorBuilder: (_, __) => Divider(height: 1, color: p.border),
          itemBuilder: (ctx, i) {
            final h = hosts[i];
            final exists = alreadyExists(h);
            final checked = selectedIds.contains(h.id);
            return InkWell(
              onTap: exists ? null : () => onToggle(h.id, !checked),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  h.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: exists
                                        ? p.textMuted
                                        : p.textPrimary,
                                  ),
                                ),
                              ),
                              if (exists) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Text(
                                    '已添加',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            h.identityFilePath != null
                                ? '${h.addressLabel}  ·  ${h.identityFilePath}'
                                : h.addressLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: checked,
                        onChanged:
                            exists ? null : (v) => onToggle(h.id, v ?? false),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
