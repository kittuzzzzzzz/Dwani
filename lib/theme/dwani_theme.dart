import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

enum DwaniThemeMode {
  cyberPulse('Cyber Pulse', 'Obsidian cyber HUD with electric cyan & neon magenta glow'),
  dark('Dark Glassmorphism', 'Aurora midnight glass with cyan & violet glow'),
  midnightViolet('Midnight Violet', 'Deep indigo & neon magenta glassmorphism'),
  emeraldGlass('Emerald Aurora', 'Oceanic teal & emerald aurora glass'),
  crimsonGlass('Crimson Velvet', 'Obsidian rose & ruby aurora glassmorphism'),
  sunsetAmber('Sunset Amber', 'Warm espresso & golden amber aurora glass'),
  arcticBlue('Arctic Sapphire', 'Deep cobalt & ice blue frosted glass'),
  amoled('AMOLED Black', 'Pure black glassmorphism for OLED displays'),
  light('Light', 'Clean bright frosted glass surface');

  final String label;
  final String description;

  const DwaniThemeMode(this.label, this.description);
}

enum DwaniPlayerThemeMode {
  cyberHud(
    'Cyber HUD',
    'Futuristic cyan & magenta telemetry HUD with orbital rings & dB analyzer',
  ),
  auroraGlass(
    'Aurora Glass',
    'Frosted glassmorphism card with rounded artwork & neon pulse waveform',
  );

  final String label;
  final String description;

  const DwaniPlayerThemeMode(this.label, this.description);
}

class DwaniColors {
  // Brand & Aurora Glassmorphism tokens
  static const Color seed = Color(0xFF5CEBFF);
  static const Color auroraCyan = Color(0xFF5CEBFF);
  static const Color auroraCyanBright = Color(0xFF42D9FF);
  static const Color auroraViolet = Color(0xFF7C5CFF);
  static const Color auroraMagenta = Color(0xFFB94CFF);

  static const Color accentCyan = Color(0xFF38BDF8);
  static const Color accentIndigo = Color(0xFF818CF8);
  static const Color favorite = Color(0xFFFF4081);
  static const Color lyricHighlight = Color(0xFF5CEBFF);

  static const Color darkBackground = Color(0xFF070812);
  static const Color darkSurface = Color(0xFF0E1224);
  static const Color darkCard = Color(0xFF14182D);

  static const Color amoledBackground = Color(0xFF000000);
  static const Color amoledSurface = Color(0xFF0B0D14);
  static const Color amoledCard = Color(0xFF131622);

  static const Color lightBackground = Color(0xFFF6F8FB);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightCard = Color(0xFFEDF2F7);
}

@immutable
class DwaniGlassTheme extends ThemeExtension<DwaniGlassTheme> {
  final DwaniThemeMode mode;
  final bool isDark;
  final bool isAmoled;
  final List<Color> backgroundGradient;
  final Color topRightGlow;
  final double topRightGlowAlpha;
  final Color topLeftGlow;
  final double topLeftGlowAlpha;
  final Color bottomGlow;
  final double bottomGlowAlpha;
  final Color accentPrimary;
  final Color accentSecondary;
  final Color accentTertiary;
  final List<Color> activePillGradient;
  final Color glassTopTint;
  final Color glassBottomTint;
  final Color glassBorder;
  final Color glassControlFill;
  final Color glassControlBorder;
  final Color subtleText;
  final Color dividerColor;
  final Color sheetBackground;
  final Color navBarTint;
  final List<Color> progressGradient;

  const DwaniGlassTheme({
    required this.mode,
    required this.isDark,
    required this.isAmoled,
    required this.backgroundGradient,
    required this.topRightGlow,
    required this.topRightGlowAlpha,
    required this.topLeftGlow,
    required this.topLeftGlowAlpha,
    required this.bottomGlow,
    required this.bottomGlowAlpha,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.accentTertiary,
    required this.activePillGradient,
    required this.glassTopTint,
    required this.glassBottomTint,
    required this.glassBorder,
    required this.glassControlFill,
    required this.glassControlBorder,
    required this.subtleText,
    required this.dividerColor,
    required this.sheetBackground,
    required this.navBarTint,
    required this.progressGradient,
  });

  bool get isCyber => mode == DwaniThemeMode.cyberPulse;

