import 'package:material_ui/material_ui.dart';

import '../skin/skin_theme.dart';
import 'personalization.dart';

// Control sizes from DESIGN_GUIDELINES.md §2. Desktop and mobile differ by
// platform density, not by window width: a narrow desktop window keeps the
// desktop sizes and only rearranges.
bool get _desktopDensity =>
    VisualDensity.adaptivePlatformDensity.baseSizeAdjustment.dy < 0;

/// Buttons, single-line inputs, search fields, toolbar selects and segmented
/// controls (40 desktop / 48 mobile). Equals the density-adjusted icon slot
/// Flutter gives an input's prefix/suffix icon, so fields with icons match.
double get studioControlHeight =>
    kMinInteractiveDimension + VisualDensity.adaptivePlatformDensity.baseSizeAdjustment.dy;

/// A one-line row inside a grouped settings card (48 desktop / 52 mobile).
double get studioSettingRowHeight => _desktopDensity ? 48 : 52;

/// A settings row that must show a second summary line (at least 64 / 68).
double get studioSettingRowSummaryHeight => _desktopDensity ? 64 : 68;

/// Text style for a single-line input whose text is smaller than body text
/// (e.g. monospace values). The glyphs keep [fontSize] but sit on the same
/// 21 line box as the 14 body text, so the field keeps [studioControlHeight]
/// without a fixed height.
TextStyle studioCompactInputStyle({
  double fontSize = 13,
  String? fontFamily = 'monospace',
  Color? color,
}) =>
    TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      height: 21 / fontSize,
      color: color,
    );

/// Switch track (36 × 20 desktop / 40 × 22 mobile); the thumb leaves 2 on
/// every side.
Size get studioSwitchTrackSize =>
    _desktopDensity ? const Size(36, 20) : const Size(40, 22);

