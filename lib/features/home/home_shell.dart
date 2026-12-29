import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/app_settings.dart';
import '../../core/models/quick_command.dart';
import '../../core/models/server_metrics.dart';
import '../../core/models/vps_host.dart';
import '../../core/services/status_bar_bridge.dart';
import '../../core/services/update_service.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/ssh_config_parser.dart';
import '../commands/command_editor_dialog.dart';
import '../console/output_console_pane.dart';
import '../dashboard/fleet_dashboard_view.dart';
import '../hosts/host_editor_dialog.dart';
import '../hosts/ssh_scan_dialog.dart';
import '../network/ports_panel.dart';
import '../network/snapshot_panel.dart';
import '../network/speed_test_panel.dart';
import '../services/docker_panel.dart';
import '../services/systemd_panel.dart';
import '../settings/settings_view.dart';
import '../settings/update_dialog.dart';
import '../terminal/terminal_page.dart';
import '../tunnels/tunnels_panel.dart';

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

enum _PrimarySection { dashboard, host, settings }

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  CommandCategory? _selectedCategory;
  _PrimarySection _section = _PrimarySection.dashboard;
  int _workspaceTab = 0; // 0: 全部指令, 1: Docker, 2: 代理与服务
  int _mobileTab = 0;
  bool _sidebarCollapsed = false;
  bool _bottomConsoleOpen = false;
  String _searchQuery = '';
  String? _lastAutoRefreshedHostId;
  Timer? _globalRefreshTimer;
  Timer? _updateDelayTimer;
  Timer? _updatePollTimer;
  DateTime? _lastUpdateCheckAt;
  String? _dismissedPillVersion;
  int _activeRefreshInterval = 0;
  bool _updatePollInitialized = false;
  String? _lastMenuBarSignature;

  bool get _isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StatusBarBridge.init(
      onRefreshRequested: _refreshAllHosts,
      onOpenUpdateRequested: _openAvailableUpdateDialog,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final current = ref.read(settingsProvider).value;
      if (current != null && current.autoCheckUpdates) {
        final last = _lastUpdateCheckAt;
        if (last == null ||
            DateTime.now().difference(last) >= const Duration(minutes: 15)) {
          _runSilentUpdateCheck(current.updateRepo);
        }
      }
    }
  }

  void _openAvailableUpdateDialog() {
    if (!mounted) return;
    final latest = ref.read(availableUpdateProvider);
    if (latest != null) {
      showDialog<void>(
        context: context,
        builder: (_) => UpdateDialog(release: latest),
      );
    } else {
      setState(() => _section = _PrimarySection.settings);
    }
  }

  void _ensureUpdatePolling(AppSettings settings) {
    if (!settings.autoCheckUpdates) {
      _updateDelayTimer?.cancel();
      _updateDelayTimer = null;
      _updatePollTimer?.cancel();
      _updatePollTimer = null;
      _updatePollInitialized = false;
      return;
    }
    if (_updatePollInitialized) return;
    _updatePollInitialized = true;

    // Delay initial check by 3s so it never janks startup or flashes abruptly.
    _updateDelayTimer?.cancel();
    _updateDelayTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) _runSilentUpdateCheck(settings.updateRepo);
    });

    _updatePollTimer?.cancel();
    _updatePollTimer = Timer.periodic(const Duration(hours: 2), (_) {
      final current = ref.read(settingsProvider).value;
      if (mounted && current != null && current.autoCheckUpdates) {
        _runSilentUpdateCheck(current.updateRepo);
      }
    });
  }

  Future<void> _runSilentUpdateCheck(String repo) async {
    _lastUpdateCheckAt = DateTime.now();
    final res = await UpdateService.checkForUpdates(repo);
    if (!mounted) return;
    if (res.hasUpdate && res.latest != null) {
      ref.read(availableUpdateProvider.notifier).setRelease(res.latest!);
    } else if (res.error == null) {
      ref.read(availableUpdateProvider.notifier).setRelease(null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _globalRefreshTimer?.cancel();
    _updateDelayTimer?.cancel();
    _updatePollTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _refreshAllHosts() {
    final hosts = ref.read(hostsProvider).value ?? const <VpsHost>[];
    final notifier = ref.read(metricsMapProvider.notifier);
    for (final h in hosts) {
      notifier.refreshHost(h);
    }
  }

  void _syncGlobalRefreshTimer(int seconds) {
    if (_activeRefreshInterval == seconds) return;
    _activeRefreshInterval = seconds;
    _globalRefreshTimer?.cancel();
    if (seconds > 0) {
      _globalRefreshTimer = Timer.periodic(Duration(seconds: seconds), (_) {
        if (mounted) _refreshAllHosts();
      });
    }
  }

  void _syncMacMenuBar({
    required AppSettings settings,
    required List<VpsHost> hosts,
    required Map<String, AsyncValue<ServerMetrics>> metricsMap,
    String? updateVersion,
  }) {
    if (!Platform.isMacOS) return;
    var onlineCount = 0;
    ServerMetrics? firstOnline;
    final summaries = <StatusBarHostSummary>[];

    for (final h in hosts) {
      final m = metricsMap[h.id]?.value;
      if (m != null) {
        onlineCount++;
        firstOnline ??= m;
        final cpu = (m.cpuPercent * 100).toStringAsFixed(0);
        final mem = (m.memPercent * 100).toStringAsFixed(0);
        summaries.add(
          StatusBarHostSummary(
            name: h.name,
            online: true,
            detail: 'CPU $cpu% · 内存 $mem% · ${m.latencyMs}ms',
          ),
        );
      } else {
        summaries.add(
          StatusBarHostSummary(
            name: h.name,
            online: false,
            detail: metricsMap[h.id]?.hasError == true ? '连接失败' : '未探测',
          ),
        );
      }
    }

    String title = '';
    switch (settings.statusBarMode) {
      case StatusBarDisplayMode.iconOnly:
        title = '';
      case StatusBarDisplayMode.onlineCount:
        title = hosts.isEmpty ? '' : '$onlineCount/${hosts.length}';
      case StatusBarDisplayMode.primaryStats:
        if (firstOnline != null) {
          final cpu = (firstOnline.cpuPercent * 100).toStringAsFixed(0);
          final mem = (firstOnline.memPercent * 100).toStringAsFixed(0);
          title = '$cpu% · $mem%';
        } else {
          title = hosts.isEmpty ? '' : '$onlineCount/${hosts.length}';
        }
    }

    // Opening a platform channel on every rebuild is expensive; only push the
    // menu bar state when it actually changed.
    final signature = [
      settings.enableMenuBar,
      settings.closeToMenuBar,
      title,
      updateVersion ?? '',
      for (final s in summaries) '${s.name}:${s.online}:${s.detail}',
    ].join('|');
    if (signature == _lastMenuBarSignature) return;
    _lastMenuBarSignature = signature;

    StatusBarBridge.update(
      enabled: settings.enableMenuBar,
      closeToMenuBar: settings.closeToMenuBar,
      title: title,
      hosts: summaries,
      updateVersion: updateVersion,
    );
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _onHostSelected(VpsHost host) {
    setState(() => _section = _PrimarySection.host);
    ref.read(selectedHostIdProvider.notifier).select(host.id);
    _autoRefreshHost(host);
  }

  void _autoRefreshHost(VpsHost host) {
    if (_lastAutoRefreshedHostId == host.id) return;
    _lastAutoRefreshedHostId = host.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(metricsMapProvider.notifier).refreshHost(host);
    });
  }

  Future<void> _editHostAndRefresh(VpsHost host) async {
    final updated = await showDialog<VpsHost>(
      context: context,
      builder: (_) => HostEditorDialog(existing: host),
    );
    if (updated != null && mounted) {
      ref.read(metricsMapProvider.notifier).refreshHost(updated);
    }
  }

  Future<void> _openSshScanner() async {
    final added = await showDialog<int>(
      context: context,
      builder: (_) => const SshScanDialog(),
    );
    if (added != null && added > 0) {
      _showSnack('已通过扫描添加 $added 台 SSH 主机');
    }
  }

  Future<void> _importJsonBundle() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final bundle = SshConfigParser.importBundleJson(raw);
      final hostAdded =
          await ref.read(hostsProvider.notifier).importHosts(bundle.hosts);
      final cmdAdded = await ref
          .read(commandsProvider.notifier)
          .importCommands(bundle.commands);
      _showSnack('恢复完成：新增 $hostAdded 台主机，$cmdAdded 条快捷指令');
    } catch (e) {
      _showSnack('JSON 配置解析失败：$e');
    }
  }

  Future<void> _exportJsonBundle() async {
    final hosts = ref.read(hostsProvider).value ?? const <VpsHost>[];
    final cmds = ref.read(commandsProvider).value ?? const <QuickCommand>[];
    final jsonStr =
        SshConfigParser.exportBundleJson(hosts: hosts, commands: cmds);

    if (_isDesktop) {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: '备份 Octo 配置（不含私钥密码）',
        fileName: 'octo-config.json',
        bytes: Uint8List.fromList(utf8.encode(jsonStr)),
      );
      if (savedUri != null) {
        _showSnack('配置已备份至 ${savedUri.toFilePath()}');
        return;
      }
    }

    await Clipboard.setData(ClipboardData(text: jsonStr));
    _showSnack('配置 JSON 已复制到剪贴板（不含敏感密码与私钥）');
  }

  Map<String, String> _resolveInitialVars(VpsHost host, QuickCommand cmd) {
    final vars = cmd.extractVariables();
    final saved =
        ref.read(paramMemoryProvider.notifier).getSaved(host.id, cmd.id);
    return {
      for (final v in vars) v.name: saved[v.name] ?? v.defaultValue,
    };
  }

  Future<void> _triggerCommand(
    VpsHost host,
    QuickCommand cmd, {
    bool forceEditParams = false,
  }) async {
    final vars = cmd.extractVariables();
    final values = _resolveInitialVars(host, cmd);

    final hasEmptyVar = vars.any((v) => (values[v.name] ?? '').trim().isEmpty);
    if (forceEditParams || cmd.confirmBeforeRun || hasEmptyVar) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _RunConfirmDialog(
          host: host,
          command: cmd,
          vars: vars,
          values: values,
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;

    final width = MediaQuery.of(context).size.width;
    if (cmd.outputMode != CommandOutputMode.silent) {
      if (width < 680) {
        setState(() => _mobileTab = 2);
      } else if (width < 1220) {
        setState(() => _bottomConsoleOpen = true);
      }
    }

    final entry = await ref.read(executionLogsProvider.notifier).runQuickCommand(
          host: host,
          command: cmd,
          variables: values,
        );

    if (!mounted) return;
    if (cmd.outputMode == CommandOutputMode.silent) {
      _showSnack(
        entry.exitCode == 0
            ? '「${cmd.title}」执行成功'
            : '「${cmd.title}」执行失败 (exit: ${entry.exitCode})',
      );
    }
  }

  void _handlePanelExecuted(double width) {
    if (width < 680) {
      setState(() => _mobileTab = 2);
    } else if (width < 1220) {
      setState(() => _bottomConsoleOpen = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hostsAsync = ref.watch(hostsProvider);
    final commandsAsync = ref.watch(commandsProvider);
    final paramMemory = ref.watch(paramMemoryProvider).value ?? const {};
    final selectedHostId = ref.watch(selectedHostIdProvider);
    final metricsMap = ref.watch(metricsMapProvider);
    final tunnelStates = ref.watch(tunnelStatesProvider);
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    final availableUpdate = ref.watch(availableUpdateProvider);

    ref.listen<AsyncValue<List<VpsHost>>>(hostsProvider, (_, next) {
      final list = next.value;
      if (list != null && list.isNotEmpty && _lastAutoRefreshedHostId == null) {
        final selectedId = ref.read(selectedHostIdProvider);
        final target = list.firstWhere(
          (h) => h.id == selectedId,
          orElse: () => list.first,
        );
        _autoRefreshHost(target);
      }
    });

    final hosts = hostsAsync.value ?? const <VpsHost>[];
    final commands = commandsAsync.value ?? const <QuickCommand>[];

    _syncGlobalRefreshTimer(settings.autoRefreshSeconds);
    if (ref.watch(settingsProvider).hasValue) {
      _ensureUpdatePolling(settings);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncMacMenuBar(
          settings: settings,
          hosts: hosts,
          metricsMap: metricsMap,
          updateVersion: availableUpdate?.version,
        );
      }
    });

    VpsHost? currentHost;
    if (hosts.isNotEmpty) {
      currentHost = hosts.firstWhere(
        (h) => h.id == selectedHostId,
        orElse: () => hosts.first,
      );
    }

    final currentMetrics =
        currentHost == null ? null : metricsMap[currentHost.id];
    final dockerCount = currentMetrics?.value?.dockerRunning;
    final activeHostId = currentHost?.id;
    final activeTunnelCount = activeHostId == null
        ? 0
        : tunnelStates.values
            .where((t) => t.isRunning && t.hostId == activeHostId)
            .length;

    final hostScopedCommands = commands
        .where(
          (c) =>
              c.hostId == null ||
              currentHost == null ||
              c.hostId == currentHost.id,
        )
        .toList();

    final pinnedCommands =
        hostScopedCommands.where((c) => c.pinned).take(4).toList();

    final kw = _searchQuery.trim().toLowerCase();
    final filteredCommands = hostScopedCommands.where((c) {
      if (_selectedCategory != null && c.category != _selectedCategory) {
        return false;
      }
      if (kw.isNotEmpty) {
        final matchTitle = c.title.toLowerCase().contains(kw);
        final matchCmd = c.command.toLowerCase().contains(kw);
        final matchDesc = c.description.toLowerCase().contains(kw);
        final matchCat = c.category.label.toLowerCase().contains(kw);
        if (!matchTitle && !matchCmd && !matchDesc && !matchCat) {
          return false;
        }
      }
      return true;
    }).toList()
      ..sort((a, b) => (b.pinned ? 1 : 0).compareTo(a.pinned ? 1 : 0));

    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 680;
    final isUltraWide = width >= 1220;

    final workspaceBody = _section == _PrimarySection.settings
        ? SettingsView(
            onExportJson: _exportJsonBundle,
            onImportJson: _importJsonBundle,
          )
        : _section == _PrimarySection.dashboard
            ? FleetDashboardView(
                hosts: hosts,
                onOpenHost: _onHostSelected,
                onOpenTerminal: (h) => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TerminalPage(host: h),
                  ),
                ),
                onEditHost: _editHostAndRefresh,
                onScanHost: _openSshScanner,
                onAddHost: () => showDialog<void>(
                  context: context,
                  builder: (_) => const HostEditorDialog(),
                ),
              )
            : Column(
      children: [
        Expanded(
          child: _workspaceTab == 0
              ? _WorkbenchCommandsScroll(
                  host: currentHost,
                  metrics: currentMetrics,
                  pinnedCommands: pinnedCommands,
                  commands: filteredCommands,
                  paramMemory: paramMemory,
                  selectedCategory: _selectedCategory,
                  dockerCount: dockerCount,
                  activeTunnelCount: activeTunnelCount,
                  searchController: _searchCtrl,
                  searchFocus: _searchFocus,
                  searchQuery: _searchQuery,
                  onSearchChanged: (v) => setState(() => _searchQuery = v),
                  onCategoryChanged: (c) =>
                      setState(() => _selectedCategory = c),
                  onTabChanged: (tab) {
                    setState(() => _workspaceTab = tab);
                    if (currentHost != null) {
                      if (tab == 1 &&
                          ref.read(dockerMapProvider)[currentHost.id] == null) {
                        ref
                            .read(dockerMapProvider.notifier)
                            .refreshHost(currentHost);
                      } else if (tab == 2 &&
                          ref.read(servicesMapProvider)[currentHost.id] ==
                              null) {
                        ref
                            .read(servicesMapProvider.notifier)
                            .refreshHost(currentHost);
                      } else if (tab == 4 &&
                          ref.read(portsMapProvider)[currentHost.id] == null) {
                        ref
                            .read(portsMapProvider.notifier)
                            .refreshHost(currentHost);
                      }
                    }
                  },
                  onRefreshMetrics: currentHost == null
                      ? null
                      : () => ref
                          .read(metricsMapProvider.notifier)
                          .refreshHost(currentHost!),
                  onOpenTerminal: currentHost == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TerminalPage(host: currentHost!),
                            ),
                          ),
                  onEditHost: currentHost == null
                      ? null
                      : () => _editHostAndRefresh(currentHost!),
                  onScanHost: _openSshScanner,
                  onAddHost: () => showDialog<void>(
                    context: context,
                    builder: (_) => const HostEditorDialog(),
                  ),
                  onAddCommand: () => showDialog<void>(
                    context: context,
                    builder: (_) => const CommandEditorDialog(),
                  ),
                  onEditCommand: (cmd) => showDialog<void>(
                    context: context,
                    builder: (_) => CommandEditorDialog(existing: cmd),
                  ),
                  onDeleteCommand: (cmd) =>
                      ref.read(commandsProvider.notifier).deleteCommand(cmd.id),
                  onTogglePin: (cmd) =>
                      ref.read(commandsProvider.notifier).togglePin(cmd.id),
                  onRunCommand: (cmd, {bool forceEditParams = false}) {
                    if (currentHost == null) {
                      _showSnack('请先添加并选择一台 VPS 主机');
                      return;
                    }
                    _triggerCommand(
                      currentHost,
                      cmd,
                      forceEditParams: forceEditParams,
                    );
                  },
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                      child: currentHost == null
                          ? _EmptyHostBanner(
                              onScan: _openSshScanner,
                              onAdd: () => showDialog<void>(
                                context: context,
                                builder: (_) => const HostEditorDialog(),
                              ),
                            )
                          : _OrbHostTelemetryCard(
                              host: currentHost,
                              metrics: currentMetrics,
                              onRefresh: () => ref
                                  .read(metricsMapProvider.notifier)
                                  .refreshHost(currentHost!),
                              onOpenTerminal: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      TerminalPage(host: currentHost!),
                                ),
                              ),
                              onEditHost: () =>
                                  _editHostAndRefresh(currentHost!),
                            ),
                    ),
                    _WorkbenchTabStrip(
                      activeTab: _workspaceTab,
                      dockerCount: dockerCount,
                      activeTunnelCount: activeTunnelCount,
                      onTabChanged: (tab) {
                        setState(() => _workspaceTab = tab);
                        if (currentHost != null) {
                          if (tab == 1 &&
                              ref.read(dockerMapProvider)[currentHost.id] ==
                                  null) {
                            ref
                                .read(dockerMapProvider.notifier)
                                .refreshHost(currentHost);
                          } else if (tab == 2 &&
                              ref.read(servicesMapProvider)[currentHost.id] ==
                                  null) {
                            ref
                                .read(servicesMapProvider.notifier)
                                .refreshHost(currentHost);
                          } else if (tab == 4 &&
                              ref.read(portsMapProvider)[currentHost.id] ==
                                  null) {
                            ref
                                .read(portsMapProvider.notifier)
                                .refreshHost(currentHost);
                          }
                        }
                      },
                      onAddCommand: () => showDialog<void>(
                        context: context,
                        builder: (_) => const CommandEditorDialog(),
                      ),
                    ),
                    Expanded(
                      child: switch (_workspaceTab) {
                        1 => DockerPanel(
                            host: currentHost,
                            onExecuted: (_) => _handlePanelExecuted(width),
                          ),
                        2 => SystemdPanel(
                            host: currentHost,
                            onExecuted: (_) => _handlePanelExecuted(width),
                          ),
                        3 => TunnelsPanel(host: currentHost),
                        4 => PortsPanel(
                            host: currentHost,
                            onJumpToTunnels: () =>
                                setState(() => _workspaceTab = 3),
                          ),
                        5 => SpeedTestPanel(
                            host: currentHost,
                            allHosts: hosts,
                          ),
                        _ => SnapshotPanel(host: currentHost),
                      },
                    ),
                  ],
                ),
        ),
        if (!isMobile && !isUltraWide)
          _BottomConsoleDock(
            isOpen: _bottomConsoleOpen,
            onToggle: () =>
                setState(() => _bottomConsoleOpen = !_bottomConsoleOpen),
          ),
      ],
    );

    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        LogicalKeySet(
          Platform.isMacOS
              ? LogicalKeyboardKey.meta
              : LogicalKeyboardKey.control,
          LogicalKeyboardKey.keyK,
        ): const _FocusSearchIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
            onInvoke: (_) {
              setState(() {
                _section = _PrimarySection.host;
                _workspaceTab = 0;
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _searchFocus.requestFocus();
              });
              return null;
            },
          ),
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            _ThemeWallpaperBackdrop(settings: settings),
            Scaffold(
              backgroundColor: _hasActiveWallpaper(settings)
                  ? Colors.transparent
                  : p.canvas,
              appBar: isMobile
              ? AppBar(
                  title: const Text('Octo'),
                  actions: [
                    TextButton.icon(
                      onPressed: _openSshScanner,
                      icon: const Icon(Icons.radar, size: 16),
                      label: const Text('扫描 SSH'),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, size: 20),
                      onSelected: (v) {
                        if (v == 'export_json') _exportJsonBundle();
                        if (v == 'import_json') _importJsonBundle();
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'export_json',
                          child: Text('备份配置 (JSON)'),
                        ),
                        PopupMenuItem(
                          value: 'import_json',
                          child: Text('恢复配置 (JSON)'),
                        ),
                      ],
                    ),
                  ],
                )
              : null,
          body: isMobile
              ? IndexedStack(
                  index: _mobileTab,
                  children: [
                    workspaceBody,
                    _OrbSidebar(
                      hosts: hosts,
                      selectedId: _section == _PrimarySection.host
                          ? currentHost?.id
                          : null,
                      dashboardSelected: _section == _PrimarySection.dashboard,
                      settingsSelected: _section == _PrimarySection.settings,
                      updateVersionBadge: availableUpdate?.version,
                      metricsMap: metricsMap,
                      embeddedMobile: true,
                      onSelectDashboard: () {
                        setState(() {
                          _section = _PrimarySection.dashboard;
                          _mobileTab = 0;
                        });
                      },
                      onSelectSettings: () {
                        setState(() {
                          _section = _PrimarySection.settings;
                          _mobileTab = 0;
                        });
                      },
                      onSelect: (h) {
                        _onHostSelected(h);
                        setState(() => _mobileTab = 0);
                      },
                      onScan: _openSshScanner,
                      onAdd: () => showDialog<void>(
                        context: context,
                        builder: (_) => const HostEditorDialog(),
                      ),
                      onEdit: _editHostAndRefresh,
                      onDelete: (h) =>
                          ref.read(hostsProvider.notifier).deleteHost(h.id),
                      currentPreset: settings.themePreset,
                      onSelectPreset: (preset) => ref
                          .read(settingsProvider.notifier)
                          .updateSettings((s) => s.copyWith(themePreset: preset)),
                    ),
                    const _LogsConsolePane(),
                  ],
                )
              : Row(
                  children: [
                    // Antigravity-style full-height collapsible sidebar extending cleanly behind traffic lights
                    if (!_sidebarCollapsed) ...[
                      _OrbSidebar(
                        hosts: hosts,
                        selectedId: _section == _PrimarySection.host
                            ? currentHost?.id
                            : null,
                        dashboardSelected:
                            _section == _PrimarySection.dashboard,
                        settingsSelected: _section == _PrimarySection.settings,
                        updateVersionBadge: availableUpdate?.version,
                        metricsMap: metricsMap,
                        onSelectDashboard: () => setState(
                          () => _section = _PrimarySection.dashboard,
                        ),
                        onSelectSettings: () => setState(
                          () => _section = _PrimarySection.settings,
                        ),
                        onSelect: _onHostSelected,
                        onScan: _openSshScanner,
                        onAdd: () => showDialog<void>(
                          context: context,
                          builder: (_) => const HostEditorDialog(),
                        ),
                        onEdit: _editHostAndRefresh,
                        onDelete: (h) =>
                            ref.read(hostsProvider.notifier).deleteHost(h.id),
                        onCollapse: () =>
                            setState(() => _sidebarCollapsed = true),
                        currentPreset: settings.themePreset,
                        onSelectPreset: (preset) => ref
                            .read(settingsProvider.notifier)
                            .updateSettings(
                              (s) => s.copyWith(themePreset: preset),
                            ),
                      ),
                      VerticalDivider(width: 1, color: p.sidebarBorder),
                    ],
                    // Full-height right content pane with minimal 38pt breadcrumb header
                    Expanded(
                      child: Column(
                        children: [
                          _ContentHeaderBar(
                            breadcrumbSection: switch (_section) {
                              _PrimarySection.dashboard => '总览看板',
                              _PrimarySection.settings => '设置',
                              _PrimarySection.host =>
                                currentHost?.name ?? '工作台',
                            },
                            sidebarCollapsed: _sidebarCollapsed,
                            onExpandSidebar: _sidebarCollapsed
                                ? () =>
                                    setState(() => _sidebarCollapsed = false)
                                : null,
                            updateVersion: (availableUpdate != null &&
                                    _dismissedPillVersion !=
                                        availableUpdate.version)
                                ? availableUpdate.version
                                : null,
                            onTapUpdate: _openAvailableUpdateDialog,
                            onDismissUpdate: availableUpdate == null
                                ? null
                                : () => setState(
                                      () => _dismissedPillVersion =
                                          availableUpdate.version,
                                    ),
                            onScan: _openSshScanner,
                            onOpenTerminal: (_section == _PrimarySection.host &&
                                    currentHost != null)
                                ? () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            TerminalPage(host: currentHost!),
                                      ),
                                    )
                                : null,
                            onToggleConsole: !isUltraWide
                                ? () => setState(
                                      () => _bottomConsoleOpen =
                                          !_bottomConsoleOpen,
                                    )
                                : null,
                            consoleOpen: _bottomConsoleOpen,
                          ),
                          Expanded(child: workspaceBody),
                        ],
                      ),
                    ),
                    if (isUltraWide) ...[
                      VerticalDivider(width: 1, color: p.border),
                      const SizedBox(
                        width: 370,
                        child: _LogsConsolePane(),
                      ),
                    ],
                  ],
                ),
          bottomNavigationBar: isMobile
              ? Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: NavigationBar(
                    height: 58,
                    backgroundColor: p.surface,
                    indicatorColor: p.accentSoft,
                    selectedIndex: _mobileTab,
                    onDestinationSelected: (i) =>
                        setState(() => _mobileTab = i),
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.bolt_outlined, size: 20),
                        selectedIcon: Icon(Icons.bolt, size: 20),
                        label: '工作台',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.dns_outlined, size: 20),
                        selectedIcon: Icon(Icons.dns, size: 20),
                        label: '主机',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.terminal, size: 20),
                        selectedIcon: Icon(Icons.terminal, size: 20),
                        label: '日志',
                      ),
                    ],
                  ),
                )
              : null,
            ),
          ],
        ),
      ),
    );
  }

  bool _hasActiveWallpaper(AppSettings settings) {
    return settings.customBackgroundPath != null &&
        settings.customBackgroundPath!.isNotEmpty;
  }
}