  static DwaniGlassTheme of(BuildContext context) {
    final ext = Theme.of(context).extension<DwaniGlassTheme>();
    if (ext != null) return ext;
    final theme = Theme.of(context);
    if (theme.brightness == Brightness.light) return light;
    if (theme.scaffoldBackgroundColor == Colors.black) return amoled;
    return cyberPulse;
  }

  static DwaniGlassTheme forMode(DwaniThemeMode mode) {
    return switch (mode) {
      DwaniThemeMode.cyberPulse => cyberPulse,
      DwaniThemeMode.dark => darkGlassmorphism,
      DwaniThemeMode.midnightViolet => midnightViolet,
      DwaniThemeMode.emeraldGlass => emeraldGlass,
      DwaniThemeMode.crimsonGlass => crimsonGlass,
      DwaniThemeMode.sunsetAmber => sunsetAmber,
      DwaniThemeMode.arcticBlue => arcticBlue,
      DwaniThemeMode.amoled => amoled,
      DwaniThemeMode.light => light,
    };
  }

  static final DwaniGlassTheme cyberPulse = DwaniGlassTheme(
    mode: DwaniThemeMode.cyberPulse,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF060B15),
      Color(0xFF04070F),
      Color(0xFF03050B),
    ],
    topRightGlow: const Color(0xFF42E8FF),
    topRightGlowAlpha: 0.14,
    topLeftGlow: const Color(0xFFFF3B9A),
    topLeftGlowAlpha: 0.12,
    bottomGlow: const Color(0xFF42E8FF),
    bottomGlowAlpha: 0.10,
    accentPrimary: const Color(0xFF42E8FF),
    accentSecondary: const Color(0xFFFF3B9A),
    accentTertiary: const Color(0xFF9F5BFF),
    activePillGradient: const [
      Color(0xFF42E8FF),
      Color(0xFF9F5BFF),
      Color(0xFFFF3B9A),
    ],
    glassTopTint: const Color(0xFF0F192D).withValues(alpha: 0.90),
    glassBottomTint: const Color(0xFF070C18).withValues(alpha: 0.94),
    glassBorder: const Color(0xFF42E8FF).withValues(alpha: 0.42),
    glassControlFill: const Color(0xFF0B1324).withValues(alpha: 0.92),
    glassControlBorder: const Color(0xFF42E8FF).withValues(alpha: 0.44),
    subtleText: const Color(0xFFA7B8D0).withValues(alpha: 0.72),
    dividerColor: const Color(0xFF42E8FF).withValues(alpha: 0.16),
    sheetBackground: const Color(0xFF080E1B),
    navBarTint: const Color(0xFF0A111F),
    progressGradient: const [
      Color(0xFF42E8FF),
      Color(0xFF9F5BFF),
      Color(0xFFFF3B9A),
    ],
  );

  static final DwaniGlassTheme darkGlassmorphism = DwaniGlassTheme(
    mode: DwaniThemeMode.dark,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF0B0D1D),
      Color(0xFF0D1124),
      Color(0xFF070811),
    ],
    topRightGlow: const Color(0xFF6B5BFF),
    topRightGlowAlpha: 0.16,
    topLeftGlow: const Color(0xFF3FDFFF),
    topLeftGlowAlpha: 0.10,
    bottomGlow: const Color(0xFF5A48E8),
    bottomGlowAlpha: 0.10,
    accentPrimary: const Color(0xFF5CEBFF),
    accentSecondary: const Color(0xFF7C5CFF),
    accentTertiary: const Color(0xFFB94CFF),
    activePillGradient: const [
      Color(0xFF42D9FF),
      Color(0xFF7C5CFF),
      Color(0xFFB94CFF),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.085),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.14),
    glassControlFill: Colors.white.withValues(alpha: 0.08),
    glassControlBorder: Colors.white.withValues(alpha: 0.16),
    subtleText: Colors.white.withValues(alpha: 0.58),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF0F1326),
    navBarTint: const Color(0xFF12172A),
    progressGradient: const [
      Color(0xFFB94CFF),
      Color(0xFF7C5CFF),
      Color(0xFF5CEBFF),
    ],
  );

  static final DwaniGlassTheme midnightViolet = DwaniGlassTheme(
    mode: DwaniThemeMode.midnightViolet,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF120B24),
      Color(0xFF160E2C),
      Color(0xFF090612),
    ],
    topRightGlow: const Color(0xFFB94CFF),
    topRightGlowAlpha: 0.18,
    topLeftGlow: const Color(0xFF7C5CFF),
    topLeftGlowAlpha: 0.14,
    bottomGlow: const Color(0xFFFF4D9E),
    bottomGlowAlpha: 0.10,
    accentPrimary: const Color(0xFFE08AFF),
    accentSecondary: const Color(0xFF8B5CF6),
    accentTertiary: const Color(0xFFFF5CA8),
    activePillGradient: const [
      Color(0xFF8B5CF6),
      Color(0xFFD946EF),
      Color(0xFFFF5CA8),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.09),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.15),
    glassControlFill: Colors.white.withValues(alpha: 0.085),
    glassControlBorder: Colors.white.withValues(alpha: 0.18),
    subtleText: Colors.white.withValues(alpha: 0.60),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF150E2A),
    navBarTint: const Color(0xFF17102E),
    progressGradient: const [
      Color(0xFF8B5CF6),
      Color(0xFFD946EF),
      Color(0xFFFF5CA8),
    ],
  );

  static final DwaniGlassTheme emeraldGlass = DwaniGlassTheme(
    mode: DwaniThemeMode.emeraldGlass,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF07161B),
      Color(0xFF0A1D24),
      Color(0xFF050D11),
    ],
    topRightGlow: const Color(0xFF2BC5B4),
    topRightGlowAlpha: 0.16,
    topLeftGlow: const Color(0xFF4ADE80),
    topLeftGlowAlpha: 0.11,
    bottomGlow: const Color(0xFF38BDF8),
    bottomGlowAlpha: 0.10,
    accentPrimary: const Color(0xFF4ADE80),
    accentSecondary: const Color(0xFF2BC5B4),
    accentTertiary: const Color(0xFF38BDF8),
    activePillGradient: const [
      Color(0xFF4ADE80),
      Color(0xFF2BC5B4),
      Color(0xFF38BDF8),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.085),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.14),
    glassControlFill: Colors.white.withValues(alpha: 0.08),
    glassControlBorder: Colors.white.withValues(alpha: 0.16),
    subtleText: Colors.white.withValues(alpha: 0.58),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF0B1C22),
    navBarTint: const Color(0xFF0D2027),
    progressGradient: const [
      Color(0xFF38BDF8),
      Color(0xFF2BC5B4),
      Color(0xFF4ADE80),
    ],
  );

  static final DwaniGlassTheme crimsonGlass = DwaniGlassTheme(
    mode: DwaniThemeMode.crimsonGlass,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF1B0912),
      Color(0xFF220C18),
      Color(0xFF0E050A),
    ],
    topRightGlow: const Color(0xFFF43F5E),
    topRightGlowAlpha: 0.17,
    topLeftGlow: const Color(0xFFFF6B8B),
    topLeftGlowAlpha: 0.12,
    bottomGlow: const Color(0xFFA855F7),
    bottomGlowAlpha: 0.09,
    accentPrimary: const Color(0xFFFF6B8B),
    accentSecondary: const Color(0xFFF43F5E),
    accentTertiary: const Color(0xFFFB923C),
    activePillGradient: const [
      Color(0xFFFF6B8B),
      Color(0xFFF43F5E),
      Color(0xFFA855F7),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.088),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.14),
    glassControlFill: Colors.white.withValues(alpha: 0.085),
    glassControlBorder: Colors.white.withValues(alpha: 0.17),
    subtleText: Colors.white.withValues(alpha: 0.60),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF1E0B15),
    navBarTint: const Color(0xFF230D19),
    progressGradient: const [
      Color(0xFFA855F7),
      Color(0xFFF43F5E),
      Color(0xFFFF6B8B),
    ],
  );

  static final DwaniGlassTheme sunsetAmber = DwaniGlassTheme(
    mode: DwaniThemeMode.sunsetAmber,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF18100A),
      Color(0xFF1F150D),
      Color(0xFF0D0805),
    ],
    topRightGlow: const Color(0xFFFB923C),
    topRightGlowAlpha: 0.16,
    topLeftGlow: const Color(0xFFFBBF24),
    topLeftGlowAlpha: 0.11,
    bottomGlow: const Color(0xFFF472B6),
    bottomGlowAlpha: 0.09,
    accentPrimary: const Color(0xFFFBBF24),
    accentSecondary: const Color(0xFFFB923C),
    accentTertiary: const Color(0xFFF472B6),
    activePillGradient: const [
      Color(0xFFFBBF24),
      Color(0xFFFB923C),
      Color(0xFFF472B6),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.085),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.14),
    glassControlFill: Colors.white.withValues(alpha: 0.08),
    glassControlBorder: Colors.white.withValues(alpha: 0.16),
    subtleText: Colors.white.withValues(alpha: 0.59),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF1C130C),
    navBarTint: const Color(0xFF21160E),
    progressGradient: const [
      Color(0xFFF472B6),
      Color(0xFFFB923C),
      Color(0xFFFBBF24),
    ],
  );

  static final DwaniGlassTheme arcticBlue = DwaniGlassTheme(
    mode: DwaniThemeMode.arcticBlue,
    isDark: true,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFF071224),
      Color(0xFF0A1931),
      Color(0xFF050B16),
    ],
    topRightGlow: const Color(0xFF3B82F6),
    topRightGlowAlpha: 0.17,
    topLeftGlow: const Color(0xFF60A5FA),
    topLeftGlowAlpha: 0.12,
    bottomGlow: const Color(0xFF38BDF8),
    bottomGlowAlpha: 0.10,
    accentPrimary: const Color(0xFF60A5FA),
    accentSecondary: const Color(0xFF3B82F6),
    accentTertiary: const Color(0xFF38BDF8),
    activePillGradient: const [
      Color(0xFF38BDF8),
      Color(0xFF60A5FA),
      Color(0xFF3B82F6),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.085),
    glassBottomTint: Colors.white.withValues(alpha: 0.035),
    glassBorder: Colors.white.withValues(alpha: 0.15),
    glassControlFill: Colors.white.withValues(alpha: 0.085),
    glassControlBorder: Colors.white.withValues(alpha: 0.17),
    subtleText: Colors.white.withValues(alpha: 0.59),
    dividerColor: Colors.white.withValues(alpha: 0.09),
    sheetBackground: const Color(0xFF0B182E),
    navBarTint: const Color(0xFF0D1D36),
    progressGradient: const [
      Color(0xFF3B82F6),
      Color(0xFF60A5FA),
      Color(0xFF38BDF8),
    ],
  );

  static final DwaniGlassTheme amoled = DwaniGlassTheme(
    mode: DwaniThemeMode.amoled,
    isDark: true,
    isAmoled: true,
    backgroundGradient: const [
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0xFF000000),
    ],
    topRightGlow: const Color(0xFF7C5CFF),
    topRightGlowAlpha: 0.09,
    topLeftGlow: const Color(0xFF5CEBFF),
    topLeftGlowAlpha: 0.06,
    bottomGlow: const Color(0xFF5A48E8),
    bottomGlowAlpha: 0.05,
    accentPrimary: const Color(0xFF5CEBFF),
    accentSecondary: const Color(0xFF7C5CFF),
    accentTertiary: const Color(0xFFB94CFF),
    activePillGradient: const [
      Color(0xFF42D9FF),
      Color(0xFF7C5CFF),
      Color(0xFFB94CFF),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.065),
    glassBottomTint: Colors.white.withValues(alpha: 0.025),
    glassBorder: Colors.white.withValues(alpha: 0.12),
    glassControlFill: Colors.white.withValues(alpha: 0.065),
    glassControlBorder: Colors.white.withValues(alpha: 0.14),
    subtleText: Colors.white.withValues(alpha: 0.56),
    dividerColor: Colors.white.withValues(alpha: 0.08),
    sheetBackground: const Color(0xFF0B0D14),
    navBarTint: const Color(0xFF08090D),
    progressGradient: const [
      Color(0xFFB94CFF),
      Color(0xFF7C5CFF),
      Color(0xFF5CEBFF),
    ],
  );

  static final DwaniGlassTheme light = DwaniGlassTheme(
    mode: DwaniThemeMode.light,
    isDark: false,
    isAmoled: false,
    backgroundGradient: const [
      Color(0xFFF6F8FB),
      Color(0xFFF1F5FA),
      Color(0xFFF6F8FB),
    ],
    topRightGlow: const Color(0xFF7C5CFF),
    topRightGlowAlpha: 0.05,
    topLeftGlow: const Color(0xFF0284C7),
    topLeftGlowAlpha: 0.05,
    bottomGlow: const Color(0xFF38BDF8),
    bottomGlowAlpha: 0.04,
    accentPrimary: const Color(0xFF0284C7),
    accentSecondary: const Color(0xFF6366F1),
    accentTertiary: const Color(0xFFEC4899),
    activePillGradient: const [
      Color(0xFF0EA5E9),
      Color(0xFF6366F1),
    ],
    glassTopTint: Colors.white.withValues(alpha: 0.92),
    glassBottomTint: Colors.white.withValues(alpha: 0.80),
    glassBorder: const Color(0xFFCBD5E1).withValues(alpha: 0.70),
    glassControlFill: const Color(0xFFE2E8F0).withValues(alpha: 0.75),
    glassControlBorder: const Color(0xFFCBD5E1),
    subtleText: const Color(0xFF64748B),
    dividerColor: const Color(0xFFE2E8F0),
    sheetBackground: Colors.white,
    navBarTint: Colors.white,
    progressGradient: const [
      Color(0xFF6366F1),
      Color(0xFF0EA5E9),
    ],
  );

  @override
  DwaniGlassTheme copyWith({
    DwaniThemeMode? mode,
    bool? isDark,
    bool? isAmoled,
    List<Color>? backgroundGradient,
    Color? topRightGlow,
    double? topRightGlowAlpha,
    Color? topLeftGlow,
    double? topLeftGlowAlpha,
    Color? bottomGlow,
    double? bottomGlowAlpha,
    Color? accentPrimary,
    Color? accentSecondary,
    Color? accentTertiary,
    List<Color>? activePillGradient,
    Color? glassTopTint,
    Color? glassBottomTint,
    Color? glassBorder,
    Color? glassControlFill,
    Color? glassControlBorder,
    Color? subtleText,
    Color? dividerColor,
    Color? sheetBackground,
    Color? navBarTint,
    List<Color>? progressGradient,
  }) {
    return DwaniGlassTheme(
      mode: mode ?? this.mode,
      isDark: isDark ?? this.isDark,
      isAmoled: isAmoled ?? this.isAmoled,
      backgroundGradient: backgroundGradient ?? this.backgroundGradient,
      topRightGlow: topRightGlow ?? this.topRightGlow,
      topRightGlowAlpha: topRightGlowAlpha ?? this.topRightGlowAlpha,
      topLeftGlow: topLeftGlow ?? this.topLeftGlow,
      topLeftGlowAlpha: topLeftGlowAlpha ?? this.topLeftGlowAlpha,
      bottomGlow: bottomGlow ?? this.bottomGlow,
      bottomGlowAlpha: bottomGlowAlpha ?? this.bottomGlowAlpha,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      accentTertiary: accentTertiary ?? this.accentTertiary,
      activePillGradient: activePillGradient ?? this.activePillGradient,
      glassTopTint: glassTopTint ?? this.glassTopTint,
      glassBottomTint: glassBottomTint ?? this.glassBottomTint,
      glassBorder: glassBorder ?? this.glassBorder,
      glassControlFill: glassControlFill ?? this.glassControlFill,
      glassControlBorder: glassControlBorder ?? this.glassControlBorder,
      subtleText: subtleText ?? this.subtleText,
      dividerColor: dividerColor ?? this.dividerColor,
      sheetBackground: sheetBackground ?? this.sheetBackground,
      navBarTint: navBarTint ?? this.navBarTint,
      progressGradient: progressGradient ?? this.progressGradient,
    );
  }

  @override
  DwaniGlassTheme lerp(ThemeExtension<DwaniGlassTheme>? other, double t) {
    if (other is! DwaniGlassTheme) return this;
    List<Color> lerpList(List<Color> a, List<Color> b) {
      final len = a.length < b.length ? a.length : b.length;
      return [
        for (int i = 0; i < len; i++) Color.lerp(a[i], b[i], t) ?? a[i],
      ];
    }

    return DwaniGlassTheme(
      mode: t < 0.5 ? mode : other.mode,
      isDark: t < 0.5 ? isDark : other.isDark,
      isAmoled: t < 0.5 ? isAmoled : other.isAmoled,
      backgroundGradient:
          lerpList(backgroundGradient, other.backgroundGradient),
      topRightGlow:
          Color.lerp(topRightGlow, other.topRightGlow, t) ?? topRightGlow,
      topRightGlowAlpha:
          lerpDouble(topRightGlowAlpha, other.topRightGlowAlpha, t) ??
              topRightGlowAlpha,
      topLeftGlow:
          Color.lerp(topLeftGlow, other.topLeftGlow, t) ?? topLeftGlow,
      topLeftGlowAlpha:
          lerpDouble(topLeftGlowAlpha, other.topLeftGlowAlpha, t) ??
              topLeftGlowAlpha,
      bottomGlow: Color.lerp(bottomGlow, other.bottomGlow, t) ?? bottomGlow,
      bottomGlowAlpha:
          lerpDouble(bottomGlowAlpha, other.bottomGlowAlpha, t) ??
              bottomGlowAlpha,
      accentPrimary:
          Color.lerp(accentPrimary, other.accentPrimary, t) ?? accentPrimary,
      accentSecondary: Color.lerp(accentSecondary, other.accentSecondary, t) ??
          accentSecondary,
      accentTertiary:
          Color.lerp(accentTertiary, other.accentTertiary, t) ?? accentTertiary,
      activePillGradient:
          lerpList(activePillGradient, other.activePillGradient),
      glassTopTint:
          Color.lerp(glassTopTint, other.glassTopTint, t) ?? glassTopTint,
      glassBottomTint: Color.lerp(glassBottomTint, other.glassBottomTint, t) ??
          glassBottomTint,
      glassBorder:
          Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      glassControlFill:
          Color.lerp(glassControlFill, other.glassControlFill, t) ??
              glassControlFill,
      glassControlBorder:
          Color.lerp(glassControlBorder, other.glassControlBorder, t) ??
              glassControlBorder,
      subtleText: Color.lerp(subtleText, other.subtleText, t) ?? subtleText,
      dividerColor:
          Color.lerp(dividerColor, other.dividerColor, t) ?? dividerColor,
      sheetBackground: Color.lerp(sheetBackground, other.sheetBackground, t) ??
          sheetBackground,
      navBarTint: Color.lerp(navBarTint, other.navBarTint, t) ?? navBarTint,
      progressGradient: lerpList(progressGradient, other.progressGradient),
    );
  }
}

