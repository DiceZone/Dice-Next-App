import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin_painter.dart';
import '../skin/skin_theme.dart';
import 'app_tokens.dart';
import 'personalization.dart';

/// Default bundled cross-platform UI HeiTi (`HarmonyOS Sans SC` 400/500/600/700).
const String kBuiltInFontFamily = 'DiceNextSans';

/// Default brand wordmark font (`DM Sans SemiBold 600`).
const String kBrandWordmarkFontFamily = 'DiceNextBrand';

const List<String> _appFontFallback = <String>[
  kBuiltInFontFamily,
  'PingFang SC',
  'PingFang TC',
  'Hiragino Sans GB',
  'SF Pro Text',
  'Segoe UI',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
  'sans-serif',
];

String? get _platformPrimaryFont {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => 'PingFang SC',
    TargetPlatform.windows => 'Microsoft YaHei',
    _ => null,
  };
}

String? navigationFontFamily(String preset) => _resolveFontFamily(PersonalizationConfig(fontPreset: preset == 'sans' ? 'builtin' : preset));

String? _resolveFontFamily(PersonalizationConfig config) {
  switch (config.fontPreset) {
    case 'builtin':
      return kBuiltInFontFamily;
    case 'system':
      return _platformPrimaryFont;
    case 'custom':
      if (config.customFontFamily.isNotEmpty) return config.customFontFamily;
      return kBuiltInFontFamily;
    case 'serif':
      if (kIsWeb) return 'serif';
      return switch (defaultTargetPlatform) {
        TargetPlatform.macOS || TargetPlatform.iOS => 'Songti SC',
        TargetPlatform.windows => 'SimSun',
        _ => 'serif',
      };
    case 'mono':
      if (kIsWeb) return 'monospace';
      return switch (defaultTargetPlatform) {
        TargetPlatform.macOS || TargetPlatform.iOS => 'Menlo',
        TargetPlatform.windows => 'Consolas',
        _ => 'monospace',
      };
    default:
      return kBuiltInFontFamily;
  }
}

class AppTheme {
  const AppTheme._();

  static const transitionDuration = Duration(milliseconds: 200);
  static const transitionCurve = Curves.easeOutCubic;

  static ThemeData light([
    PersonalizationConfig config = const PersonalizationConfig(),
    LoadedSkin? skin,
  ]) =>
      _build(
        Brightness.light,
        AppTokens.resolve(
            brightness: Brightness.light, config: config, skin: skin),
        config,
      );

  static ThemeData dark([
    PersonalizationConfig config = const PersonalizationConfig(),
    LoadedSkin? skin,
  ]) =>
      _build(
        Brightness.dark,
        AppTokens.resolve(
            brightness: Brightness.dark, config: config, skin: skin),
        config,
      );