class _ThemeWallpaperBackdrop extends StatelessWidget {
  const _ThemeWallpaperBackdrop({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final customPath = settings.customBackgroundPath;
    final hasCustom = customPath != null &&
        customPath.isNotEmpty &&
        File(customPath).existsSync();

    if (!hasCustom) {
      return const SizedBox.shrink();
    }

    final isLight = Theme.of(context).brightness == Brightness.light;
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: Image.file(
              File(customPath),
              key: ValueKey('file:$customPath'),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
            ),
          ),
          // Soft atmospheric scrim: milky frost in Light workspaces, obsidian in Dark.
          Container(
            color: (isLight ? const Color(0xFFF5F7FB) : const Color(0xFF0D1117))
                .withValues(
              alpha: isLight
                  ? (settings.backgroundScrim * 0.95).clamp(0.18, 0.72)
                  : (settings.backgroundScrim * 0.80).clamp(0.10, 0.65),
            ),
          ),
        ],
      ),
    );
  }
}

class _ContentHeaderBar extends StatelessWidget {
  const _ContentHeaderBar({
    required this.breadcrumbSection,
    required this.onScan,
    required this.onOpenTerminal,
    required this.onToggleConsole,
    required this.consoleOpen,
    this.sidebarCollapsed = false,
    this.onExpandSidebar,
    this.updateVersion,
    this.onTapUpdate,
    this.onDismissUpdate,
  });

