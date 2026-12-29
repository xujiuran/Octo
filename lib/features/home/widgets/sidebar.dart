import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/server_metrics.dart';
import '../../../core/models/vps_host.dart';
import '../../../core/services/update_service.dart';
import '../../../core/theme/app_theme.dart';

class OrbSidebar extends StatelessWidget {
  const OrbSidebar({
    super.key,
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
                    child: SidebarThemeChip(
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

class SidebarThemeChip extends StatelessWidget {
  const SidebarThemeChip({
    super.key,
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