  static ThemeData _build(
    Brightness brightness,
    AppTokens t,
    PersonalizationConfig config,
  ) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: t.primary,
      onPrimary: t.primaryForeground,
      secondary: t.secondary,
      onSecondary: t.secondaryForeground,
      error: t.destructive,
      onError: t.destructiveForeground,
      surface: t.card,
      onSurface: t.foreground,
      surfaceContainerLowest: t.rail,
      surfaceContainerLow: t.background,
      surfaceContainer: t.surface,
      surfaceContainerHigh: t.surfaceHover,
      surfaceContainerHighest: t.accent,
      onSurfaceVariant: t.mutedForeground,
      outline: t.border,
      outlineVariant: t.hairline,
    );

    final xlRadius = BorderRadius.circular(t.radiusXl);
    final lgRadius = BorderRadius.circular(t.radiusLg);
    final mdRadius = BorderRadius.circular(t.radiusMd);

    final theme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: _resolveFontFamily(config),
      fontFamilyFallback: _appFontFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: t.rail,
      canvasColor: t.card,
      cardColor: t.card,
      dividerColor: t.hairline,
      hoverColor: t.surfaceHover,
      highlightColor: t.accent.withValues(alpha: 0.55),
      splashColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      extensions: [t],
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(5),
        // Tracks stay capsules at every component scale (§4).
        radius: const Radius.circular(999),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return t.mutedForeground.withValues(alpha: 0.45);
          }
          return t.mutedForeground.withValues(alpha: 0.22);
        }),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: lgRadius),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(64, studioControlHeight),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: lgRadius),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        borderRadius: BorderRadius.all(Radius.circular(999)),
      ),
      // Continuous sliders: 4 track, 16 thumb, selected range in the accent.
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: t.primary,
        inactiveTrackColor: t.tonalHover,
        thumbColor: t.primary,
        overlayColor: t.primary.withValues(alpha: 0.12),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      ),
      cardTheme: CardThemeData(
        color: t.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: xlRadius,
          side: BorderSide(color: t.hairline, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.popover,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.radius2Xl),
          side: BorderSide(color: t.hairline, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.popover,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(t.r(20))),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.popover,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.50 : 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.r(10)),
          side: BorderSide(color: t.hairline, width: 1),
        ),
        textStyle: TextStyle(color: t.popoverForeground, fontSize: 13),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF252B3B) : const Color(0xFF181B24),
          borderRadius: mdRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        textStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: t.hairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? t.background : t.card,
        hoverColor: t.surfaceHover,
        // No fixed height (DESIGN_GUIDELINES.md §7): a single line of body
        // text (21) plus this padding and the platform density is exactly
        // studioControlHeight, prefix/suffix icons get the same density-sized
        // slot, and multi-line editors, larger text and error text grow.
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 13.5),
        hintStyle: TextStyle(
          color: t.mutedForeground.withValues(alpha: 0.72),
          fontSize: 13.5,
          // Same 21 line box as the input text, whatever that text's size.
          height: 21 / 13.5,
        ),
        labelStyle: TextStyle(color: t.mutedForeground, fontSize: 12.5),
        border: OutlineInputBorder(
          borderRadius: lgRadius,
          borderSide: BorderSide(color: t.input),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: lgRadius,
          borderSide: BorderSide(color: t.input),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: lgRadius,
          borderSide: BorderSide(color: t.ring, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: lgRadius,
          borderSide: BorderSide(color: t.destructive),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: lgRadius,
          borderSide: BorderSide(color: t.destructive, width: 1.5),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        splashRadius: 0,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.r(5)),
        ),
        side: BorderSide(color: t.input, width: 1.25),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return t.primary;
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(t.primaryForeground),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 340,
        backgroundColor:
            isDark ? const Color(0xFF232938) : const Color(0xFF151821),
        elevation: 8,
        contentTextStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(t.r(10)),
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: t.foreground,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.25,
        ),
        headlineSmall: TextStyle(
          color: t.foreground,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          height: 1.28,
        ),
        titleLarge: TextStyle(
          color: t.foreground,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleMedium: TextStyle(
          color: t.foreground,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
        titleSmall: TextStyle(
          color: t.foreground,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        bodyLarge: TextStyle(color: t.foreground, fontSize: 14, height: 1.5),
        bodyMedium: TextStyle(color: t.foreground, fontSize: 13.5, height: 1.5),
        bodySmall:
            TextStyle(color: t.mutedForeground, fontSize: 12.5, height: 1.45),
        labelLarge: TextStyle(
          color: t.foreground,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        labelMedium: TextStyle(
          color: t.mutedForeground,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        labelSmall: TextStyle(
          color: t.mutedForeground,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.45,
        ),
      ),
    );
    return t.skin == null ? theme : _skinned(theme, t);
  }

  /// Material widgets that take their look from the theme instead of from
  /// the shared widgets. Only used while a skin is active.
  static ThemeData _skinned(ThemeData theme, AppTokens t) {
    SkinDecoration? decoration(String part, BoxDecoration base,
            [Set<SkinState> states = const {}]) =>
        switch (t.skinned(part, base, states: states)) {
          SkinDecoration skinned => skinned,
          _ => null,
        };
    final radius = BorderRadius.circular(t.radiusLg);
    final popover = BoxDecoration(
      color: t.popover,
      borderRadius: BorderRadius.circular(t.r(10)),
      border: Border.all(color: t.border),
    );

    SkinInputBorder? input(Set<SkinState> states, Color line) {
      final skinned = decoration(
        'input',
        BoxDecoration(
          color: t.card,
          borderRadius: radius,
          border: Border.all(color: line),
        ),
        states,
      );
      if (skinned == null) return null;
      final rest = states.contains(SkinState.focus) &&
          t.skin!.still &&
          skinned.box.motion != null;
      return SkinInputBorder(rest ? skinned.rested(rim: true) : skinned);
    }

    final toast = decoration('toast', popover);
    final toastFill = t.skinBox('toast')?.values['fill'];
    final tooltip = t.skinBox('tooltip');
    final checkbox = t.skinBox('checkbox');
    final checked = t.skinBox('checkbox', const {SkinState.selected});
    Color? solid(SkinBox? box) => switch (box?.values['fill']) {
          Color color => color,
          SkinGradient gradient => gradient.from,
          _ => null,
        };
    final ghost = t.skinBox('button.ghost');
    final scrollbar = t.skinBox('scrollbar');

    return theme.copyWith(
      scrollbarTheme: scrollbar == null
          ? null
          : theme.scrollbarTheme.copyWith(
              thickness: scrollbar.thickness == null ? null : WidgetStatePropertyAll(scrollbar.thickness),
              radius: switch (scrollbar.shape) {
                null => null,
                final shape => Radius.circular(shape.style == 'pill' ? 999 : shape.clipped ? 0 : shape.corners.first),
              },
              thumbColor: !scrollbar.has('fill')
                  ? null
                  : WidgetStateProperty.resolveWith((states) {
                      final active = states.contains(WidgetState.hovered) || states.contains(WidgetState.dragged);
                      return solid(t.skinBox('scrollbar', {if (active) SkinState.hover})) ?? Colors.transparent;
                    }),
            ),
      colorScheme: theme.colorScheme.copyWith(primary: t.primary),
      progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(
        color: t.primaryFill,
        linearTrackColor: t.tonalHover,
      ),
      snackBarTheme: theme.snackBarTheme.copyWith(
        backgroundColor: switch (toastFill) {
          Color color => color,
          SkinGradient gradient => gradient.from,
          _ => t.popover,
        },
        contentTextStyle: t.skinBox('toast').style(
            theme.snackBarTheme.contentTextStyle!
                .copyWith(color: t.popoverForeground)),
        actionTextColor: t.primary,
        closeIconColor: t.mutedForeground,
        shape: toast == null ? null : SkinShapeBorder(toast),
      ),
      tooltipTheme: theme.tooltipTheme.copyWith(
        decoration: decoration('tooltip', popover) ?? popover,
        textStyle: tooltip.style(theme.tooltipTheme.textStyle!
            .copyWith(color: t.popoverForeground)),
      ),
      textButtonTheme: ghost == null
          ? null
          : TextButtonThemeData(
              style: theme.textButtonTheme.style!.copyWith(
                overlayColor:
                    const WidgetStatePropertyAll(Colors.transparent),
                backgroundBuilder: (context, states, child) => SkinContainer(
                  'button.ghost',
                  decoration: BoxDecoration(borderRadius: radius),
                  states: {
                    if (states.contains(WidgetState.hovered)) SkinState.hover,
                    if (states.contains(WidgetState.pressed)) SkinState.pressed,
                    if (states.contains(WidgetState.focused)) SkinState.focus,
                    if (states.contains(WidgetState.disabled))
                      SkinState.disabled,
                  },
                  child: child,
                ),
              ),
            ),
      inputDecorationTheme: input(const {}, t.input) == null
          ? null
          : InputDecorationThemeData(
              isDense: theme.inputDecorationTheme.isDense,
              contentPadding: theme.inputDecorationTheme.contentPadding,
              hintStyle: theme.inputDecorationTheme.hintStyle,
              labelStyle: theme.inputDecorationTheme.labelStyle,
              // The state chooses the outline, so one border covers them all.
              border: WidgetStateInputBorder.resolveWith((states) {
                final line = states.contains(WidgetState.error)
                    ? t.destructive
                    : states.contains(WidgetState.focused)
                        ? t.ring
                        : t.input;
                return input({
                  if (states.contains(WidgetState.hovered)) SkinState.hover,
                  if (states.contains(WidgetState.focused)) SkinState.focus,
                  if (states.contains(WidgetState.disabled)) SkinState.disabled,
                }, line)!;
              }),
            ),
      checkboxTheme: checkbox == null
          ? null
          : theme.checkboxTheme.copyWith(
              shape: SkinShapeBorder(
                decoration('checkbox', const BoxDecoration())!,
                foreground: false,
              ),
              side: WidgetStateBorderSide.resolveWith((states) {
                final line = (states.contains(WidgetState.selected)
                        ? checked
                        : checkbox)
                    ?.border;
                return line == null
                    ? null
                    : BorderSide(color: line.color, width: line.width);
              }),
              fillColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? solid(checked) ?? t.primaryFill
                      : solid(checkbox) ?? Colors.transparent),
              checkColor: WidgetStatePropertyAll(
                  checked.ink(t.primaryForeground)),
            ),
    );
  }
}
