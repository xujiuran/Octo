import 'package:material_ui/material_ui.dart';

enum AppThemePreset {
  glacierLight(
    label: '冰川白',
    shortLabel: '冰川白',
    tagline: '清爽冰川画布 · 苹果蓝与靛蓝',
  ),
  midnightSplit(
    label: '蓝灰双色',
    shortLabel: '蓝灰双色',
    tagline: '深海蓝灰侧栏 · 冰川白工作区',
  ),
  deepSpaceDark(
    label: '深空暗',
    shortLabel: '深空暗',
    tagline: '深空护眼暗色 · 冰蓝精准高光',
  );

  const AppThemePreset({
    required this.label,
    required this.shortLabel,
    required this.tagline,
  });

  final String label;
  final String shortLabel;
  final String tagline;

  bool get isDarkWorkspace => this == AppThemePreset.deepSpaceDark;
}

/// Unified crisp icon set for Octo.
class ThemeIconPack {
  const ThemeIconPack({
    required this.dashboard,
    required this.host,
    required this.settings,
    required this.scan,
    required this.terminal,
    required this.console,
    required this.tabCommands,
    required this.tabDocker,
    required this.tabServices,
    required this.tabTunnels,
    required this.tabPorts,
    required this.tabSpeed,
    required this.tabSnapshot,
  });

  final IconData dashboard;
  final IconData host;
  final IconData settings;
  final IconData scan;
  final IconData terminal;
  final IconData console;
  final IconData tabCommands;
  final IconData tabDocker;
  final IconData tabServices;
  final IconData tabTunnels;
  final IconData tabPorts;
  final IconData tabSpeed;
  final IconData tabSnapshot;

  static const octo = ThemeIconPack(
    dashboard: Icons.grid_view_rounded,
    host: Icons.dns_outlined,
    settings: Icons.tune_rounded,
    scan: Icons.radar_rounded,
    terminal: Icons.terminal_rounded,
    console: Icons.dock_outlined,
    tabCommands: Icons.bolt_rounded,
    tabDocker: Icons.widgets_outlined,
    tabServices: Icons.shield_outlined,
    tabTunnels: Icons.swap_horiz_rounded,
    tabPorts: Icons.lan_outlined,
    tabSpeed: Icons.speed_rounded,
    tabSnapshot: Icons.camera_alt_outlined,
  );

  static ThemeIconPack forPreset(AppThemePreset preset) => octo;
}