class DwaniTheme {
  static ThemeData buildTheme(DwaniThemeMode mode) {
    final glass = DwaniGlassTheme.forMode(mode);
    final isLight = !glass.isDark;
    final isAmoled = glass.isAmoled;

    final brightness = isLight ? Brightness.light : Brightness.dark;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: glass.accentPrimary,
      brightness: brightness,
      primary: glass.accentPrimary,
      secondary: glass.accentSecondary,
      tertiary: DwaniColors.favorite,
      surface: glass.sheetBackground,
    );

    final scaffoldBg = glass.backgroundGradient.last;
    final cardColor = isLight
        ? DwaniColors.lightCard
        : (isAmoled ? DwaniColors.amoledCard : glass.sheetBackground);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      cardColor: cardColor,
      extensions: [glass],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
        ),
      ),
      cardTheme: CardThemeData(
        color: isLight ? cardColor : glass.glassTopTint,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: glass.glassBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: glass.sheetBackground,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: glass.sheetBackground,
        dragHandleColor: isLight
            ? colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.28),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: glass.sheetBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: glass.glassBorder),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: glass.navBarTint.withValues(alpha: 0.95),
        indicatorColor: glass.accentPrimary.withValues(alpha: isLight ? 0.25 : 0.2),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? glass.accentPrimary
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isLight ? cardColor : glass.glassControlFill,
        selectedColor: glass.accentPrimary.withValues(alpha: 0.22),
        side: BorderSide(color: glass.glassBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? cardColor : glass.glassControlFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: glass.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: glass.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: glass.accentPrimary,
            width: 1.4,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: glass.glassControlBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return null;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return glass.accentPrimary;
          }
          return null;
        }),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: glass.accentPrimary,
        inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.18),
        thumbColor: Colors.white,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isLight ? const Color(0xFF1E293B) : glass.sheetBackground,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isLight
              ? BorderSide.none
              : BorderSide(color: glass.glassBorder),
        ),
      ),
    );
  }
}
