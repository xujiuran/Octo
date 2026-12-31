import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
import 'widgets/console_dock.dart';
import 'widgets/content_header.dart';
import 'widgets/host_telemetry_card.dart';
import 'widgets/sidebar.dart';
import 'widgets/workbench_commands.dart';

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
        builder: (_) => RunConfirmDialog(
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
                onRunQuickCommand: (h, cmd) {
                  _onHostSelected(h);
                  setState(() => _bottomConsoleOpen = true);
                  _triggerCommand(h, cmd);
                },
                onOpenTunnels: (h) {
                  _onHostSelected(h);
                  setState(() => _workspaceTab = 3);
                },
              )
            : Column(
      children: [
        Expanded(
          child: _workspaceTab == 0
              ? WorkbenchCommandsScroll(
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
                          ? EmptyHostBanner(
                              onScan: _openSshScanner,
                              onAdd: () => showDialog<void>(
                                context: context,
                                builder: (_) => const HostEditorDialog(),
                              ),
                            )
                          : OrbHostTelemetryCard(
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
                    WorkbenchTabStrip(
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
          BottomConsoleDock(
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
            ThemeWallpaperBackdrop(settings: settings),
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
                    OrbSidebar(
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
                    const LogsConsolePane(),
                  ],
                )
              : Row(
                  children: [
                    // Antigravity-style full-height collapsible sidebar extending cleanly behind traffic lights
                    if (!_sidebarCollapsed) ...[
                      OrbSidebar(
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
                          ContentHeaderBar(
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
                            onToggleConsole: () => setState(
                              () => _bottomConsoleOpen = !_bottomConsoleOpen,
                            ),
                            consoleOpen: _bottomConsoleOpen,
                          ),
                          Expanded(child: workspaceBody),
                        ],
                      ),
                    ),
                    if (isUltraWide && _bottomConsoleOpen) ...[
                      VerticalDivider(width: 1, color: p.border),
                      const SizedBox(
                        width: 370,
                        child: LogsConsolePane(),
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