/// Native App tonal design tokens with full personalization support:
/// - Dynamic accent color (`primary` / `ring`)
/// - Global corner roundness scaling (`radiusScale` + `r(base)`)
/// - Dedicated lerped surfaces (`railActive`, `listSelected`, `canvasGrouped`,
///   `cardGrouped`, `tonalFill`, `tonalHover`) so light↔dark theme switching
///   interpolates every surface & selected pill in 100% locked-step unison!
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.rail,
    required this.railHover,
    required this.railActive,
    required this.background,
    required this.surface,
    required this.surfaceHover,
    required this.listSelected,
    required this.canvasGrouped,
    required this.cardGrouped,
    required this.tonalFill,
    required this.tonalHover,
    required this.foreground,
    required this.card,
    required this.cardForeground,
    required this.popover,
    required this.popoverForeground,
    required this.primary,
    required this.primaryForeground,
    required this.secondary,
    required this.secondaryForeground,
    required this.muted,
    required this.mutedForeground,
    required this.accent,
    required this.accentForeground,
    required this.destructive,
    required this.destructiveForeground,
    required this.border,
    required this.hairline,
    required this.input,
    required this.ring,
    required this.success,
    required this.warning,
    required this.info,
    required this.glass,
    required this.radius,
    this.shortcutTint = 0.08,
    this.radiusScale = 1.0,
    this.windowRadius = 12.0,
    Color? primaryFill,
    this.skin,
  }) : primaryFill = primaryFill ?? primary;

  final Color rail;
  final Color railHover;
  final Color railActive;
  final Color background;
  final Color surface;
  final Color surfaceHover;
  final Color listSelected;
  final Color canvasGrouped;
  final Color cardGrouped;
  final Color tonalFill;
  final Color tonalHover;
  final Color foreground;
  final Color card;
  final Color cardForeground;
  final Color popover;
  final Color popoverForeground;

  /// The accent as text, icons and lines.
  final Color primary;

  /// The accent as a solid fill that carries [primaryForeground]. The same as
  /// [primary] unless a skin sets a separate readable text colour.
  final Color primaryFill;
  final Color primaryForeground;
  final Color secondary;
  final Color secondaryForeground;
  final Color muted;
  final Color mutedForeground;
  final Color accent;
  final Color accentForeground;
  final Color destructive;
  final Color destructiveForeground;
  final Color border;
  final Color hairline;
  final Color input;
  final Color ring;
  final Color success;
  final Color warning;
  final Color info;
  final Color glass;
  final double radius;
  final double shortcutTint;
  final double radiusScale;
  final double windowRadius;

  /// The active skin, or null for the default look.
  final SkinTheme? skin;

  /// Scales any component corner radius by the user's global roundness setting.
  double r(double base) => (base * radiusScale).clamp(0.0, 28.0);

  double get radiusSm => r(4);
  double get radiusMd => r(6);
  double get radiusLg => r(8);
  double get radiusXl => r(12);
  double get radius2Xl => r(16);

  /// Computes a crisp dark-mode counterpart for any user-selected accent color
  /// so dark surfaces always retain readable button & icon contrast.
  static Color _adaptAccent(Color base, bool isDark) {
    if (!isDark) return base;
    final hsl = HSLColor.fromColor(base);
    if (hsl.lightness < 0.62) {
      return hsl
          .withLightness((hsl.lightness + 0.12).clamp(0.56, 0.74))
          .toColor();
    }
    return base;
  }

  static Color _foregroundFor(Color bg) {
    return bg.computeLuminance() > 0.52
        ? const Color(0xFF111318)
        : const Color(0xFFFFFFFF);
  }

  /// Light Mode — authentic AppFlowy ultra-subtle cool-mist rail + pure white canvas
  static final AppTokens light = AppTokens(
    rail: const Color(0xFFF6F6FA),
    railHover: const Color(0xFFECECF2),
    railActive: const Color(0xFFFFFFFF),
    background: const Color(0xFFFFFFFF),
    surface: const Color(0xFFF8F9FB),
    surfaceHover: const Color(0xFFEFF1F5),
    listSelected: const Color(0xFFECEEF3),
    canvasGrouped: const Color(0xFFF2F3F5),
    cardGrouped: const Color(0xFFFFFFFF),
    tonalFill: const Color(0xFFF2F3F5),
    tonalHover: const Color(0xFFEBECEF),
    foreground: const Color(0xFF171A1F),
    card: const Color(0xFFFFFFFF),
    cardForeground: const Color(0xFF171A1F),
    popover: const Color(0xFFFFFFFF),
    popoverForeground: const Color(0xFF171A1F),
    primary: const Color(0xFF5652E5),
    primaryForeground: const Color(0xFFFFFFFF),
    secondary: const Color(0xFFF3F4F8),
    secondaryForeground: const Color(0xFF1F2329),
    muted: const Color(0xFFF2F3F7),
    mutedForeground: const Color(0xFF6B7280),
    accent: const Color(0xFFECEDF3),
    accentForeground: const Color(0xFF171A1F),
    destructive: const Color(0xFFE5484D),
    destructiveForeground: const Color(0xFFFFFFFF),
    border: const Color(0xFFE5E7EE),
    hairline: const Color(0xFFECEEF3),
    input: const Color(0xFFDCDFE7),
    ring: const Color(0xFF5652E5),
    success: const Color(0xFF16A34A),
    warning: const Color(0xFFD97706),
    info: const Color(0xFF2563EB),
    glass: const Color(0xE0FAFAFC),
    radius: 8.0,
    radiusScale: 1.0,
  );

  /// Dark Mode — authentic AppFlowy calm cool-slate rail + clean dark canvas
  static final AppTokens dark = AppTokens(
    rail: const Color(0xFF15161B),
    railHover: const Color(0xFF21222A),
    railActive: const Color(0xFF262834),
    background: const Color(0xFF1A1B21),
    surface: const Color(0xFF202128),
    surfaceHover: const Color(0xFF282A33),
    listSelected: const Color(0xFF262833),
    canvasGrouped: const Color(0xFF111216),
    cardGrouped: const Color(0xFF1C1E24),
    tonalFill: const Color(0xFF1F222C),
    tonalHover: const Color(0xFF252936),
    foreground: const Color(0xFFECEEF2),
    card: const Color(0xFF202128),
    cardForeground: const Color(0xFFECEEF2),
    popover: const Color(0xFF23252E),
    popoverForeground: const Color(0xFFECEEF2),
    primary: const Color(0xFF7570F5),
    primaryForeground: const Color(0xFFFFFFFF),
    secondary: const Color(0xFF242630),
    secondaryForeground: const Color(0xFFE5E7EF),
    muted: const Color(0xFF22242D),
    mutedForeground: const Color(0xFF8E93A2),
    accent: const Color(0xFF2A2C37),
    accentForeground: const Color(0xFFF4F5F8),
    destructive: const Color(0xFFE5484D),
    destructiveForeground: const Color(0xFFFFFFFF),
    border: const Color(0xFF2D303B),
    hairline: const Color(0xFF282A34),
    input: const Color(0xFF383B48),
    ring: const Color(0xFF7570F5),
    success: const Color(0xFF22C55E),
    warning: const Color(0xFFF59E0B),
    info: const Color(0xFF60A5FA),
    glass: const Color(0xDC1B1C23),
    shortcutTint: 0.16,
    radius: 8.0,
    radiusScale: 1.0,
  );

  /// Produces personalized light or dark tokens from [PersonalizationConfig].
  static AppTokens resolve({
    required Brightness brightness,
    PersonalizationConfig config = const PersonalizationConfig(),
    LoadedSkin? skin,
  }) {
    final isDark = brightness == Brightness.dark;
    final base = isDark ? dark : light;
    final accent = _adaptAccent(config.accentColor, isDark);

    final personalized = base.copyWith(
      primary: accent,
      primaryForeground: _foregroundFor(accent),
      ring: accent,
      radiusScale: config.radiusScale,
      windowRadius: 12 * config.windowRadiusScale,
    );
    if (skin == null) return personalized;
    return SkinTheme(skin, isDark ? SkinMode.dark : SkinMode.light,
            still: config.skinStill)
        .tokens(personalized);
  }

  static AppTokens of(BuildContext context) {
    return Theme.of(context).extension<AppTokens>() ??
        (Theme.of(context).brightness == Brightness.dark ? dark : light);
  }

  @override
  AppTokens copyWith({
    Color? rail,
    Color? railHover,
    Color? railActive,
    Color? background,
    Color? surface,
    Color? surfaceHover,
    Color? listSelected,
    Color? canvasGrouped,
    Color? cardGrouped,
    Color? tonalFill,
    Color? tonalHover,
    Color? foreground,
    Color? card,
    Color? cardForeground,
    Color? popover,
    Color? popoverForeground,
    Color? primary,
    Color? primaryForeground,
    Color? secondary,
    Color? secondaryForeground,
    Color? muted,
    Color? mutedForeground,
    Color? accent,
    Color? accentForeground,
    Color? destructive,
    Color? destructiveForeground,
    Color? border,
    Color? hairline,
    Color? input,
    Color? ring,
    Color? success,
    Color? warning,
    Color? info,
    Color? glass,
    double? radius,
    double? shortcutTint,
    double? radiusScale,
    double? windowRadius,
    Color? primaryFill,
    SkinTheme? skin,
  }) {
    return AppTokens(
      rail: rail ?? this.rail,
      railHover: railHover ?? this.railHover,
      railActive: railActive ?? this.railActive,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      listSelected: listSelected ?? this.listSelected,
      canvasGrouped: canvasGrouped ?? this.canvasGrouped,
      cardGrouped: cardGrouped ?? this.cardGrouped,
      tonalFill: tonalFill ?? this.tonalFill,
      tonalHover: tonalHover ?? this.tonalHover,
      foreground: foreground ?? this.foreground,
      card: card ?? this.card,
      cardForeground: cardForeground ?? this.cardForeground,
      popover: popover ?? this.popover,
      popoverForeground: popoverForeground ?? this.popoverForeground,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      secondary: secondary ?? this.secondary,
      secondaryForeground: secondaryForeground ?? this.secondaryForeground,
      muted: muted ?? this.muted,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      accent: accent ?? this.accent,
      accentForeground: accentForeground ?? this.accentForeground,
      destructive: destructive ?? this.destructive,
      destructiveForeground:
          destructiveForeground ?? this.destructiveForeground,
      border: border ?? this.border,
      hairline: hairline ?? this.hairline,
      input: input ?? this.input,
      ring: ring ?? this.ring,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      glass: glass ?? this.glass,
      radius: radius ?? this.radius,
      shortcutTint: shortcutTint ?? this.shortcutTint,
      radiusScale: radiusScale ?? this.radiusScale,
      windowRadius: windowRadius ?? this.windowRadius,
      // Follows a new [primary] unless it is set separately.
      primaryFill:
          primaryFill ?? (primary == null ? this.primaryFill : null),
      skin: skin ?? this.skin,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      rail: Color.lerp(rail, other.rail, t)!,
      railHover: Color.lerp(railHover, other.railHover, t)!,
      railActive: Color.lerp(railActive, other.railActive, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      listSelected: Color.lerp(listSelected, other.listSelected, t)!,
      canvasGrouped: Color.lerp(canvasGrouped, other.canvasGrouped, t)!,
      cardGrouped: Color.lerp(cardGrouped, other.cardGrouped, t)!,
      tonalFill: Color.lerp(tonalFill, other.tonalFill, t)!,
      tonalHover: Color.lerp(tonalHover, other.tonalHover, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardForeground: Color.lerp(cardForeground, other.cardForeground, t)!,
      popover: Color.lerp(popover, other.popover, t)!,
      popoverForeground:
          Color.lerp(popoverForeground, other.popoverForeground, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground:
          Color.lerp(primaryForeground, other.primaryForeground, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      secondaryForeground:
          Color.lerp(secondaryForeground, other.secondaryForeground, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentForeground:
          Color.lerp(accentForeground, other.accentForeground, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveForeground:
          Color.lerp(destructiveForeground, other.destructiveForeground, t)!,
      border: Color.lerp(border, other.border, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      input: Color.lerp(input, other.input, t)!,
      ring: Color.lerp(ring, other.ring, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      glass: Color.lerp(glass, other.glass, t)!,
      radius: radius + (other.radius - radius) * t,
      shortcutTint: shortcutTint + (other.shortcutTint - shortcutTint) * t,
      radiusScale: radiusScale + (other.radiusScale - radiusScale) * t,
      windowRadius: windowRadius + (other.windowRadius - windowRadius) * t,
      primaryFill: Color.lerp(primaryFill, other.primaryFill, t)!,
      skin: t < 0.5 ? skin : other.skin,
    );
  }
}
