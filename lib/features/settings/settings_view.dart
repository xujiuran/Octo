import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';
import '../../core/services/launch_at_login_service.dart';
import '../../core/services/update_service.dart';
import '../../core/ssh/proxy_ssh_socket.dart';
import '../../core/state/app_providers.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import 'update_dialog.dart';

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({
    super.key,
    required this.onExportJson,
    required this.onImportJson,
  });

  final VoidCallback onExportJson;
  final VoidCallback onImportJson;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _syncLaunchAtLoginState();
  }

  Future<void> _syncLaunchAtLoginState() async {
    if (!LaunchAtLoginService.isSupported) return;
    final actual = await LaunchAtLoginService.isEnabled();
    if (!mounted) return;
    final current = ref.read(settingsProvider).value;
    if (current != null && current.launchAtLogin != actual) {
      await ref
          .read(settingsProvider.notifier)
          .updateSettings((s) => s.copyWith(launchAtLogin: actual));
    }
  }

  Future<void> _pickCustomBackground() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择自定义主题壁纸',
      type: FileType.image,
    );
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null || !mounted) return;
    await ref.read(settingsProvider.notifier).updateSettings(
          (s) => s.copyWith(customBackgroundPath: path),
        );
  }

  Future<void> _toggleLaunchAtLogin(bool enabled) async {
    try {
      await LaunchAtLoginService.setEnabled(enabled);
      await ref
          .read(settingsProvider.notifier)
          .updateSettings((s) => s.copyWith(launchAtLogin: enabled));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled ? '已开启开机自动启动' : '已关闭开机自动启动',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('设置开机自启动失败：$e')),
      );
    }
  }

  Future<void> _detectSystemProxy() async {
    final detected = await ProxySshSocket.detectSystemProxy();
    if (!mounted) return;
    if (detected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未检测到系统代理，可手动点击「修改地址」配置')),
      );
      return;
    }
    await ref.read(settingsProvider.notifier).updateSettings(
          (s) => s.copyWith(
            proxyMode: detected.mode,
            proxyHost: detected.host,
            proxyPort: detected.port,
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已自动启用 ${detected.mode.label} 代理：${detected.host}:${detected.port}',
        ),
      ),
    );
  }

  Future<void> _editProxyEndpoint(AppSettings settings) async {
    final res = await showDialog<(String, int)>(
      context: context,
      builder: (_) => _EditProxyDialog(
        initialHost: settings.proxyHost,
        initialPort: settings.proxyPort,
      ),
    );
    if (res != null) {
      await ref.read(settingsProvider.notifier).updateSettings(
            (s) => s.copyWith(proxyHost: res.$1, proxyPort: res.$2),
          );
    }
  }

  Future<void> _editUpdateRepo(String current) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _EditRepoDialog(initialRepo: current),
    );
    if (next != null && next.isNotEmpty) {
      await ref
          .read(settingsProvider.notifier)
          .updateSettings((s) => s.copyWith(updateRepo: next));
    }
  }

  Future<void> _checkUpdates(String repo) async {
    setState(() => _checkingUpdate = true);
    final res = await UpdateService.checkForUpdates(repo);
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    if (res.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.error!)),
      );
      return;
    }

    if (res.hasUpdate && res.latest != null) {
      ref.read(availableUpdateProvider.notifier).setRelease(res.latest);
      await showDialog<void>(
        context: context,
        builder: (_) => UpdateDialog(release: res.latest!),
      );
    } else {
      ref.read(availableUpdateProvider.notifier).setRelease(null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '当前已是最新版本 (v${res.currentVersion})',
          ),
        ),
      );
    }
  }

  Future<void> _addWatchedService(BuildContext context, WidgetRef ref) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _AddWatchedServiceDialog(),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(watchedServicesProvider.notifier).addService(name);
    }
  }

  Future<void> _restorePresetCommands(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final added = await ref
        .read(commandsProvider.notifier)
        .importCommands(AppStorage.defaultPresetCommands());
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added > 0 ? '已补回 $added 条默认快捷指令模板' : '所有默认模板均已存在，无需恢复',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    final availableUpdate = ref.watch(availableUpdateProvider);
    final watchedServices = ref.watch(watchedServicesProvider).value ??
        AppStorage.defaultWatchedServices;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        Text(
          '设置',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: p.textPrimary,
          ),
        ),
        Text(
          '管理外观主题、系统状态栏、监控刷新策略与本地数据备份',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
        if (availableUpdate != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.system_update_alt, size: 17, color: p.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '发现新版本 v${availableUpdate.version}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '当前版本 v${UpdateService.currentVersion}，点击查看更新日志并下载安装包',
                        style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => UpdateDialog(release: availableUpdate),
                  ),
                  child: const Text('立即更新'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),

        // 1. 常规与外观
        _SettingsSection(
          title: '常规与外观',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '主题风格',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '选择 Octo 的工作区配色方案，支持随时在侧边栏底部一键切换',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final preset in AppThemePreset.values)
                        _ThemePresetCard(
                          preset: preset,
                          selected: settings.themePreset == preset,
                          onTap: () => ref
                              .read(settingsProvider.notifier)
                              .updateSettings(
                                (s) => s.copyWith(themePreset: preset),
                              ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (settings.customBackgroundPath != null) ...[
              Divider(height: 1, color: p.border),
              _SettingsRow(
                title: '壁纸磨砂氛围',
                subtitle: '调整背景图片与半透明磨砂卡片的对比层次',
                trailing: _InlineOptionPills<double>(
                  value: settings.backgroundScrim,
                  options: const [
                    (0.18, '鲜明'),
                    (0.36, '适中'),
                    (0.56, '柔和'),
                  ],
                  onChanged: (v) => ref
                      .read(settingsProvider.notifier)
                      .updateSettings((s) => s.copyWith(backgroundScrim: v)),
                ),
              ),
            ],
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: '自定义背景壁纸',
              subtitle: settings.customBackgroundPath != null
                  ? settings.customBackgroundPath!.split(Platform.pathSeparator).last
                  : '可选本地图片作为全局工作台毛玻璃背景',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (settings.customBackgroundPath != null) ...[
                    TextButton(
                      onPressed: () => ref
                          .read(settingsProvider.notifier)
                          .updateSettings(
                            (s) => s.copyWith(clearCustomBackground: true),
                          ),
                      child: const Text('恢复默认'),
                    ),
                    const SizedBox(width: 4),
                  ],
                  OutlinedButton.icon(
                    onPressed: _pickCustomBackground,
                    icon: const Icon(Icons.image_outlined, size: 14),
                    label: const Text('选图片'),
                  ),
                ],
              ),
            ),
            if (LaunchAtLoginService.isSupported) ...[
              Divider(height: 1, color: p.border),
              _SettingsRow(
                title: '开机自动启动',
                subtitle: Platform.isMacOS
                    ? '登录 macOS 时自动启动 Octo（优先写入系统登录项，兼容 LaunchAgents）'
                    : '登录 Windows 时自动启动 Octo',
                trailing: SizedBox(
                  height: 28,
                  child: FittedBox(
                    child: Switch(
                      value: settings.launchAtLogin,
                      onChanged: _toggleLaunchAtLogin,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),

        // 2. macOS 菜单栏状态展示
        if (Platform.isMacOS) ...[
          _SettingsSection(
            title: 'macOS 顶部状态栏',
            children: [
              _SettingsRow(
                title: '在系统状态栏常驻展示',
                subtitle: '在 macOS 顶部菜单栏显示实时节点状态与快捷菜单',
                trailing: SizedBox(
                  height: 28,
                  child: FittedBox(
                    child: Switch(
                      value: settings.enableMenuBar,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateSettings(
                            (s) => s.copyWith(
                              enableMenuBar: v,
                              closeToMenuBar: v ? true : false,
                            ),
                          ),
                    ),
                  ),
                ),
              ),
              if (settings.enableMenuBar) ...[
                Divider(height: 1, color: p.border),
                _SettingsRow(
                  title: '状态栏显示内容',
                  subtitle: '选择状态栏图标右侧展示的实时摘要',
                  trailing: _InlineOptionPills<StatusBarDisplayMode>(
                    value: settings.statusBarMode,
                    options: const [
                      (StatusBarDisplayMode.iconOnly, '仅图标'),
                      (StatusBarDisplayMode.onlineCount, '在线数'),
                      (StatusBarDisplayMode.primaryStats, 'CPU/内存'),
                    ],
                    onChanged: (mode) => ref
                        .read(settingsProvider.notifier)
                        .updateSettings((s) => s.copyWith(statusBarMode: mode)),
                  ),
                ),
              ],
              Divider(height: 1, color: p.border),
              _SettingsRow(
                title: '关闭窗口时',
                subtitle: '选择点击左上角关闭按钮后是常驻状态栏还是直接退出应用',
                trailing: _InlineOptionPills<bool>(
                  value: settings.enableMenuBar && settings.closeToMenuBar,
                  options: const [
                    (true, '保持在状态栏'),
                    (false, '直接关闭'),
                  ],
                  onChanged: (keepInBar) => ref
                      .read(settingsProvider.notifier)
                      .updateSettings(
                        (s) => s.copyWith(
                          closeToMenuBar: keepInBar,
                          enableMenuBar: keepInBar ? true : s.enableMenuBar,
                        ),
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],

        // 3. 监控与刷新
        _SettingsSection(
          title: '监控与连接',
          children: [
            _SettingsRow(
              title: '全局定时刷新',
              subtitle: '定时在后台轮询刷新全部节点状态并同步到状态栏',
              trailing: _InlineOptionPills<int>(
                value: settings.autoRefreshSeconds,
                options: const [
                  (0, '关闭'),
                  (15, '15s'),
                  (30, '30s'),
                  (60, '60s'),
                ],
                onChanged: (sec) => ref
                    .read(settingsProvider.notifier)
                    .updateSettings((s) => s.copyWith(autoRefreshSeconds: sec)),
              ),
            ),
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: 'SSH 连接超时',
              subtitle: '单次 SSH 握手等待的最长时间',
              trailing: _InlineOptionPills<int>(
                value: settings.sshTimeoutSeconds,
                options: const [
                  (5, '5s'),
                  (10, '10s'),
                  (20, '20s'),
                ],
                onChanged: (sec) => ref
                    .read(settingsProvider.notifier)
                    .updateSettings((s) => s.copyWith(sshTimeoutSeconds: sec)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 3.5 SSH 代理（SOCKS5 / HTTP）
        _SettingsSection(
          title: 'SSH 代理（直连 22 端口超时兜底）',
          trailingAction: TextButton.icon(
            onPressed: _detectSystemProxy,
            style: TextButton.styleFrom(
              foregroundColor: p.accent,
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: const Icon(Icons.radar, size: 14),
            label: const Text('自动检测本机代理', style: TextStyle(fontSize: 12)),
          ),
          children: [
            _SettingsRow(
              title: '代理协议',
              subtitle: '不开 TUN 模式时，让 SSH 通过本地 Clash / 代理（如 127.0.0.1:7897）连接',
              trailing: _InlineOptionPills<SshProxyMode>(
                value: settings.proxyMode,
                options: const [
                  (SshProxyMode.none, '关闭'),
                  (SshProxyMode.socks5, 'SOCKS5'),
                  (SshProxyMode.http, 'HTTP'),
                ],
                onChanged: (mode) => ref
                    .read(settingsProvider.notifier)
                    .updateSettings((s) => s.copyWith(proxyMode: mode)),
              ),
            ),
            if (settings.proxyMode != SshProxyMode.none) ...[
              Divider(height: 1, color: p.border),
              _SettingsRow(
                title: '代理地址',
                subtitle: '${settings.proxyHost}:${settings.proxyPort}',
                trailing: OutlinedButton(
                  onPressed: () => _editProxyEndpoint(settings),
                  child: const Text('修改地址'),
                ),
              ),
              Divider(height: 1, color: p.border),
              _SettingsRow(
                title: '内网 / Tailscale 自动直连',
                subtitle: '100.64.x.x、192.168.x.x、10.x.x.x 等私有地址自动绕过代理',
                trailing: SizedBox(
                  height: 28,
                  child: FittedBox(
                    child: Switch(
                      value: settings.proxyBypassPrivate,
                      onChanged: (v) => ref
                          .read(settingsProvider.notifier)
                          .updateSettings(
                            (s) => s.copyWith(proxyBypassPrivate: v),
                          ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),

        // 4. 默认关注的 Systemd 服务
        _SettingsSection(
          title: '默认探测服务 (Systemd)',
          trailingAction: TextButton.icon(
            onPressed: () => _addWatchedService(context, ref),
            style: TextButton.styleFrom(
              foregroundColor: p.accent,
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: const Icon(Icons.add, size: 14),
            label: const Text('添加服务', style: TextStyle(fontSize: 12)),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final svc in watchedServices)
                    Container(
                      padding: const EdgeInsets.fromLTRB(9, 4, 5, 4),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            svc,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: () => ref
                                .read(watchedServicesProvider.notifier)
                                .removeService(svc),
                            child: Icon(
                              Icons.close,
                              size: 13,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 5. 数据与配置备份
        _SettingsSection(
          title: '数据与备份',
          children: [
            _SettingsRow(
              title: '备份主机与自定义指令',
              subtitle: '导出为 JSON 文件，自动剔除敏感密码与私钥内容',
              trailing: OutlinedButton.icon(
                onPressed: widget.onExportJson,
                icon: const Icon(Icons.upload_outlined, size: 14),
                label: const Text('导出 JSON'),
              ),
            ),
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: '从备份恢复配置',
              subtitle: '导入主机列表与快捷指令（不会覆盖已有同名项）',
              trailing: OutlinedButton.icon(
                onPressed: widget.onImportJson,
                icon: const Icon(Icons.download_outlined, size: 14),
                label: const Text('导入 JSON'),
              ),
            ),
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: '补回内置默认快捷指令',
              subtitle: '恢复博客 / Docker / 代理默认模板，保留你自己建的指令',
              trailing: OutlinedButton(
                onPressed: () => _restorePresetCommands(context, ref),
                child: const Text('恢复默认模板'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 6. 应用更新与关于
        _SettingsSection(
          title: '更新与关于',
          children: [
            _SettingsRow(
              title: 'GitHub 发布仓库',
              subtitle: settings.updateRepo,
              trailing: OutlinedButton(
                onPressed: () => _editUpdateRepo(settings.updateRepo),
                child: const Text('修改仓库'),
              ),
            ),
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: '启动时自动检查更新',
              subtitle: '后台检测 GitHub Releases 新版本，不打断使用',
              trailing: SizedBox(
                height: 28,
                child: FittedBox(
                  child: Switch(
                    value: settings.autoCheckUpdates,
                    onChanged: (v) => ref
                        .read(settingsProvider.notifier)
                        .updateSettings((s) => s.copyWith(autoCheckUpdates: v)),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: p.border),
            _SettingsRow(
              title: 'Octo v${UpdateService.currentVersion}',
              subtitle: '纯 SSH 无 Agent 跨平台 VPS 管理与快捷指令控制台',
              trailing: FilledButton.icon(
                onPressed: _checkingUpdate
                    ? null
                    : () => _checkUpdates(settings.updateRepo),
                icon: _checkingUpdate
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.system_update_alt, size: 14),
                label: Text(_checkingUpdate ? '检查中...' : '检查更新'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemePresetCard extends StatelessWidget {
  const _ThemePresetCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final preview = AppColors.paletteFor(preset);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 176,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.surfaceSubtle,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? preview.accent : p.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Miniature split-shell UI preview showing exact sidebar + workspace pairing
            Container(
              height: 68,
              decoration: BoxDecoration(
                color: preview.canvas,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: preview.border),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Row(
                  children: [
                    // Mini sidebar
                    Container(
                      width: 44,
                      color: preview.sidebar,
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFF5F57),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFEBC2E),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF28C840),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: preview.sidebarSurface,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: preview.sidebarBorder,
                                width: 0.6,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 5,
                            width: 24,
                            decoration: BoxDecoration(
                              color: preview.sidebarMuted.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: 5,
                            width: 28,
                            decoration: BoxDecoration(
                              color: preview.sidebarMuted.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, color: preview.sidebarBorder),
                    // Mini workspace
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Mini unified KPI strip
                            Container(
                              height: 14,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 5),
                              decoration: BoxDecoration(
                                color: preview.surface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: preview.border,
                                  width: 0.7,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 16,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: preview.success,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    width: 20,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: preview.accent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    width: 14,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: preview.secondaryAccent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Mini 2-column host cards
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: preview.surface,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: preview.border,
                                          width: 0.7,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(4),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 18,
                                            height: 3.5,
                                            decoration: BoxDecoration(
                                              color: preview.textPrimary
                                                  .withValues(alpha: 0.7),
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                          const Spacer(),
                                          Container(
                                            height: 4,
                                            decoration: BoxDecoration(
                                              color: preview.accent,
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: preview.surface,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: preview.border,
                                          width: 0.7,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(4),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 14,
                                            height: 3.5,
                                            decoration: BoxDecoration(
                                              color: preview.textPrimary
                                                  .withValues(alpha: 0.7),
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                          const Spacer(),
                                          Container(
                                            height: 4,
                                            decoration: BoxDecoration(
                                              color: preview.secondaryAccent,
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    preset.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? preview.accent : p.textPrimary,
                    ),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, size: 13.5, color: preview.accent),
              ],
            ),
            Text(
              preset.tagline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.children,
    this.trailingAction,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              if (trailingAction != null) trailingAction!,
            ],
          ),
        ),
        if (p.hasGlassWallpaper)
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                ),
              ),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}

class _InlineOptionPills<T> extends StatelessWidget {
  const _InlineOptionPills({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (optVal, label) in options)
            InkWell(
              borderRadius: BorderRadius.circular(5),
              onTap: () => onChanged(optVal),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: optVal == value ? p.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  boxShadow: optVal == value
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 2,
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight:
                        optVal == value ? FontWeight.w600 : FontWeight.w400,
                    color: optVal == value ? p.textPrimary : p.textMuted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditProxyDialog extends StatefulWidget {
  const _EditProxyDialog({
    required this.initialHost,
    required this.initialPort,
  });

  final String initialHost;
  final int initialPort;

  @override
  State<_EditProxyDialog> createState() => _EditProxyDialogState();
}

class _EditProxyDialogState extends State<_EditProxyDialog> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  bool _testing = false;
  bool? _reachable;

  @override
  void initState() {
    super.initState();
    _hostCtrl = TextEditingController(text: widget.initialHost);
    _portCtrl = TextEditingController(text: widget.initialPort.toString());
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 7897;
    setState(() {
      _testing = true;
      _reachable = null;
    });
    final ok = await ProxySshSocket.testProxyReachable(host, port);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _reachable = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      title: const Text('配置本地 SSH 代理'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _hostCtrl,
                    decoration: const InputDecoration(
                      labelText: '代理地址',
                      hintText: '127.0.0.1',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '端口',
                      hintText: '7897',
                    ),
                  ),
                ),
              ],
            ),
            if (_reachable != null) ...[
              const SizedBox(height: 10),
              Text(
                _reachable! ? '代理端口可连通' : '无法连接到该代理端口，请确认代理客户端已启动',
                style: TextStyle(
                  fontSize: 12,
                  color: _reachable! ? p.success : p.danger,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _testing ? null : _test,
          child: Text(_testing ? '检测中...' : '测试连通'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final host = _hostCtrl.text.trim().isEmpty
                ? '127.0.0.1'
                : _hostCtrl.text.trim();
            final port = int.tryParse(_portCtrl.text.trim()) ?? 7897;
            Navigator.of(context).pop((host, port));
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _EditRepoDialog extends StatefulWidget {
  const _EditRepoDialog({required this.initialRepo});

  final String initialRepo;

  @override
  State<_EditRepoDialog> createState() => _EditRepoDialogState();
}

class _EditRepoDialogState extends State<_EditRepoDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialRepo);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('配置 GitHub 更新仓库'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '仓库地址 (owner/repo)',
          hintText: '例如：xujiuran/vps-pilot',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _AddWatchedServiceDialog extends StatefulWidget {
  const _AddWatchedServiceDialog();

  @override
  State<_AddWatchedServiceDialog> createState() =>
      _AddWatchedServiceDialogState();
}

class _AddWatchedServiceDialogState extends State<_AddWatchedServiceDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加默认探测服务'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Systemd 服务名',
          hintText: '例如：sing-box / cloudflared / caddy',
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