  final String breadcrumbSection;
  final VoidCallback onScan;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onToggleConsole;
  final bool consoleOpen;
  final bool sidebarCollapsed;
  final VoidCallback? onExpandSidebar;
  final String? updateVersion;
  final VoidCallback? onTapUpdate;
  final VoidCallback? onDismissUpdate;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    final bar = Container(
      height: 40,
      padding: EdgeInsets.fromLTRB(
        sidebarCollapsed && Platform.isMacOS ? 78 : 18,
        0,
        16,
        0,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          if (sidebarCollapsed && onExpandSidebar != null) ...[
            IconButton(
              tooltip: '展开侧边栏',
              onPressed: onExpandSidebar,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(
                Icons.view_sidebar_outlined,
                size: 16,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: 18,
              height: 18,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            'Octo',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '/',
              style: TextStyle(fontSize: 13, color: p.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              breadcrumbSection,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: p.textSecondary,
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: updateVersion == null
                ? const SizedBox.shrink()
                : Padding(
                    key: ValueKey(updateVersion),
                    padding: const EdgeInsets.only(right: 6),
                    child: Tooltip(
                      message: '发现新版本 v$updateVersion，点击查看更新',
                      child: Container(
                        height: 23,
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: onTapUpdate,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 0, 5, 0),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 5.5,
                                      height: 5.5,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: p.accent,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '新版本 v$updateVersion',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: p.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (onDismissUpdate != null)
                              InkWell(
                                onTap: onDismissUpdate,
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(12),
                                ),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(2, 0, 6, 0),
                                  child: Icon(
                                    Icons.close,
                                    size: 11.5,
                                    color: p.accent.withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          IconButton(
            tooltip: '扫描 SSH 主机',
            onPressed: onScan,
            visualDensity: VisualDensity.compact,
            icon: Icon(p.icons.scan, size: 16, color: p.textSecondary),
          ),
          if (onOpenTerminal != null)
            IconButton(
              tooltip: '打开终端',
              onPressed: onOpenTerminal,
              visualDensity: VisualDensity.compact,
              icon: Icon(p.icons.terminal, size: 16, color: p.textSecondary),
            ),
          if (onToggleConsole != null)
            IconButton(
              tooltip: consoleOpen ? '收起控制台' : '展开输出控制台',
              onPressed: onToggleConsole,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                p.icons.console,
                size: 16,
                color: consoleOpen ? p.accent : p.textSecondary,
              ),
            ),
        ],
      ),
    );
    if (!p.hasGlassWallpaper) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: bar,
      ),
    );
  }
}

class _OrbSidebar extends StatelessWidget {
  const _OrbSidebar({
    required this.hosts,
    required this.selectedId,
    required this.dashboardSelected,
    required this.settingsSelected,
    required this.metricsMap,
    required this.onSelectDashboard,
    required this.onSelectSettings,
    required this.onSelect,
    required this.onScan,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.currentPreset,
    required this.onSelectPreset,
    this.updateVersionBadge,
    this.embeddedMobile = false,
    this.onCollapse,
  });

  final List<VpsHost> hosts;
  final String? selectedId;
  final bool dashboardSelected;
  final bool settingsSelected;
  final String? updateVersionBadge;
  final Map<String, AsyncValue<ServerMetrics>> metricsMap;
  final VoidCallback onSelectDashboard;
  final VoidCallback onSelectSettings;
  final void Function(VpsHost) onSelect;
  final VoidCallback onScan;
  final VoidCallback onAdd;
  final void Function(VpsHost) onEdit;
  final void Function(VpsHost) onDelete;
  final AppThemePreset currentPreset;
  final ValueChanged<AppThemePreset> onSelectPreset;
  final bool embeddedMobile;
  final VoidCallback? onCollapse;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final darkSb = p.isDarkSidebar;

    return Container(
      width: embeddedMobile ? double.infinity : 228,
      color: embeddedMobile ? p.canvas : p.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!embeddedMobile)
            SizedBox(
              height: Platform.isMacOS ? 38 : 34,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    const Spacer(),
                    if (onCollapse != null)
                      IconButton(
                        tooltip: '收起侧边栏',
                        onPressed: onCollapse,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        icon: Icon(
                          Icons.view_sidebar_outlined,
                          size: 15.5,
                          color: p.sidebarMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          // Brand Identity Row
          Padding(
            padding: EdgeInsets.fromLTRB(14, embeddedMobile ? 12 : 2, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: p.sidebarBorder),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 26,
                      height: 26,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  'Octo',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: p.sidebarText,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: darkSb
                        ? p.secondaryAccent.withValues(alpha: 0.22)
                        : const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: darkSb
                          ? p.secondaryAccent.withValues(alpha: 0.40)
                          : const Color(0xFFC7D2FE),
                    ),
                  ),
                  child: Text(
                    'v${UpdateService.currentVersion}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: darkSb
                          ? const Color(0xFFA5B4FC)
                          : p.secondaryAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Primary Dashboard nav item
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            child: Material(
              color: dashboardSelected ? p.sidebarSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: onSelectDashboard,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: dashboardSelected
                          ? p.sidebarBorder
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        p.icons.dashboard,
                        size: 16,
                        color: dashboardSelected ? p.accent : p.sidebarMuted,
                      ),
                      const SizedBox(width: 9),
                      Text(
                        '总览看板',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: dashboardSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: dashboardSelected
                              ? p.sidebarText
                              : p.sidebarMuted,
                        ),
                      ),
                      if (dashboardSelected) ...[
                        const Spacer(),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            child: Row(
              children: [
                Text(
                  '节点列表 (${hosts.length})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: p.sidebarMuted,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onAdd,
                  style: TextButton.styleFrom(
                    foregroundColor: darkSb
                        ? const Color(0xFF60A5FA)
                        : p.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 26),
                  ),
                  child: const Text('+ 添加', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          Expanded(
            child: hosts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '暂无主机',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.sidebarMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: onScan,
                            icon: Icon(p.icons.scan, size: 15),
                            label: const Text('扫描 SSH'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: hosts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (ctx, i) {
                      final h = hosts[i];
                      final selected = h.id == selectedId;
                      final m = metricsMap[h.id];
                      final latencyMs = m?.value?.latencyMs;
                      final dotColor = m == null
                          ? p.sidebarMuted
                          : m.isLoading
                              ? p.warning
                              : m.hasError
                                  ? p.danger
                                  : p.success;
                      return Material(
                        color: selected ? p.sidebarSurface : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => onSelect(h),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: selected
                                    ? p.sidebarBorder
                                    : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: dotColor,
                                    boxShadow: [
                                      BoxShadow(
                                        color: dotColor.withValues(alpha: 0.28),
                                        blurRadius: 0,
                                        spreadRadius: 2.5,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        h.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: p.sidebarText,
                                        ),
                                      ),
                                      Text(
                                        h.host,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 10.5,
                                          color: p.sidebarMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (latencyMs != null)
                                  Container(
                                    margin: const EdgeInsets.only(left: 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5.5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.sidebarSurfaceSubtle,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      '${latencyMs}ms',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: p.sidebarMuted,
                                      ),
                                    ),
                                  ),
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    tooltip: '更多操作',
                                    offset: const Offset(0, 26),
                                    icon: Icon(
                                      Icons.more_horiz,
                                      size: 15,
                                      color: p.sidebarMuted,
                                    ),
                                    onSelected: (v) {
                                      if (v == 'edit') onEdit(h);
                                      if (v == 'delete') onDelete(h);
                                    },
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'edit',
                                        height: 32,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.tune,
                                              size: 14.5,
                                              color: p.textSecondary,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '编辑 / 测试连接',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuDivider(height: 6),
                                      PopupMenuItem(
                                        value: 'delete',
                                        height: 32,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.delete_outline,
                                              size: 14.5,
                                              color: p.danger,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '删除主机',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: p.danger,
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
                          ),
                        ),
                      );
                    },
                  ),
          ),
          // 3-Theme Quick Switcher Strip
          Divider(height: 1, color: p.sidebarBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 6),
            child: Row(
              children: [
                for (final preset in AppThemePreset.values) ...[
                  Expanded(
                    child: _SidebarThemeChip(
                      preset: preset,
                      selected: currentPreset == preset,
                      onTap: () => onSelectPreset(preset),
                    ),
                  ),
                  if (preset != AppThemePreset.values.last)
                    const SizedBox(width: 5),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
            child: Material(
              color: settingsSelected ? p.sidebarSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: onSelectSettings,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: settingsSelected
                          ? p.sidebarBorder
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        p.icons.settings,
                        size: 16,
                        color: settingsSelected ? p.accent : p.sidebarMuted,
                      ),
                      const SizedBox(width: 9),
                      Text(
                        '设置',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: settingsSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: settingsSelected
                              ? p.sidebarText
                              : p.sidebarMuted,
                        ),
                      ),
                      if (updateVersionBadge != null) ...[
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: p.accentSoft,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: p.accent,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'v$updateVersionBadge',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: p.accent,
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
          ),
        ],
      ),
    );
  }
}

class _SidebarThemeChip extends StatelessWidget {
  const _SidebarThemeChip({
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
    final bg = switch (preset) {
      AppThemePreset.glacierLight => const Color(0xFFFFFFFF),
      AppThemePreset.midnightSplit => const Color(0xFF1E293B),
      AppThemePreset.deepSpaceDark => const Color(0xFF0D1117),
    };
    final fg = switch (preset) {
      AppThemePreset.glacierLight =>
        selected ? const Color(0xFF2563EB) : const Color(0xFF334155),
      AppThemePreset.midnightSplit => const Color(0xFFE2E8F0),
      AppThemePreset.deepSpaceDark => const Color(0xFF60A5FA),
    };
    final borderColor = selected
        ? p.accent
        : (preset == AppThemePreset.glacierLight
            ? const Color(0xFFD5DEEC)
            : const Color(0xFF2B3648));

    return Tooltip(
      message: preset.tagline,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: borderColor,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Text(
            preset.shortLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkbenchCommandsScroll extends ConsumerWidget {
  const _WorkbenchCommandsScroll({
    required this.host,
    required this.metrics,
    required this.pinnedCommands,
    required this.commands,
    required this.paramMemory,
    required this.selectedCategory,
    required this.dockerCount,
    required this.activeTunnelCount,
    required this.searchController,
    required this.searchFocus,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onCategoryChanged,
    required this.onTabChanged,
    required this.onRefreshMetrics,
    required this.onOpenTerminal,
    required this.onEditHost,
    required this.onScanHost,
    required this.onAddHost,
    required this.onAddCommand,
    required this.onEditCommand,
    required this.onDeleteCommand,
    required this.onTogglePin,
    required this.onRunCommand,
  });

  final VpsHost? host;
  final AsyncValue<ServerMetrics>? metrics;
  final List<QuickCommand> pinnedCommands;
  final List<QuickCommand> commands;
  final Map<String, Map<String, String>> paramMemory;
  final CommandCategory? selectedCategory;
  final int? dockerCount;
  final int activeTunnelCount;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final void Function(CommandCategory?) onCategoryChanged;
  final void Function(int) onTabChanged;
  final VoidCallback? onRefreshMetrics;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onEditHost;
  final VoidCallback onScanHost;
  final VoidCallback onAddHost;
  final VoidCallback onAddCommand;
  final void Function(QuickCommand) onEditCommand;
  final void Function(QuickCommand) onDeleteCommand;
  final void Function(QuickCommand) onTogglePin;
  final void Function(QuickCommand, {bool forceEditParams}) onRunCommand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final logs = ref.watch(executionLogsProvider);

    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        // 1. Compact Host Telemetry Card
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: host == null
              ? _EmptyHostBanner(onScan: onScanHost, onAdd: onAddHost)
              : _OrbHostTelemetryCard(
                  host: host!,
                  metrics: metrics,
                  onRefresh: onRefreshMetrics!,
                  onOpenTerminal: onOpenTerminal!,
                  onEditHost: onEditHost!,
                ),
        ),

        // 2. Plan A Signature: Pinned High-Frequency One-Click Action Strip
        if (pinnedCommands.isNotEmpty && searchQuery.trim().isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '高频一键操作',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final cols = constraints.maxWidth >= 760
                        ? pinnedCommands.length.clamp(2, 4)
                        : constraints.maxWidth >= 460
                            ? 2
                            : 1;
                    const gap = 10.0;
                    final tileWidth =
                        (constraints.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final cmd in pinnedCommands)
                          SizedBox(
                            width: tileWidth,
                            child: _PinnedActionTile(
                              command: cmd,
                              latestLog: logs
                                  .where(
                                    (l) =>
                                        l.commandId == cmd.id &&
                                        (host == null || l.hostId == host!.id),
                                  )
                                  .firstOrNull,
                              onRun: () => onRunCommand(cmd),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),

        // 3. Tab Strip + Category Pills + Structured Command List
        _WorkbenchTabStrip(
          activeTab: 0,
          dockerCount: dockerCount,
          activeTunnelCount: activeTunnelCount,
          onTabChanged: onTabChanged,
          onAddCommand: onAddCommand,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _CategoryPill(
                        label: '全部',
                        selected: selectedCategory == null,
                        onTap: () => onCategoryChanged(null),
                      ),
                      const SizedBox(width: 6),
                      for (final cat in CommandCategory.values) ...[
                        _CategoryPill(
                          label: cat.label,
                          selected: selectedCategory == cat,
                          onTap: () => onCategoryChanged(cat),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 176,
                height: 28,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: p.border),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.search, size: 13.5, color: p.textMuted),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Transform.translate(
                        offset: const Offset(0, -1.5),
                        child: TextField(
                          controller: searchController,
                          focusNode: searchFocus,
                          onChanged: onSearchChanged,
                          maxLines: 1,
                          textAlignVertical: TextAlignVertical.center,
                          style: TextStyle(
                            fontSize: 12,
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
                            hintText:
                                '搜索指令 ${Platform.isMacOS ? "⌘K" : "Ctrl+K"}',
                            hintStyle: TextStyle(
                              fontSize: 11.5,
                              height: 1.0,
                              color: p.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (searchQuery.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          searchController.clear();
                          onSearchChanged('');
                        },
                        child: Icon(Icons.close, size: 13, color: p.textMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
          child: commands.isEmpty
              ? Container(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    searchQuery.isNotEmpty
                        ? '没有匹配「$searchQuery」的指令'
                        : '当前分类下还没有快捷指令',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < commands.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: p.border),
                        _buildRow(commands[i], logs),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildRow(QuickCommand cmd, List<ExecutionLogEntry> logs) {
    final saved = host == null
        ? const <String, String>{}
        : (paramMemory[ParamMemoryNotifier.keyOf(host!.id, cmd.id)] ??
            const <String, String>{});
    final vars = cmd.extractVariables();
    final resolved = {
      for (final v in vars) v.name: saved[v.name] ?? v.defaultValue,
    };
    final previewCmd = cmd.render(resolved);
    final canOneClick = !cmd.confirmBeforeRun &&
        vars.every((v) => (resolved[v.name] ?? '').trim().isNotEmpty);
    final latestLog = logs
        .where(
          (l) => l.commandId == cmd.id && (host == null || l.hostId == host!.id),
        )
        .firstOrNull;

    return _CommandActionRow(
      command: cmd,
      previewCommand: previewCmd,
      hasVars: vars.isNotEmpty,
      canOneClick: canOneClick,
      latestLog: latestLog,
      onRun: () => onRunCommand(cmd),
      onEditParams: () => onRunCommand(cmd, forceEditParams: true),
      onEdit: () => onEditCommand(cmd),
      onDelete: () => onDeleteCommand(cmd),
      onTogglePin: () => onTogglePin(cmd),
    );
  }
}

class _PinnedActionTile extends StatelessWidget {
  const _PinnedActionTile({
    required this.command,
    required this.latestLog,
    required this.onRun,
  });

  final QuickCommand command;
  final ExecutionLogEntry? latestLog;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isRunning = latestLog?.isRunning == true;
    final lastOk = latestLog != null && !isRunning && latestLog!.exitCode == 0;
    final subtitle = isRunning
        ? '正在执行...'
        : lastOk
            ? '上次执行成功'
            : command.description.isNotEmpty
                ? command.description
                : command.category.label;

    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onRun,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: isRunning ? p.accent : p.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      command.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: lastOk
                            ? p.success
                            : isRunning
                                ? p.accent
                                : p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: lastOk
                      ? p.success.withValues(alpha: 0.12)
                      : p.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: isRunning
                    ? Padding(
                        padding: const EdgeInsets.all(7),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.accent,
                        ),
                      )
                    : Icon(
                        Icons.play_arrow_rounded,
                        size: 18,
                        color: lastOk ? p.success : p.accent,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkbenchTabStrip extends StatelessWidget {
  const _WorkbenchTabStrip({
    required this.activeTab,
    required this.dockerCount,
    required this.activeTunnelCount,
    required this.onTabChanged,
    required this.onAddCommand,
  });

  final int activeTab;
  final int? dockerCount;
  final int activeTunnelCount;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onAddCommand;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _UnderlineTab(
                    icon: p.icons.tabCommands,
                    label: '全部指令',
                    selected: activeTab == 0,
                    onTap: () => onTabChanged(0),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabDocker,
                    label:
                        dockerCount != null ? 'Docker ($dockerCount)' : 'Docker',
                    selected: activeTab == 1,
                    onTap: () => onTabChanged(1),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabServices,
                    label: '代理与服务',
                    selected: activeTab == 2,
                    onTap: () => onTabChanged(2),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabTunnels,
                    label: activeTunnelCount > 0
                        ? '端口转发 ($activeTunnelCount)'
                        : '端口转发',
                    selected: activeTab == 3,
                    onTap: () => onTabChanged(3),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabPorts,
                    label: '端口占用',
                    selected: activeTab == 4,
                    onTap: () => onTabChanged(4),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabSpeed,
                    label: '网络测速',
                    selected: activeTab == 5,
                    onTap: () => onTabChanged(5),
                  ),
                  const SizedBox(width: 16),
                  _UnderlineTab(
                    icon: p.icons.tabSnapshot,
                    label: '快照对比',
                    selected: activeTab == 6,
                    onTap: () => onTabChanged(6),
                  ),
                ],
              ),
            ),
          ),
          if (activeTab == 0)
            Padding(
              padding: const EdgeInsets.only(left: 10, bottom: 6),
              child: FilledButton.icon(
                onPressed: onAddCommand,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.add, size: 14),
                label: const Text('新建指令', style: TextStyle(fontSize: 12)),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyHostBanner extends StatelessWidget {
  const _EmptyHostBanner({
    required this.onScan,
    required this.onAdd,
  });

  final VoidCallback onScan;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(Icons.dns_outlined, color: p.textMuted, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '尚未添加 VPS 主机',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '一键扫描本机 ~/.ssh/config 或局域网设备，或手动粘贴 ssh 命令添加',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: onScan,
            icon: const Icon(Icons.radar, size: 15),
            label: const Text('扫描 SSH'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onAdd,
            child: const Text('手动添加'),
          ),
        ],
      ),
    );
  }
}

class _OrbHostTelemetryCard extends ConsumerStatefulWidget {
  const _OrbHostTelemetryCard({
    required this.host,
    required this.metrics,
    required this.onRefresh,
    required this.onOpenTerminal,
    required this.onEditHost,
  });

  final VpsHost host;
  final AsyncValue<ServerMetrics>? metrics;
  final VoidCallback onRefresh;
  final VoidCallback onOpenTerminal;
  final VoidCallback onEditHost;

  @override
  ConsumerState<_OrbHostTelemetryCard> createState() =>
      _OrbHostTelemetryCardState();
}

class _OrbHostTelemetryCardState
    extends ConsumerState<_OrbHostTelemetryCard> {
  bool _expanded = false;

  String _formatMb(int mb) {
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)}G';
    }
    return '${mb}M';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final metrics = widget.metrics;
    final host = widget.host;
    final refreshing = ref.watch(metricsRefreshingProvider).contains(host.id);
    final statusColor = metrics == null
        ? p.textMuted
        : metrics.isLoading
            ? p.warning
            : metrics.hasError
                ? p.danger
                : p.success;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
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
                const SizedBox(width: 8),
                Text(
                  host.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    metrics?.value != null
                        ? '${host.addressLabel}  ·  ${metrics!.value!.cpuCores}C ${metrics.value!.arch}'
                        : host.addressLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: p.textMuted,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                  ),
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 15,
                  ),
                  label: Text(
                    _expanded ? '收起' : '详情',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: widget.onOpenTerminal,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('终端', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: widget.onRefresh,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 27),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('刷新', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          if (refreshing) const LinearProgressIndicator(minHeight: 2),
          if (metrics == null || metrics.isLoading)
            const LinearProgressIndicator(minHeight: 2)
          else
            metrics.when(
              loading: () => const LinearProgressIndicator(minHeight: 2),
              error: (e, _) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 15, color: p.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '连接失败：$e',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.danger),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: widget.onEditHost,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 27),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.tune, size: 13.5),
                      label: const Text(
                        '修改配置',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              data: (m) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final useFourCols = constraints.maxWidth >= 740;
                        final cols = useFourCols ? 4 : 2;
                        const gap = 14.0;
                        final cellWidth =
                            (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: cellWidth,
                              child: _TelemetryCell(
                                label: 'CPU (${m.cpuCores}核)',
                                value:
                                    '${(m.cpuPercent * 100).toStringAsFixed(0)}%',
                                subLabel: '负载 ${m.loadAvg}',
                                progress: m.cpuPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: _TelemetryCell(
                                label: '内存',
                                value:
                                    '${_formatMb(m.memUsedMb)} / ${_formatMb(m.memTotalMb)}',
                                subLabel:
                                    '${(m.memPercent * 100).toStringAsFixed(0)}% 已用',
                                progress: m.memPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: _TelemetryCell(
                                label: '磁盘 (/)',
                                value: '${m.diskUsedLabel} / ${m.diskTotalLabel}',
                                subLabel:
                                    '${(m.diskPercent * 100).toStringAsFixed(0)}% 已用',
                                progress: m.diskPercent,
                              ),
                            ),
                            SizedBox(
                              width: cellWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'Docker · 延迟',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.textMuted,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        '${m.dockerRunning}/${m.dockerTotal} · ${m.latencyMs}ms',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                          color: m.dockerRunning > 0
                                              ? p.success
                                              : p.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '↓ ${ServerMetrics.formatBytes(m.rxBytes)}   ↑ ${ServerMetrics.formatBytes(m.txBytes)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (_expanded) ...[
                    Divider(height: 1, color: p.border),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle.withValues(alpha: 0.65),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(11),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 20,
                            runSpacing: 8,
                            children: [
                              _DetailKv(label: '系统', value: m.osName),
                              _DetailKv(
                                label: '内核',
                                value: '${m.kernel} (${m.arch})',
                              ),
                              _DetailKv(label: '运行时间', value: m.uptime),
                              _DetailKv(
                                label: 'Swap',
                                value: m.swapTotalMb > 0
                                    ? '${_formatMb(m.swapUsedMb)} / ${_formatMb(m.swapTotalMb)}'
                                    : '未启用',
                              ),
                              _DetailKv(
                                label: 'TCP 连接',
                                value: '${m.tcpEstablished} 个',
                              ),
                              _DetailKv(
                                label: '进程数',
                                value: '${m.processCount}',
                              ),
                            ],
                          ),
                          if (m.topProcesses.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              '资源占用 Top 3 进程',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final proc in m.topProcesses)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.surface,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: Text(
                                      proc,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DetailKv extends StatelessWidget {
  const _DetailKv({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label：',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  const _TelemetryCell({
    required this.label,
    required this.value,
    required this.subLabel,
    required this.progress,
  });

  final String label;
  final String value;
  final String subLabel;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final barColor = progress > 0.85
        ? p.danger
        : progress > 0.65
            ? p.warning
            : p.accent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress.clamp(0.0, 1.0),
            minHeight: 4.5,
            backgroundColor: p.surfaceSubtle,
            color: barColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: p.textMuted,
          ),
        ),
      ],
    );
  }
}

class _UnderlineTab extends StatelessWidget {
  const _UnderlineTab({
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: selected ? p.accent : p.textMuted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? p.accent : p.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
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
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: 0.35) : p.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accent : p.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _CommandActionRow extends StatelessWidget {
  const _CommandActionRow({
    required this.command,
    required this.previewCommand,
    required this.hasVars,
    required this.canOneClick,
    required this.latestLog,
    required this.onRun,
    required this.onEditParams,
    required this.onEdit,
    required this.onDelete,
    required this.onTogglePin,
  });

  final QuickCommand command;
  final String previewCommand;
  final bool hasVars;
  final bool canOneClick;
  final ExecutionLogEntry? latestLog;
  final VoidCallback onRun;
  final VoidCallback onEditParams;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final badgeText = command.outputMode == CommandOutputMode.badge &&
            latestLog != null &&
            latestLog!.output.isNotEmpty
        ? latestLog!.output.split('\n').first.trim()
        : null;

    return InkWell(
      onTap: onRun,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (command.pinned) ...[
                        Icon(Icons.push_pin, size: 12, color: p.accent),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          command.title,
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
                          command.category.label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: (latestLog?.exitCode == 0
                                    ? p.success
                                    : p.danger)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: latestLog?.exitCode == 0
                                  ? p.success
                                  : p.danger,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Tooltip(
                    message: previewCommand,
                    waitDuration: const Duration(milliseconds: 500),
                    child: Text(
                      previewCommand,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasVars) ...[
                  IconButton(
                    tooltip: '修改参数并执行',
                    onPressed: onEditParams,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.tune, size: 16, color: p.textSecondary),
                  ),
                  const SizedBox(width: 2),
                ],
                OutlinedButton(
                  onPressed: onRun,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                  ),
                  child: Text(
                    canOneClick ? '运行' : '执行',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  tooltip: '更多操作',
                  offset: const Offset(0, 26),
                  icon: Icon(Icons.more_vert, size: 16, color: p.textMuted),
                  onSelected: (v) {
                    if (v == 'pin') onTogglePin();
                    if (v == 'edit') onEdit();
                    if (v == 'delete') onDelete();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'pin',
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            command.pinned
                                ? Icons.push_pin_outlined
                                : Icons.push_pin,
                            size: 14.5,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            command.pinned ? '取消高频置顶' : '设为高频置顶',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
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
                            size: 14.5,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '编辑指令',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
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
                          Icon(
                            Icons.delete_outline,
                            size: 14.5,
                            color: p.danger,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '删除',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.danger,
                            ),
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
      ),
    );
  }
}

/// Watches only the execution logs, so streamed command output never rebuilds
/// the whole HomeShell tree.
class _LogsConsolePane extends ConsumerWidget {
  const _LogsConsolePane({this.onClose});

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

class _BottomConsoleDock extends ConsumerWidget {
  const _BottomConsoleDock({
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
        child: _LogsConsolePane(onClose: onToggle),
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

class _RunConfirmDialog extends StatefulWidget {
  const _RunConfirmDialog({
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
  State<_RunConfirmDialog> createState() => _RunConfirmDialogState();
}

class _RunConfirmDialogState extends State<_RunConfirmDialog> {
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