/// Cohesive Glacier White / Midnight Split / Deep Space Dark design tokens for Octo.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.preset,
    this.hasGlassWallpaper = false,
    required this.canvas,
    required this.sidebar,
    required this.sidebarSurface,
    required this.sidebarSurfaceSubtle,
    required this.sidebarText,
    required this.sidebarMuted,
    required this.sidebarBorder,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.secondaryAccent,
    required this.accentSoft,
    required this.ambientTop,
    required this.ambientBottom,
    required this.success,
    required this.warning,
    required this.danger,
    required this.consoleBg,
    required this.consoleHeader,
    required this.consoleBorder,
    required this.consoleText,
  });

  final AppThemePreset preset;
  final bool hasGlassWallpaper;
  final Color canvas;
  final Color sidebar;
  final Color sidebarSurface;
  final Color sidebarSurfaceSubtle;
  final Color sidebarText;
  final Color sidebarMuted;
  final Color sidebarBorder;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color secondaryAccent;
  final Color accentSoft;
  final Color ambientTop;
  final Color ambientBottom;
  final Color success;
  final Color warning;
  final Color danger;
  final Color consoleBg;
  final Color consoleHeader;
  final Color consoleBorder;
  final Color consoleText;

  ThemeIconPack get icons => ThemeIconPack.forPreset(preset);
  bool get isDarkSidebar => sidebar.computeLuminance() < 0.2;
  bool get isDarkWorkspace => preset.isDarkWorkspace;

  /// 1. Glacier White (冰川白): crisp cool-mist sidebar + glacier white workspace.
  static const glacierLight = AppColors(
    preset: AppThemePreset.glacierLight,
    canvas: Color(0xFFF5F7FB),
    sidebar: Color(0xFFEDF1F7),
    sidebarSurface: Color(0xFFFFFFFF),
    sidebarSurfaceSubtle: Color(0xFFE4EAF3),
    sidebarText: Color(0xFF0F172A),
    sidebarMuted: Color(0xFF64748B),
    sidebarBorder: Color(0xFFDCE3EE),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF8FAFC),
    border: Color(0xFFE2E8F0),
    borderStrong: Color(0xFFCBD5E1),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    accent: Color(0xFF2563EB),
    secondaryAccent: Color(0xFF4F46E5),
    accentSoft: Color(0xFFEFF6FF),
    ambientTop: Color(0x002563EB),
    ambientBottom: Color(0x004F46E5),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    consoleBg: Color(0xFF0D1117),
    consoleHeader: Color(0xFF151B23),
    consoleBorder: Color(0xFF252E3D),
    consoleText: Color(0xFFE2E8F0),
  );

  /// 2. Midnight Split (蓝灰双色): deep slate-navy sidebar + glacier white workspace.
  static const midnightSplit = AppColors(
    preset: AppThemePreset.midnightSplit,
    canvas: Color(0xFFF5F7FB),
    sidebar: Color(0xFF111827),
    sidebarSurface: Color(0xFF1E293B),
    sidebarSurfaceSubtle: Color(0xFF192231),
    sidebarText: Color(0xFFF8FAFC),
    sidebarMuted: Color(0xFF94A3B8),
    sidebarBorder: Color(0xFF1F2937),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF8FAFC),
    border: Color(0xFFE2E8F0),
    borderStrong: Color(0xFFCBD5E1),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    accent: Color(0xFF2563EB),
    secondaryAccent: Color(0xFF4F46E5),
    accentSoft: Color(0xFFEFF6FF),
    ambientTop: Color(0x002563EB),
    ambientBottom: Color(0x004F46E5),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    consoleBg: Color(0xFF0D1117),
    consoleHeader: Color(0xFF151B23),
    consoleBorder: Color(0xFF252E3D),
    consoleText: Color(0xFFE2E8F0),
  );

  /// 3. Deep Space Dark (深空暗): deep slate-navy dark shell + crisp blue/indigo highlights.
  static const deepSpaceDark = AppColors(
    preset: AppThemePreset.deepSpaceDark,
    canvas: Color(0xFF0D1117),
    sidebar: Color(0xFF090C11),
    sidebarSurface: Color(0xFF161D27),
    sidebarSurfaceSubtle: Color(0xFF131922),
    sidebarText: Color(0xFFF1F5F9),
    sidebarMuted: Color(0xFF8B98AA),
    sidebarBorder: Color(0xFF1E2633),
    surface: Color(0xFF151B23),
    surfaceSubtle: Color(0xFF1C2430),
    border: Color(0xFF252E3D),
    borderStrong: Color(0xFF334155),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF8B98AA),
    accent: Color(0xFF3B82F6),
    secondaryAccent: Color(0xFF6366F1),
    accentSoft: Color(0xFF172554),
    ambientTop: Color(0x003B82F6),
    ambientBottom: Color(0x006366F1),
    success: Color(0xFF10B981),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
    consoleBg: Color(0xFF080B10),
    consoleHeader: Color(0xFF10151E),
    consoleBorder: Color(0xFF1E2633),
    consoleText: Color(0xFFE2E8F0),
  );

  /// Frosted-glass overlays when a user selects a custom local wallpaper.
  static const glacierLightGlass = AppColors(
    preset: AppThemePreset.glacierLight,
    hasGlassWallpaper: true,
    canvas: Color(0x45F5F7FB),
    sidebar: Color(0x78EDF1F7),
    sidebarSurface: Color(0xCCFFFFFF),
    sidebarSurfaceSubtle: Color(0xAAE4EAF3),
    sidebarText: Color(0xFF0F172A),
    sidebarMuted: Color(0xFF475569),
    sidebarBorder: Color(0x99CBD5E1),
    surface: Color(0xC8FFFFFF),
    surfaceSubtle: Color(0xA6F1F5FA),
    border: Color(0x88CBD5E1),
    borderStrong: Color(0xB394A3B8),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF334155),
    textMuted: Color(0xFF475569),
    accent: Color(0xFF2563EB),
    secondaryAccent: Color(0xFF4F46E5),
    accentSoft: Color(0xCCE8F0FF),
    ambientTop: Color(0x002563EB),
    ambientBottom: Color(0x004F46E5),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    consoleBg: Color(0xE00D1117),
    consoleHeader: Color(0xE8151B23),
    consoleBorder: Color(0xCC252E3D),
    consoleText: Color(0xFFE2E8F0),
  );

  static const midnightSplitGlass = AppColors(
    preset: AppThemePreset.midnightSplit,
    hasGlassWallpaper: true,
    canvas: Color(0x45F5F7FB),
    sidebar: Color(0xDC111827),
    sidebarSurface: Color(0xCC1E293B),
    sidebarSurfaceSubtle: Color(0xB3192231),
    sidebarText: Color(0xFFF8FAFC),
    sidebarMuted: Color(0xFF94A3B8),
    sidebarBorder: Color(0xAA263348),
    surface: Color(0xC8FFFFFF),
    surfaceSubtle: Color(0xA6F1F5FA),
    border: Color(0x88CBD5E1),
    borderStrong: Color(0xB394A3B8),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF334155),
    textMuted: Color(0xFF475569),
    accent: Color(0xFF2563EB),
    secondaryAccent: Color(0xFF4F46E5),
    accentSoft: Color(0xCCE8F0FF),
    ambientTop: Color(0x002563EB),
    ambientBottom: Color(0x004F46E5),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    consoleBg: Color(0xE00D1117),
    consoleHeader: Color(0xE8151B23),
    consoleBorder: Color(0xCC252E3D),
    consoleText: Color(0xFFE2E8F0),
  );

  static const deepSpaceDarkGlass = AppColors(
    preset: AppThemePreset.deepSpaceDark,
    hasGlassWallpaper: true,
    canvas: Color(0x3D0D1117),
    sidebar: Color(0xCC090C11),
    sidebarSurface: Color(0xC4161D27),
    sidebarSurfaceSubtle: Color(0xAA131922),
    sidebarText: Color(0xFFF1F5F9),
    sidebarMuted: Color(0xFF94A3B8),
    sidebarBorder: Color(0x99252E3D),
    surface: Color(0xC0151B23),
    surfaceSubtle: Color(0xA81C2430),
    border: Color(0x88334155),
    borderStrong: Color(0xBB475569),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF94A3B8),
    accent: Color(0xFF3B82F6),
    secondaryAccent: Color(0xFF6366F1),
    accentSoft: Color(0xCC172554),
    ambientTop: Color(0x003B82F6),
    ambientBottom: Color(0x006366F1),
    success: Color(0xFF10B981),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
    consoleBg: Color(0xE0080B10),
    consoleHeader: Color(0xE810151E),
    consoleBorder: Color(0xCC1E2633),
    consoleText: Color(0xFFE2E8F0),
  );

  static AppColors paletteFor(
    AppThemePreset preset, {
    bool hasCustomWallpaper = false,
  }) {
    return switch (preset) {
      AppThemePreset.glacierLight =>
        hasCustomWallpaper ? glacierLightGlass : glacierLight,
      AppThemePreset.midnightSplit =>
        hasCustomWallpaper ? midnightSplitGlass : midnightSplit,
      AppThemePreset.deepSpaceDark =>
        hasCustomWallpaper ? deepSpaceDarkGlass : deepSpaceDark,
    };
  }

  @override
  AppColors copyWith({
    AppThemePreset? preset,
    bool? hasGlassWallpaper,
    Color? canvas,
    Color? sidebar,
    Color? sidebarSurface,
    Color? sidebarSurfaceSubtle,
    Color? sidebarText,
    Color? sidebarMuted,
    Color? sidebarBorder,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? secondaryAccent,
    Color? accentSoft,
    Color? ambientTop,
    Color? ambientBottom,
    Color? success,
    Color? warning,
    Color? danger,
    Color? consoleBg,
    Color? consoleHeader,
    Color? consoleBorder,
    Color? consoleText,
  }) {
    return AppColors(
      preset: preset ?? this.preset,
      hasGlassWallpaper: hasGlassWallpaper ?? this.hasGlassWallpaper,
      canvas: canvas ?? this.canvas,
      sidebar: sidebar ?? this.sidebar,
      sidebarSurface: sidebarSurface ?? this.sidebarSurface,
      sidebarSurfaceSubtle: sidebarSurfaceSubtle ?? this.sidebarSurfaceSubtle,
      sidebarText: sidebarText ?? this.sidebarText,
      sidebarMuted: sidebarMuted ?? this.sidebarMuted,
      sidebarBorder: sidebarBorder ?? this.sidebarBorder,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      secondaryAccent: secondaryAccent ?? this.secondaryAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      ambientTop: ambientTop ?? this.ambientTop,
      ambientBottom: ambientBottom ?? this.ambientBottom,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      consoleBg: consoleBg ?? this.consoleBg,
      consoleHeader: consoleHeader ?? this.consoleHeader,
      consoleBorder: consoleBorder ?? this.consoleBorder,
      consoleText: consoleText ?? this.consoleText,
    );
  }

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      preset: t < 0.5 ? preset : other.preset,
      hasGlassWallpaper: t < 0.5 ? hasGlassWallpaper : other.hasGlassWallpaper,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      sidebarSurface: Color.lerp(sidebarSurface, other.sidebarSurface, t)!,
      sidebarSurfaceSubtle:
          Color.lerp(sidebarSurfaceSubtle, other.sidebarSurfaceSubtle, t)!,
      sidebarText: Color.lerp(sidebarText, other.sidebarText, t)!,
      sidebarMuted: Color.lerp(sidebarMuted, other.sidebarMuted, t)!,
      sidebarBorder: Color.lerp(sidebarBorder, other.sidebarBorder, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      secondaryAccent: Color.lerp(secondaryAccent, other.secondaryAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      ambientTop: Color.lerp(ambientTop, other.ambientTop, t)!,
      ambientBottom: Color.lerp(ambientBottom, other.ambientBottom, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      consoleBg: Color.lerp(consoleBg, other.consoleBg, t)!,
      consoleHeader: Color.lerp(consoleHeader, other.consoleHeader, t)!,
      consoleBorder: Color.lerp(consoleBorder, other.consoleBorder, t)!,
      consoleText: Color.lerp(consoleText, other.consoleText, t)!,
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get palette =>
      Theme.of(this).extension<AppColors>() ?? AppColors.glacierLight;
}

class AppTheme {
  static ThemeData light() => _build(AppColors.glacierLight, Brightness.light);
  static ThemeData dark() => _build(AppColors.deepSpaceDark, Brightness.dark);

  static ThemeData forPreset(
    AppThemePreset preset, {
    bool hasCustomWallpaper = false,
  }) {
    final palette = AppColors.paletteFor(
      preset,
      hasCustomWallpaper: hasCustomWallpaper,
    );
    final brightness =
        preset.isDarkWorkspace ? Brightness.dark : Brightness.light;
    return _build(palette, brightness);
  }

  static ThemeData _build(AppColors c, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
      primary: c.accent,
      secondary: c.secondaryAccent,
      surface: c.surface,
      error: c.danger,
    );
    final onAccent = c.accent.computeLuminance() > 0.55
        ? const Color(0xFF061018)
        : Colors.white;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.canvas,
      extensions: [c],
      dividerTheme: DividerThemeData(
        color: c.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        shape: Border(bottom: BorderSide(color: c.border)),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 32),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textSecondary,
          side: BorderSide(color: c.borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          minimumSize: const Size(0, 32),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 30),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          textStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceSubtle,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface.withValues(alpha: 0.98),
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: 0.14),
        menuPadding: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: c.border),
        ),
        textStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface.withValues(alpha: 0.98),
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.border),
        ),
      ),
    );
  }
}
