import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/models/app_settings.dart';
import '../../../core/theme/app_theme.dart';

class ThemeWallpaperBackdrop extends StatelessWidget {
  const ThemeWallpaperBackdrop({super.key, required this.settings});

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

class ContentHeaderBar extends StatelessWidget {
  const ContentHeaderBar({
    super.key,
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
