import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/quick_command.dart';
import '../../../core/models/server_metrics.dart';
import '../../../core/models/vps_host.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import 'host_telemetry_card.dart';

class WorkbenchCommandsScroll extends ConsumerWidget {
  const WorkbenchCommandsScroll({
    super.key,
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
              ? EmptyHostBanner(onScan: onScanHost, onAdd: onAddHost)
              : OrbHostTelemetryCard(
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
                            child: PinnedActionTile(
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
        WorkbenchTabStrip(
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
                      CategoryPill(
                        label: '全部',
                        selected: selectedCategory == null,
                        onTap: () => onCategoryChanged(null),
                      ),
                      const SizedBox(width: 6),
                      for (final cat in CommandCategory.values) ...[
                        CategoryPill(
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

    return CommandActionRow(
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

class PinnedActionTile extends StatelessWidget {
  const PinnedActionTile({
    super.key,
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

class WorkbenchTabStrip extends StatelessWidget {
  const WorkbenchTabStrip({
    super.key,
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
                  UnderlineTab(
                    icon: p.icons.tabCommands,
                    label: '全部指令',
                    selected: activeTab == 0,
                    onTap: () => onTabChanged(0),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
                    icon: p.icons.tabDocker,
                    label:
                        dockerCount != null ? 'Docker ($dockerCount)' : 'Docker',
                    selected: activeTab == 1,
                    onTap: () => onTabChanged(1),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
                    icon: p.icons.tabServices,
                    label: '代理与服务',
                    selected: activeTab == 2,
                    onTap: () => onTabChanged(2),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
                    icon: p.icons.tabTunnels,
                    label: activeTunnelCount > 0
                        ? '端口转发 ($activeTunnelCount)'
                        : '端口转发',
                    selected: activeTab == 3,
                    onTap: () => onTabChanged(3),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
                    icon: p.icons.tabPorts,
                    label: '端口占用',
                    selected: activeTab == 4,
                    onTap: () => onTabChanged(4),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
                    icon: p.icons.tabSpeed,
                    label: '网络测速',
                    selected: activeTab == 5,
                    onTap: () => onTabChanged(5),
                  ),
                  const SizedBox(width: 16),
                  UnderlineTab(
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

class EmptyHostBanner extends StatelessWidget {
  const EmptyHostBanner({
    super.key,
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

class UnderlineTab extends StatelessWidget {
  const UnderlineTab({
    super.key,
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

class CategoryPill extends StatelessWidget {
  const CategoryPill({
    super.key,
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

class CommandActionRow extends StatelessWidget {
  const CommandActionRow({
    super.key,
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
