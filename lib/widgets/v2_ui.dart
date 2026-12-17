import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/app_shell.dart';
import '../theme/app_theme.dart';
import '../theme/app_tokens.dart';
import 'brand_icons.dart';
import 'secret_text_field.dart';
import '../l10n/app_localizations.dart';

/// Brand wordmark `Dice!Next` with electric indigo exclamation mark.
///
/// Locked permanently to [kBrandWordmarkFontFamily] (`DM Sans SemiBold 600`)
/// so the brand logo NEVER mutates across platforms or when the user changes
/// UI body fonts in Personalization.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.fontSize = 17});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontFamily: kBrandWordmarkFontFamily,
          fontFamilyFallback: const [kBrandWordmarkFontFamily, kBuiltInFontFamily],
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          fontStyle: FontStyle.normal,
          letterSpacing: -0.02 * fontSize,
          height: 1.2,
          color: tokens.foreground,
        ),
        children: [
          const TextSpan(text: 'Dice'),
          TextSpan(
            text: '!',
            style: TextStyle(color: tokens.primary),
          ),
          const TextSpan(text: 'Next'),
        ],
      ),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textScaler: TextScaler.noScaling,
    );
  }
}

/// Tonal studio surface: subtle elevation through soft fill + hairline edge,
/// avoiding heavy web-table border clutter.
class V2Card extends StatelessWidget {
  const V2Card({
    super.key,
    required this.child,
    this.padding,
    this.color,
    this.borderColor,
    this.radius,
    this.tonal = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final double? radius;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: color ?? (tonal ? tokens.surface : tokens.card),
        borderRadius: BorderRadius.circular(
          radius != null ? tokens.r(radius!) : tokens.radiusXl,
        ),
        border: Border.all(color: borderColor ?? tokens.hairline, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

/// Inherited style scope enabling the modern QQ / Apple grouped-sheet style
/// (pure white borderless rounded cards on a soft neutral `#F2F3F5` canvas,
/// quiet muted section labels, indented 0.5px dividers) across ALL Settings
/// screens and sub-pages automatically.
class StudioGroupedStyleScope extends InheritedWidget {
  const StudioGroupedStyleScope({
    super.key,
    required this.groupedSheet,
    required super.child,
  });

  final bool groupedSheet;

  static bool isGroupedSheet(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<StudioGroupedStyleScope>()
            ?.groupedSheet ??
        false;
  }

  /// Canonical settings canvas color matching modern mobile/desktop grouped UI.
  static Color canvasColor(BuildContext context) {
    return AppTokens.of(context).canvasGrouped;
  }

  /// Canonical settings card color (pure crisp white in light, elevated slate in dark).
  static Color cardColor(BuildContext context) {
    return AppTokens.of(context).cardGrouped;
  }

  @override
  bool updateShouldNotify(covariant StudioGroupedStyleScope oldWidget) =>
      groupedSheet != oldWidget.groupedSheet;
}

/// Clean section container with subtle hairline dividers. When inside
/// [StudioGroupedStyleScope], switches automatically to the borderless pure-white
/// grouped card style on soft neutral gray.
class StudioGroupedSection extends StatelessWidget {
  const StudioGroupedSection({
    super.key,
    this.title,
    this.footer,
    required this.children,
    this.flat = false,
  });

  final String? title;
  final String? footer;
  final List<Widget> children;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetMode = StudioGroupedStyleScope.isGroupedSheet(context);

    final cardFill = sheetMode
        ? StudioGroupedStyleScope.cardColor(context)
        : (isDark ? tokens.surface : tokens.card);
    final dividerColor = sheetMode
        ? (isDark ? const Color(0xFF2A2D36) : const Color(0xFFEFEFF2))
        : tokens.hairline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null && title!.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              left: flat ? 0 : (sheetMode ? 14 : 2),
              bottom: 8,
            ),
            child: Text(
              title!,
              style: TextStyle(
                fontSize: sheetMode ? 12.5 : 13,
                fontWeight: sheetMode ? FontWeight.w400 : FontWeight.w600,
                color: sheetMode ? tokens.mutedForeground : tokens.foreground,
              ),
            ),
          ),
        Container(
          decoration: flat
              ? null
              : BoxDecoration(
                  color: cardFill,
                  borderRadius:
                      BorderRadius.circular(tokens.r(sheetMode ? 12 : 10)),
                  border: sheetMode ? null : Border.all(color: tokens.border),
                ),
          clipBehavior: flat ? Clip.none : Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: sheetMode ? 0.5 : 1,
                    thickness: sheetMode ? 0.5 : 1,
                    indent: flat ? 0 : 16,
                    endIndent: flat ? 0 : (sheetMode ? 0 : 14),
                    color: dividerColor,
                  ),
                children[i],
              ],
            ],
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              left: flat ? 0 : (sheetMode ? 14 : 2),
              right: sheetMode ? 10 : 0,
              top: 7,
            ),
            child: Text(
              footer!,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: tokens.mutedForeground,
              ),
            ),
          ),
      ],
    );
  }
}

/// Single clean horizontal setting/info row inside a [StudioGroupedSection].
///
/// - When [value] is provided, [title] NEVER wraps (`maxLines: 1, softWrap: false`)
///   while [value] right-aligns and gracefully ellipsizes in the remaining space.
/// - [tintColor] highlights high-attention states (e.g. non-global Scope in red).
class StudioGroupedRow extends StatelessWidget {
  const StudioGroupedRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleMaxLines,
    this.leading,
    this.trailing,
    this.value,
    this.valueMono = false,
    this.valueColor,
    this.showChevron = false,
    this.trailingIcon,
    this.redDot = false,
    this.badge,
    this.onTap,
    this.padding,
    this.minHeight = 0,
    this.destructive = false,
    this.tintColor,
    this.titleColor,
  });

  final String title;
  final String? subtitle;
  final int? subtitleMaxLines;
  final Widget? leading;
  final Widget? trailing;
  final String? value;
  final bool valueMono;
  final Color? valueColor;
  final bool showChevron;
  final IconData? trailingIcon;
  final bool redDot;
  final Widget? badge;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final double minHeight;
  final bool destructive;
  final Color? tintColor;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final sheetMode = StudioGroupedStyleScope.isGroupedSheet(context);
    final defaultPad = sheetMode
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 13);

    final effectiveTitleColor = titleColor ??
        tintColor ??
        (destructive ? tokens.destructive : tokens.foreground);
    final effectiveValueColor = valueColor ??
        (tintColor ?? tokens.mutedForeground);
    final chevronTint = (titleColor ?? tintColor)?.withValues(alpha: 0.72) ??
        tokens.mutedForeground.withValues(alpha: 0.52);

    Widget content;
    if (value != null && trailing == null && subtitle == null) {
      // Single-line key-value row: title NEVER wraps; value right-aligns & ellipsizes cleanly!
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 13),
          ],
          Flexible(
            flex: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 210),
              child: Text(
                title,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: sheetMode ? 14.5 : 13.5,
                  fontWeight: (tintColor != null || titleColor != null)
                      ? FontWeight.w500
                      : (sheetMode ? FontWeight.w400 : FontWeight.w500),
                  color: effectiveTitleColor,
                ),
              ),
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            badge!,
          ],
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value!,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight:
                    tintColor != null ? FontWeight.w500 : FontWeight.w400,
                fontFamily: valueMono ? 'monospace' : null,
                color: effectiveValueColor,
              ),
            ),
          ),
          if (redDot) ...[
            const SizedBox(width: 6),
            Container(
              width: 7.5,
              height: 7.5,
              decoration: const BoxDecoration(
                color: Color(0xFFFF4D4F),
                shape: BoxShape.circle,
              ),
            ),
          ],
          if (trailingIcon != null) ...[
            const SizedBox(width: 6),
            Icon(trailingIcon, size: 15, color: chevronTint),
          ] else if (showChevron) ...[
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronRight, size: 16, color: chevronTint),
          ],
        ],
      );
    } else {
      final Widget? effectiveTrailing = trailing ??
          ((showChevron || trailingIcon != null || redDot)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (redDot)
                      Container(
                        width: 7.5,
                        height: 7.5,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF4D4F),
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (trailingIcon != null) ...[
                      if (redDot) const SizedBox(width: 6),
                      Icon(trailingIcon, size: 15, color: chevronTint),
                    ] else if (showChevron) ...[
                      if (redDot) const SizedBox(width: 4),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: chevronTint,
                      ),
                    ],
                  ],
                )
              : null);

      content = Row(
        crossAxisAlignment: subtitle != null
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 13),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badge == null)
                  Text(
                    title,
                    maxLines: subtitle == null ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: sheetMode ? 14.5 : 13.5,
                      fontWeight: tintColor != null
                          ? FontWeight.w500
                          : (sheetMode ? FontWeight.w400 : FontWeight.w500),
                      color: effectiveTitleColor,
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: sheetMode ? 14.5 : 13.5,
                          fontWeight:
                              sheetMode ? FontWeight.w400 : FontWeight.w500,
                          color: effectiveTitleColor,
                        ),
                      ),
                      badge!,
                    ],
                  ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: tokens.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (effectiveTrailing != null) ...[
            const SizedBox(width: 12),
            effectiveTrailing,
          ],
        ],
      );
    }

    // Inset form rows sit away from the section's rounded clipping edge.
    // Paint the tint and all ink states with the same shape as form fields.
    final radius = BorderRadius.circular(tokens.radiusLg);
    final row = Container(
      decoration: tintColor == null
          ? null
          : BoxDecoration(
              color: tintColor!.withValues(alpha: 0.06),
              borderRadius: radius,
            ),
      constraints: BoxConstraints(minHeight: minHeight),
      padding: padding ?? defaultPad,
      child: content,
    );
    if (onTap == null) return row;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rowHover = tintColor != null
        ? tintColor!.withValues(alpha: 0.10)
        : (isDark
            ? Colors.white.withValues(alpha: 0.055)
            : Colors.black.withValues(alpha: 0.04));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        hoverColor: rowHover,
        highlightColor: rowHover,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

/// Clean editorial page header tailored for AppFlowy desktop & Apple mobile.
class V2PageHeader extends StatelessWidget {
  const V2PageHeader({
    super.key,
    required this.title,
    this.description,
    this.leading,
    this.icon,
    this.actions,
    this.badge,
    this.showBack,
    this.onBack,
  });

  final String title;
  final String? description;
  final Widget? leading;
  final IconData? icon;
  final Widget? actions;
  final Widget? badge;
  final bool? showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final shell = StudioShellScope.maybeOf(context);
    final routeShowBack = StudioRouteChromeScope.maybeShowInlineBack(context);
    final effectiveShowBack =
        showBack ?? routeShowBack ?? (shell?.showInlineBack == true);
    final backCallback = onBack ?? shell?.goBack;

    final titleCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (effectiveShowBack && backCallback != null) ...[
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: backCallback,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 6, 4),
                  child: Icon(
                    LucideIcons.chevronLeft,
                    size: 22,
                    color: tokens.foreground,
                  ),
                ),
              ),
              const SizedBox(width: 2),
            ],
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: wide ? 21 : 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                  height: 1.25,
                  color: tokens.foreground,
                ),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 10),
              badge!,
            ],
          ],
        ),
        if (description != null && description!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            description!,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: tokens.mutedForeground,
            ),
          ),
        ],
      ],
    );

    if (!wide && actions != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleCol,
          const SizedBox(height: 10),
          actions!,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleCol),
        if (actions != null) ...[
          const SizedBox(width: 12),
          actions!,
        ],
      ],
    );
  }
}

/// True native opaque iOS/QQ-style push/pop slide switcher for in-page mobile
/// drill-downs (zero transparent cross-fade text ghosting!).
/// - `forward == true` (push): incoming detail slides OPAQUELY `1.0 -> 0.0` on
/// 100% opaque horizontal directional slide transition for multi-level
/// drill-downs (Settings N-level stack, Chat room/settings, Adapter detail,
/// Log inspector) — with true 1:1 finger-following interactive swipe-back!
///
/// - Programmatic push (`forward == true`): incoming page enters opaque on top
///   from right (`1.0 -> 0.0`) while the underlying page shifts gently (`-0.08`).
/// - Programmatic pop (`forward == false`): exiting page stays ON TOP and glides
///   smoothly away (`0.0 -> 1.0`, `easeOutCubic`) without slingshot acceleration.
/// - Interactive drag (`canSwipeBack == true` + `onSwipeBack != null`): dragging
///   right anywhere on the page moves the ENTIRE current page 1:1 with the finger,
///   uncovering [underlyingChild] underneath; releasing past 28% width or flicking
///   right smoothly finishes sliding out and invokes [onSwipeBack] with zero jump!
class StudioDirectionalSwitcher extends StatefulWidget {
  const StudioDirectionalSwitcher({
    super.key,
    required this.child,
    this.forward = true,
    this.surfaceColor,
    this.duration = const Duration(milliseconds: 260),
    this.canSwipeBack = false,
    this.underlyingChild,
    this.onSwipeBack,
  });

  final Widget child;
  final bool forward;
  final Color? surfaceColor;
  final Duration duration;
  final bool canSwipeBack;
  final Widget? underlyingChild;
  final VoidCallback? onSwipeBack;

  @override
  State<StudioDirectionalSwitcher> createState() =>
      _StudioDirectionalSwitcherState();
}

class _StudioDirectionalSwitcherState extends State<StudioDirectionalSwitcher>
    with TickerProviderStateMixin {
  late final AnimationController _slideCtrl;
  late final AnimationController _dragAnim;

  Widget? _previousChild;
  bool _animForward = true;

  double _dragPx = 0.0;
  double _dragWidth = 390.0;
  bool _dragging = false;
  bool _settlingCommit = false;
  double _settleFrom = 0.0;
  double _settleTo = 0.0;
  bool _skipNextSwitch = false;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _previousChild = null);
        }
      });

    _dragAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )
      ..addListener(() {
        final t = Curves.easeOutCubic.transform(_dragAnim.value);
        setState(() {
          _dragPx = _settleFrom + (_settleTo - _settleFrom) * t;
        });
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          final commit = _settlingCommit;
          _settlingCommit = false;
          if (commit) {
            _skipNextSwitch = true;
            _dragPx = 0.0;
            widget.onSwipeBack?.call();
          } else {
            setState(() => _dragPx = 0.0);
          }
        }
      });
  }

  @override
  void didUpdateWidget(covariant StudioDirectionalSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _slideCtrl.duration = widget.duration;
    }
    if (widget.child.key != oldWidget.child.key) {
      if (_skipNextSwitch) {
        _skipNextSwitch = false;
        _previousChild = null;
        _slideCtrl.value = 1.0;
        _dragPx = 0.0;
      } else {
        _previousChild = oldWidget.child;
        _animForward = widget.forward;
        _slideCtrl.forward(from: 0.0);
      }
      if (!widget.canSwipeBack && (_dragPx != 0 || _dragging)) {
        _dragAnim.stop();
        _dragging = false;
        _settlingCommit = false;
        _dragPx = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    _dragAnim.dispose();
    super.dispose();
  }

  bool get _interactiveEnabled =>
      widget.canSwipeBack && widget.onSwipeBack != null;

  void _handleDragStart(DragStartDetails details) {
    _dragAnim.stop();
    if (_slideCtrl.isAnimating) {
      _slideCtrl.value = 1.0;
      _previousChild = null;
    }
    _settlingCommit = false;
    setState(() {
      _dragging = true;
      _dragPx = 0.0;
    });
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final next = (_dragPx + details.delta.dx).clamp(0.0, _dragWidth);
    if (next != _dragPx) {
      setState(() => _dragPx = next);
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final vx = details.velocity.pixelsPerSecond.dx;
    final progress = (_dragPx / _dragWidth).clamp(0.0, 1.0);
    final shouldCommit = progress >= 0.26 || (_dragPx > 16 && vx >= 320);
    _settleFrom = _dragPx;
    if (shouldCommit) {
      _settleTo = _dragWidth;
      _settlingCommit = true;
      final remainingMs = ((1.0 - progress) * 240).round().clamp(120, 240);
      _dragAnim.duration = Duration(milliseconds: remainingMs);
      _dragAnim.forward(from: 0.0);
    } else if (_dragPx > 0) {
      _settleTo = 0.0;
      _settlingCommit = false;
      final backMs = (progress * 200).round().clamp(110, 200);
      _dragAnim.duration = Duration(milliseconds: backMs);
      _dragAnim.forward(from: 0.0);
    } else {
      setState(() => _dragPx = 0.0);
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    if (_dragPx > 0) {
      _settleFrom = _dragPx;
      _settleTo = 0.0;
      _settlingCommit = false;
      _dragAnim.duration = const Duration(milliseconds: 180);
      _dragAnim.forward(from: 0.0);
    }
  }

  Widget _buildSlotLayer({
    required Key slotKey,
    required double dx,
    required Color bg,
    required double shadowAlpha,
    required double dimAlpha,
    required bool ignorePointer,
    required Widget child,
    double opacity = 1,
  }) {
    return KeyedSubtree(
      key: slotKey,
      child: Transform.translate(
        offset: Offset(dx, 0),
        child: IgnorePointer(
          ignoring: ignorePointer,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bg,
              boxShadow: shadowAlpha > 0.001
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: shadowAlpha),
                        blurRadius: 16,
                        offset: const Offset(-4, 0),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (bg == Colors.transparent)
                  Opacity(opacity: opacity, child: child)
                else
                  child,
                if (dimAlpha > 0.002)
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dimAlpha),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Key _slotKeyFor(Widget w, {String prefix = 'slot'}) {
    final k = w.key;
    if (k != null) return ValueKey<Object>((prefix, k));
    return ValueKey<Object>((prefix, w.runtimeType));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = widget.surfaceColor ?? tokens.background;
    final activeKey = _slotKeyFor(widget.child);

    return LayoutBuilder(
      builder: (ctx, box) {
        if (box.maxWidth.isFinite && box.maxWidth > 0) {
          _dragWidth = box.maxWidth;
        }
        final isInteractivelySliding =
            _dragging || _dragAnim.isAnimating || _dragPx > 0.5;
        final dragProgress = (_dragPx / _dragWidth).clamp(0.0, 1.0);

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _interactiveEnabled ? _handleDragStart : null,
          onHorizontalDragUpdate:
              _interactiveEnabled ? _handleDragUpdate : null,
          onHorizontalDragEnd: _interactiveEnabled ? _handleDragEnd : null,
          onHorizontalDragCancel:
              _interactiveEnabled ? _handleDragCancel : null,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _slideCtrl,
              builder: (context, _) {
                final List<Widget> layers;

                if (isInteractivelySliding) {
                  layers = [
                    if (widget.underlyingChild != null)
                      _buildSlotLayer(
                        slotKey: const ValueKey<String>('__studio_underlying__'),
                        dx: -_dragWidth * 0.08 * (1.0 - dragProgress),
                        bg: bg,
                        shadowAlpha: 0,
                        dimAlpha:
                            (isDark ? 0.18 : 0.06) * (1.0 - dragProgress),
                        ignorePointer: true,
                        child: widget.underlyingChild!,
                      )
                    else
                      ColoredBox(
                        key: const ValueKey<String>('__studio_backdrop__'),
                        color: bg,
                      ),
                    _buildSlotLayer(
                      slotKey: activeKey,
                      dx: _dragPx,
                      bg: bg,
                      shadowAlpha:
                          (isDark ? 0.36 : 0.10) * (1.0 - dragProgress * 0.5),
                      dimAlpha: 0,
                      ignorePointer: false,
                      child: widget.child,
                    ),
                  ];
                } else if (_previousChild != null && _slideCtrl.value < 1.0) {
                  final t = Curves.easeOutCubic.transform(_slideCtrl.value);
                  var prevKey = _slotKeyFor(_previousChild!);
                  if (prevKey == activeKey) {
                    prevKey = _slotKeyFor(_previousChild!, prefix: 'prev');
                  }
                  if (bg == Colors.transparent) {
                    // Both slots share the workspace canvas. Fade out the
                    // old content before painting the new content over it.
                    const handoff = 0.27;
                    final progress = _slideCtrl.value;
                    final leaving = const Interval(0, handoff,
                        curve: Curves.easeOut).transform(progress);
                    final entering = const Interval(handoff, 1,
                        curve: Curves.easeOutSine).transform(progress);
                    layers = [
                      _buildSlotLayer(
                        slotKey: prevKey,
                        dx: 0,
                        bg: bg,
                        shadowAlpha: 0,
                        dimAlpha: 0,
                        ignorePointer: true,
                        opacity: 1 - leaving,
                        child: _previousChild!,
                      ),
                      _buildSlotLayer(
                        slotKey: activeKey,
                        dx: 0,
                        bg: bg,
                        shadowAlpha: 0,
                        dimAlpha: 0,
                        ignorePointer: entering == 0,
                        opacity: entering,
                        child: widget.child,
                      ),
                    ];
                  } else if (_animForward) {
                    // Push: previous shifts subtly left & dims; new slides in from right (1.0 -> 0.0).
                    // Both keep identical slot ancestor chains -> ZERO remount/flicker on completion!
                    layers = [
                      _buildSlotLayer(
                        slotKey: prevKey,
                        dx: -_dragWidth * 0.08 * t,
                        bg: bg,
                        shadowAlpha: 0,
                        dimAlpha: (isDark ? 0.18 : 0.06) * t,
                        ignorePointer: true,
                        child: _previousChild!,
                      ),
                      _buildSlotLayer(
                        slotKey: activeKey,
                        dx: _dragWidth * (1.0 - t),
                        bg: bg,
                        shadowAlpha: (isDark ? 0.36 : 0.10) * t,
                        dimAlpha: 0,
                        ignorePointer: false,
                        child: widget.child,
                      ),
                    ];
                  } else {
                    // Pop: returning page rises from -0.08 -> 0.0; exiting page glides away 0.0 -> 1.0 on top!
                    layers = [
                      _buildSlotLayer(
                        slotKey: activeKey,
                        dx: -_dragWidth * 0.08 * (1.0 - t),
                        bg: bg,
                        shadowAlpha: 0,
                        dimAlpha: (isDark ? 0.18 : 0.06) * (1.0 - t),
                        ignorePointer: false,
                        child: widget.child,
                      ),
                      _buildSlotLayer(
                        slotKey: prevKey,
                        dx: _dragWidth * t,
                        bg: bg,
                        shadowAlpha: (isDark ? 0.36 : 0.10) * (1.0 - t),
                        dimAlpha: 0,
                        ignorePointer: true,
                        child: _previousChild!,
                      ),
                    ];
                  }
                } else {
                  // At rest: SAME invariant Stack + _buildSlotLayer(activeKey) so
                  // widget.child's Element & State are 100% preserved across push/rest/drag!
                  layers = [
                    _buildSlotLayer(
                      slotKey: activeKey,
                      dx: 0,
                      bg: bg,
                      shadowAlpha: 0,
                      dimAlpha: 0,
                      ignorePointer: false,
                      child: widget.child,
                    ),
                  ];
                }

                return Stack(
                  fit: StackFit.expand,
                  children: layers,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Subtle loading indicator that stays quiet for the first [delay] (default
/// 180ms) so fast local loopback loads NEVER flash a jarring spinner mid-slide!
class StudioDelayedSpinner extends StatefulWidget {
  const StudioDelayedSpinner({
    super.key,
    this.delay = const Duration(milliseconds: 180),
    this.padding = const EdgeInsets.symmetric(vertical: 48),
  });

  final Duration delay;
  final EdgeInsetsGeometry padding;

  @override
  State<StudioDelayedSpinner> createState() => _StudioDelayedSpinnerState();
}

class _StudioDelayedSpinnerState extends State<StudioDelayedSpinner> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: widget.padding,
      child: Center(
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 140),
          opacity: _visible ? 1.0 : 0.0,
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tokens.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Inherited N-level navigation scope inside System Settings so ANY category
/// or sub-view can push a clean 3rd/4th-level page (choice list, input form,
/// reading view, or multi-level Scope selector) with 100% opaque slide animation,
/// OR open a spacious, UI-consistent modal dialog for short input edits on Desktop!
class StudioSettingsNavScope extends InheritedWidget {
  const StudioSettingsNavScope({
    super.key,
    required this.isDesktop,
    required this.pushPage,
    required this.popPage,
    required this.popCount,
    required super.child,
  });

  final bool isDesktop;
  final void Function({
    required String title,
    required WidgetBuilder builder,
  }) pushPage;
  final VoidCallback popPage;
  final void Function(int count) popCount;

  static StudioSettingsNavScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<StudioSettingsNavScope>();
  }

  /// Adaptive Settings input editor:
  /// - Desktop (`isDesktop == true`): opens a spacious, UI-consistent modal dialog!
  /// - Mobile / narrow (`isDesktop == false`): pushes a 3rd-level full-page form!
  Future<void> openFormEditor(
    BuildContext context, {
    required String title,
    String? sectionTitle,
    String? description,
    required List<StudioFormFieldSpec> fields,
    required String saveLabel,
    String? cancelLabel,
    String? Function(Map<String, String> values)? validator,
    required Future<void> Function(Map<String, String> values) onSave,
    bool saveInDialog = false,
    String? destructiveActionLabel,
    Future<void> Function()? onDestructiveAction,
  }) async {
    cancelLabel ??= context.tr('common.cancel');
    if (isDesktop) {
      final res = await showStudioFormDialog(
        context,
        title: title,
        description: description,
        fields: fields,
        cancelLabel: cancelLabel,
        confirmLabel: saveLabel,
        validator: validator,
        onSubmit: saveInDialog ? onSave : null,
        destructiveActionLabel: destructiveActionLabel,
        onDestructiveAction: onDestructiveAction,
      );
      if (res != null && !saveInDialog) {
        await onSave(res);
      }
      return;
    }
    pushPage(
      title: title,
      builder: (_) => StudioSettingsFormPage(
        sectionTitle: sectionTitle,
        footer: description,
        fields: fields,
        saveLabel: saveLabel,
        validator: validator,
        onSave: onSave,
        destructiveActionLabel: destructiveActionLabel,
        onDestructiveAction: onDestructiveAction,
      ),
    );
  }

  @override
  bool updateShouldNotify(covariant StudioSettingsNavScope oldWidget) =>
      oldWidget.isDesktop != isDesktop;
}

/// Option entry for [StudioSettingsChoicePage].
class StudioChoiceOption<T> {
  const StudioChoiceOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
}

/// 3rd-level full-page radio/check option picker matching QQ NT「验证方式」:
/// lists every option in a pure-white borderless card with a crisp checkmark `✓`
/// on the selected item.
class StudioSettingsChoicePage<T> extends StatefulWidget {
  const StudioSettingsChoicePage({
    super.key,
    this.sectionTitle,
    this.footer,
    required this.selectedValue,
    required this.options,
    required this.onSelected,
    this.popOnSelect = true,
  });

  final String? sectionTitle;
  final String? footer;
  final T selectedValue;
  final List<StudioChoiceOption<T>> options;
  final Future<void> Function(T value) onSelected;
  final bool popOnSelect;

  @override
  State<StudioSettingsChoicePage<T>> createState() =>
      _StudioSettingsChoicePageState<T>();
}

class _StudioSettingsChoicePageState<T>
    extends State<StudioSettingsChoicePage<T>> {
  late T _current;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _current = widget.selectedValue;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return StudioGroupedSection(
      title: widget.sectionTitle,
      footer: widget.footer,
      children: [
        for (final opt in widget.options)
          StudioGroupedRow(
            leading: opt.leading,
            title: opt.label,
            subtitle: opt.subtitle,
            trailing: _current == opt.value
                ? Icon(LucideIcons.check, size: 18, color: tokens.primary)
                : const SizedBox(width: 18),
            onTap: _saving
                ? null
                : () async {
                    final nav = StudioSettingsNavScope.maybeOf(context);
                    setState(() {
                      _current = opt.value;
                      _saving = true;
                    });
                    var succeeded = false;
                    try {
                      await widget.onSelected(opt.value);
                      succeeded = true;
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                    if (mounted && succeeded && widget.popOnSelect) {
                      nav?.popPage();
                    }
                  },
          ),
      ],
    );
  }
}

class StudioFieldLabel extends StatelessWidget {
  const StudioFieldLabel(this.text, {super.key, required this.style, this.suffix});

  final String text;
  final TextStyle style;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final label = Text(text, style: style);
    if (suffix == null) return label;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [Flexible(child: label), suffix!],
    );
  }
}

/// Field descriptor shared by [StudioSettingsFormPage] and [showStudioFormDialog].
class StudioFormFieldSpec {
  const StudioFormFieldSpec({
    required this.key,
    required this.label,
    this.labelSuffix,
    this.belowField,
    this.initialValue = '',
    this.hintText,
    this.keyboardType,
    this.monospace = false,
    this.maxLines = 1,
    this.isSecret = false,
    this.maxLength,
    this.autofocus = false,
    this.restore,
  });

  final String key;
  final String label;
  final Widget? labelSuffix;
  final Widget? belowField;
  final String initialValue;
  final String? hintText;
  final TextInputType? keyboardType;
  final bool monospace;
  final int maxLines;
  final bool isSecret;
  final int? maxLength;
  final bool autofocus;
  final ({String label, Future<String?> Function() apply})? restore;
}

/// 3rd-level full-page input editor for Settings (mobile & desktop right pane).
/// Owns all [TextEditingController]s inside its [State] and disposes them cleanly
/// in [State.dispose] — zero premature-dispose crashes!
class StudioSettingsFormPage extends StatefulWidget {
  const StudioSettingsFormPage({
    super.key,
    this.sectionTitle,
    this.footer,
    required this.fields,
    required this.saveLabel,
    this.validator,
    required this.onSave,
    this.popOnSave = true,
    this.destructiveActionLabel,
    this.onDestructiveAction,
  });

  final String? sectionTitle;
  final String? footer;
  final List<StudioFormFieldSpec> fields;
  final String saveLabel;
  final String? Function(Map<String, String> values)? validator;
  final Future<void> Function(Map<String, String> values) onSave;
  final bool popOnSave;
  final String? destructiveActionLabel;
  final Future<void> Function()? onDestructiveAction;

  @override
  State<StudioSettingsFormPage> createState() => _StudioSettingsFormPageState();
}

class _StudioSettingsFormPageState extends State<StudioSettingsFormPage> {
  final Map<String, TextEditingController> _ctrls = {};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      _ctrls[f.key] = f.isSecret
          ? ObscuringTextEditingController(text: f.initialValue)
          : TextEditingController(text: f.initialValue);
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> _collect() => {
        for (final f in widget.fields)
          f.key: f.isSecret ? _ctrls[f.key]!.text : _ctrls[f.key]!.text.trim(),
      };

  Future<void> _submit() async {
    if (_saving) return;
    final values = _collect();
    final err = widget.validator?.call(values);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final nav = StudioSettingsNavScope.maybeOf(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(values);
      if (!mounted) return;
      if (widget.popOnSave) {
        nav?.popPage();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runDestructive() {
    if (widget.onDestructiveAction == null) return Future<void>.value();
    final nav = StudioSettingsNavScope.maybeOf(context);
    return _runFieldAction(() async {
      await widget.onDestructiveAction!();
      if (mounted) nav?.popPage();
    });
  }

  Future<void> _restoreField(StudioFormFieldSpec field) =>
      _runFieldAction(() async {
        final value = await field.restore!.apply();
        if (mounted && value != null) _ctrls[field.key]!.text = value;
      });

  Future<void> _runFieldAction(Future<void> Function() action) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fieldFill =
        isDark ? const Color(0xFF232631) : const Color(0xFFF6F7F9);
    final fieldBorder =
        isDark ? const Color(0xFF323646) : const Color(0xFFE3E5EA);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: widget.sectionTitle,
          footer: widget.footer,
          children: [
            for (final f in widget.fields)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StudioFieldLabel(
                      f.label,
                      suffix: f.labelSuffix,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: tokens.mutedForeground,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (f.isSecret)
                      SecretTextField(
                        controller: _ctrls[f.key]!
                            as ObscuringTextEditingController,
                        maxLength: f.maxLength ?? 64,
                        hintText: f.hintText,
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        onSubmitted: (_) => _submit(),
                      )
                    else
                      TextField(
                        controller: _ctrls[f.key],
                        autofocus: f.autofocus,
                        maxLines: f.maxLines,
                        keyboardType: f.keyboardType,
                        style: TextStyle(
                          fontSize: 14,
                          fontFamily: f.monospace ? 'monospace' : null,
                        ),
                        decoration: InputDecoration(
                          hintText: f.hintText,
                          filled: true,
                          fillColor: fieldFill,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(tokens.r(10)),
                            borderSide: BorderSide(color: fieldBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(tokens.r(10)),
                            borderSide: BorderSide(
                              color: tokens.primary,
                              width: 1.4,
                            ),
                          ),
                        ),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        onSubmitted: f.maxLines == 1 ? (_) => _submit() : null,
                      ),
                    ?f.belowField,
                    if (f.restore case final restore?) ...[
                      const SizedBox(height: 8),
                      _StudioFormRestoreButton(
                        label: restore.label,
                        onPressed: _saving ? null : () => _restoreField(f),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: tokens.destructive),
            ),
          ),
        ],
        const SizedBox(height: 18),
        V2Button(
          fullWidth: true,
          label: widget.saveLabel,
          onPressed: _saving ? null : _submit,
        ),
        if (widget.destructiveActionLabel != null &&
            widget.onDestructiveAction != null) ...[
          const SizedBox(height: 14),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.destructive,
                ),
                title: widget.destructiveActionLabel!,
                tintColor: tokens.destructive,
                onTap: _saving ? null : _runDestructive,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Crash-proof, spacious, UI-consistent multi-field modal dialog (Desktop).
/// Owns ALL [TextEditingController]s inside its own [State] and disposes them
/// ONLY in [State.dispose] (after exit animation), preventing `_dependents.isEmpty`
/// assertions when clicking Cancel / 放弃!
Future<Map<String, String>?> showStudioFormDialog(
  BuildContext context, {
  required String title,
  String? description,
  required List<StudioFormFieldSpec> fields,
  String? cancelLabel,
  String? confirmLabel,
  String? Function(Map<String, String> values)? validator,
  Future<void> Function(Map<String, String> values)? onSubmit,
  String? destructiveActionLabel,
  Future<void> Function()? onDestructiveAction,
}) {
  // Captured by the dialog builder below, where promotion does not reach.
  final cancel = cancelLabel ?? context.tr('common.cancel');
  final confirm = confirmLabel ?? context.tr('common.save');
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => _StudioFormDialog(
      title: title,
      description: description,
      fields: fields,
      cancelLabel: cancel,
      confirmLabel: confirm,
      validator: validator,
      onSubmit: onSubmit,
      destructiveActionLabel: destructiveActionLabel,
      onDestructiveAction: onDestructiveAction,
    ),
  );
}

class _StudioFormDialog extends StatefulWidget {
  const _StudioFormDialog({
    required this.title,
    this.description,
    required this.fields,
    required this.cancelLabel,
    required this.confirmLabel,
    this.validator,
    this.onSubmit,
    this.destructiveActionLabel,
    this.onDestructiveAction,
  });

  final String title;
  final String? description;
  final List<StudioFormFieldSpec> fields;
  final String cancelLabel;
  final String confirmLabel;
  final String? Function(Map<String, String> values)? validator;
  final Future<void> Function(Map<String, String> values)? onSubmit;
  final String? destructiveActionLabel;
  final Future<void> Function()? onDestructiveAction;

  @override
  State<_StudioFormDialog> createState() => _StudioFormDialogState();
}

class _StudioFormDialogState extends State<_StudioFormDialog> {
  final Map<String, TextEditingController> _ctrls = {};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      _ctrls[f.key] = f.isSecret
          ? ObscuringTextEditingController(text: f.initialValue)
          : TextEditingController(text: f.initialValue);
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final values = {
      for (final f in widget.fields)
        f.key: f.isSecret ? _ctrls[f.key]!.text : _ctrls[f.key]!.text.trim(),
    };
    final err = widget.validator?.call(values);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final submit = widget.onSubmit;
    if (submit != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await submit(values);
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = e.toString();
          });
        }
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(values);
  }

  Future<void> _runDestructive() {
    if (widget.onDestructiveAction == null) return Future<void>.value();
    final navigator = Navigator.of(context);
    return _runFieldAction(() async {
      await widget.onDestructiveAction!();
      if (mounted) navigator.pop();
    });
  }

  Future<void> _restoreField(StudioFormFieldSpec field) =>
      _runFieldAction(() async {
        final value = await field.restore!.apply();
        if (mounted && value != null) _ctrls[field.key]!.text = value;
      });

  Future<void> _runFieldAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg =
        isDark ? const Color(0xFF1C1F28) : const Color(0xFFFFFFFF);
    final fieldFill =
        isDark ? const Color(0xFF242834) : const Color(0xFFF6F7F9);
    final fieldBorder =
        isDark ? const Color(0xFF34394A) : const Color(0xFFE3E5EA);

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 480),
        child: Container(
          decoration: BoxDecoration(
            color: dialogBg,
            borderRadius: BorderRadius.circular(tokens.r(16)),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF2D3140)
                  : const Color(0xFFE6E8EE),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.14),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Spacious title bar + subtle close X
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.foreground,
                      ),
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              if (widget.description != null &&
                  widget.description!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  widget.description!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: tokens.mutedForeground,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              for (final (i, field) in widget.fields.indexed) ...[
                if (i > 0) const SizedBox(height: 16),
                StudioFieldLabel(
                  field.label,
                  suffix: field.labelSuffix,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: tokens.foreground.withValues(alpha: 0.82),
                  ),
                ),
                const SizedBox(height: 8),
                if (widget.fields[i].isSecret)
                  SecretTextField(
                    controller: _ctrls[widget.fields[i].key]!
                        as ObscuringTextEditingController,
                    maxLength: widget.fields[i].maxLength ?? 64,
                    hintText: widget.fields[i].hintText,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _confirm(),
                  )
                else
                  TextField(
                    controller: _ctrls[widget.fields[i].key],
                    autofocus: widget.fields[i].autofocus || i == 0,
                    maxLines: widget.fields[i].maxLines,
                    keyboardType: widget.fields[i].keyboardType,
                    style: TextStyle(
                      fontSize: 14,
                      fontFamily:
                          widget.fields[i].monospace ? 'monospace' : null,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.fields[i].hintText,
                      filled: true,
                      fillColor: fieldFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                        borderSide: BorderSide(color: fieldBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(tokens.r(10)),
                        borderSide: BorderSide(
                          color: tokens.primary,
                          width: 1.4,
                        ),
                      ),
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: widget.fields[i].maxLines == 1 &&
                            i == widget.fields.length - 1
                        ? (_) => _confirm()
                        : null,
                  ),
                ?field.belowField,
                if (field.restore case final restore?) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _StudioFormRestoreButton(
                      label: restore.label,
                      onPressed: _busy ? null : () => _restoreField(field),
                    ),
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 13, color: tokens.destructive),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  if (widget.destructiveActionLabel != null &&
                      widget.onDestructiveAction != null)
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.md,
                      destructiveText: true,
                      icon: LucideIcons.trash2,
                      label: widget.destructiveActionLabel,
                      onPressed: _busy ? null : _runDestructive,
                    ),
                  const Spacer(),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 86),
                    child: V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.md,
                      label: widget.cancelLabel,
                      onPressed:
                          _busy ? null : () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 92),
                    child: V2Button(
                      size: V2ButtonSize.md,
                      label: widget.confirmLabel,
                      onPressed: _busy ? null : _confirm,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioFormRestoreButton extends StatelessWidget {
  const _StudioFormRestoreButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = AppTokens.of(context).foreground;
    return V2Button(
      variant: V2ButtonVariant.outline,
      size: V2ButtonSize.sm,
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(
            'assets/svg/icons/restore.svg',
            width: 14,
            height: 14,
            colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Safe single-field input dialog backed by [_StudioFormDialog].
Future<String?> showStudioInputDialog(
  BuildContext context, {
  required String title,
  String? description,
  String? fieldLabel,
  String? hintText,
  String initialValue = '',
  String? cancelLabel,
  String? confirmLabel,
  TextInputType? keyboardType,
  bool monospace = false,
  int maxLines = 1,
  String? Function(String value)? validator,
}) async {
  final res = await showStudioFormDialog(
    context,
    title: title,
    description: description,
    cancelLabel: cancelLabel,
    confirmLabel: confirmLabel,
    fields: [
      StudioFormFieldSpec(
        key: 'v',
        label: fieldLabel ?? title,
        initialValue: initialValue,
        hintText: hintText,
        keyboardType: keyboardType,
        monospace: monospace,
        maxLines: maxLines,
        autofocus: true,
      ),
    ],
    validator: validator == null ? null : (m) => validator(m['v'] ?? ''),
  );
  return res?['v'];
}

/// Strictly sequential Fade-Through switcher for desktop category/tab panes:
/// outgoing content reaches opacity 0.0 BEFORE incoming content begins fading
/// in — mathematically impossible for text from two views to overlap!
class StudioFadeThroughSwitcher extends StatelessWidget {
  const StudioFadeThroughSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 190),
  });

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final targetKey = child.key;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topLeft,
        children: [
          ...previousChildren,
          ?currentChild,
        ],
      ),
      transitionBuilder: (w, animation) {
        final isIncoming = w.key == targetKey;
        if (!isIncoming) {
          final fadeOut = Tween<double>(begin: 0.0, end: 1.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: const Interval(0.65, 1.0, curve: Curves.easeOut),
            ),
          );
          return FadeTransition(opacity: fadeOut, child: w);
        }
        final fadeIn = Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: const Interval(0.38, 1.0, curve: Curves.easeOutCubic),
          ),
        );
        return FadeTransition(opacity: fadeIn, child: w);
      },
      child: child,
    );
  }
}

/// Tactile Apple / Linear segmented pill control.
/// Standardized at `36px` height so it aligns cleanly on the exact same baseline
/// as [StudioSearchField], [V2Select], and [V2Button] inside [StudioFilterToolbar].
class StudioSegmentedControl<T> extends StatelessWidget {
  const StudioSegmentedControl({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.height = 36,
    this.segmentPadding = 12,
  });

  final T value;
  final List<V2SelectOption<T>> options;
  final ValueChanged<T> onChanged;
  final double height;
  final double segmentPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.tonalFill,
        borderRadius: BorderRadius.circular(tokens.r(9)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              _SegmentButton<T>(
                option: opt,
                selected: opt.value == value,
                onTap: () => onChanged(opt.value),
                horizontalPadding: segmentPadding,
              ),
          ],
        ),
      ),
    );
  }
}

class _SegmentButton<T> extends StatelessWidget {
  const _SegmentButton({
    required this.option,
    required this.selected,
    required this.onTap,
    required this.horizontalPadding,
  });

  final V2SelectOption<T> option;
  final bool selected;
  final VoidCallback onTap;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = tokens.railActive;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          selected: selected,
          button: true,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? activeBg : activeBg.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(tokens.r(7)),
              boxShadow: selected && !isDark
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (option.leading != null) ...[
                  option.leading!,
                  const SizedBox(width: 5),
                ],
                Text(
                  option.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? tokens.foreground : tokens.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean custom rounded checkbox (zero giant Material circular hover ripple!).
class StudioCheckbox extends StatefulWidget {
  const StudioCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 18,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final double size;

  @override
  State<StudioCheckbox> createState() => _StudioCheckboxState();
}

class _StudioCheckboxState extends State<StudioCheckbox> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final enabled = widget.onChanged != null;
    final checked = widget.value;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => widget.onChanged!(!checked) : null,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: checked
                  ? tokens.primary
                  : (_hovered
                      ? tokens.primary.withValues(alpha: 0.08)
                      : tokens.primary.withValues(alpha: 0)),
              borderRadius: BorderRadius.circular(tokens.r(5)),
              border: Border.all(
                color: checked
                    ? tokens.primary
                    : (_hovered ? tokens.primary.withValues(alpha: 0.7) : tokens.input),
                width: 1.4,
              ),
            ),
            alignment: Alignment.center,
            child: checked
                ? Icon(
                    LucideIcons.check,
                    size: widget.size * 0.72,
                    color: tokens.primaryForeground,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Smoothly animated right-edge floating overlay drawer with synced scrim fade
/// AND full exit slide retention (`_lastChild` stays alive until dismissed so
/// closing never flashes or vanishes instantaneously!).
class StudioAnimatedOverlayDrawer extends StatefulWidget {
  const StudioAnimatedOverlayDrawer({
    super.key,
    required this.visible,
    required this.onDismiss,
    required this.child,
    this.insetTop = 6,
    this.insetRight = 10,
    this.insetBottom = 10,
    this.duration = const Duration(milliseconds: 220),
  });

  final bool visible;
  final VoidCallback onDismiss;
  final Widget? child;
  final double insetTop;
  final double insetRight;
  final double insetBottom;
  final Duration duration;

  @override
  State<StudioAnimatedOverlayDrawer> createState() =>
      _StudioAnimatedOverlayDrawerState();
}

class _StudioAnimatedOverlayDrawerState
    extends State<StudioAnimatedOverlayDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;
  Widget? _lastChild;

  @override
  void initState() {
    super.initState();
    _lastChild = widget.child;
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.visible ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted) {
          setState(() => _lastChild = null);
        }
      });
    _curved = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void didUpdateWidget(covariant StudioAnimatedOverlayDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && widget.child != null) {
      _lastChild = widget.child;
    }
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeChild =
        widget.visible ? (widget.child ?? _lastChild) : _lastChild;
    if (activeChild == null || (!widget.visible && _ctrl.isDismissed)) {
      return const SizedBox.shrink();
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: _curved,
      child: activeChild,
      builder: (context, drawerChild) {
        final v = _curved.value;
        if (v <= 0.001) return const SizedBox.shrink();
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              ignoring: !widget.visible,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onDismiss,
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (isDark ? 0.26 : 0.08) * v,
                  ),
                ),
              ),
            ),
            Positioned(
              top: widget.insetTop,
              right: widget.insetRight,
              bottom: widget.insetBottom,
              child: IgnorePointer(
                ignoring: !widget.visible,
                child: FractionalTranslation(
                  translation: Offset(1.06 * (1.0 - v), 0),
                  child: Opacity(
                    opacity: (v * 1.2).clamp(0.0, 1.0),
                    child: drawerChild,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Uniform `36px` tonal search input styled in the exact same `#F2F3F5` / `#1F222C`
/// surface language as [StudioSegmentedControl] and tonal [V2Select].
class StudioSearchField extends StatefulWidget {
  const StudioSearchField({
    super.key,
    required this.controller,
    this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.height = 36,
    this.width,
  });

  final TextEditingController controller;
  /// Placeholder; the localized "Search…" when null.
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final double height;
  final double? width;

  @override
  State<StudioSearchField> createState() => _StudioSearchFieldState();
}

class _StudioSearchFieldState extends State<StudioSearchField> {
  final FocusNode _focus = FocusNode();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant StudioSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  void _onFocus() {
    if (mounted) setState(() => _focused = _focus.hasFocus);
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final baseBg = tokens.tonalFill;
    final hoverBg = tokens.tonalHover;
    final focusBg = tokens.card;
    final hasText = widget.controller.text.isNotEmpty;

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Container(
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _focused ? focusBg : (_hovered ? hoverBg : baseBg),
            borderRadius: BorderRadius.circular(tokens.r(9)),
            border: Border.all(
              color: _focused
                  ? tokens.primary.withValues(alpha: 0.72)
                  : tokens.primary.withValues(alpha: 0),
              width: 1.2,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.search,
                size: 14.5,
                color: _focused ? tokens.primary : tokens.mutedForeground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.25,
                    color: tokens.foreground,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hintText ??
                        context.tr('app_native.ui.v2_ui.search'),
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: tokens.mutedForeground.withValues(alpha: 0.85),
                    ),
                    filled: false,
                    fillColor: Colors.transparent,
                    hoverColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (hasText)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    widget.controller.clear();
                    widget.onChanged?.call('');
                    widget.onClear?.call();
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      LucideIcons.x,
                      size: 14,
                      color: tokens.mutedForeground,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified, strictly uniform `36px`-tall responsive filter & tab bar for Data
/// Management and Extensions views. Eliminates uneven multi-height `Wrap` rows.
class StudioFilterToolbar extends StatelessWidget {
  const StudioFilterToolbar({
    super.key,
    this.tabs,
    this.search,
    this.filters = const [],
    this.trailing = const [],
  });

  final Widget? tabs;
  final Widget? search;
  final List<Widget> filters;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final hasRightControls =
            search != null || filters.isNotEmpty || trailing.isNotEmpty;

        // Single-row desktop toolbar when width allows every 36px control on one baseline.
        final singleRowThreshold =
            (tabs != null ? 240 : 0) +
                (search != null ? 220 : 0) +
                filters.length * 145 +
                trailing.length * 100;
        if (maxW >= singleRowThreshold.clamp(680, 980)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ?tabs,
              if (tabs != null && hasRightControls) const SizedBox(width: 12),
              if (search != null)
                Expanded(
                  child: Align(
                    alignment: tabs != null
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: tabs != null ? 280 : 340,
                      ),
                      child: search!,
                    ),
                  ),
                )
              else if (tabs != null && (filters.isNotEmpty || trailing.isNotEmpty))
                const Spacer(),
              for (final f in filters) ...[
                const SizedBox(width: 8),
                f,
              ],
              for (final act in trailing) ...[
                const SizedBox(width: 8),
                act,
              ],
            ],
          );
        }

        // Balanced 2-tier layout for medium/narrow viewports (still strictly 36px per row).
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tabs != null || trailing.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (tabs != null) Flexible(child: tabs!),
                  if (tabs != null && trailing.isNotEmpty) const Spacer(),
                  for (var i = 0; i < trailing.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    trailing[i],
                  ],
                ],
              ),
            if ((tabs != null || trailing.isNotEmpty) &&
                (search != null || filters.isNotEmpty))
              const SizedBox(height: 10),
            if (search != null && filters.isNotEmpty && maxW >= 520)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: search!),
                  for (final f in filters) ...[
                    const SizedBox(width: 8),
                    f,
                  ],
                ],
              )
            else ...[
              ?search,
              if (search != null && filters.isNotEmpty)
                const SizedBox(height: 8),
              if (filters.isNotEmpty)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < filters.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: filters[i]),
                    ],
                  ],
                ),
            ],
          ],
        );
      },
    );
  }
}

/// Smoothly slides and expands a desktop right-side contextual panel in/out
/// (240ms easeOutCubic width expansion + slide from right + fade) while
/// keeping the last child mounted during exit so it glides back out cleanly
/// instead of appearing or vanishing instantaneously.
class StudioAnimatedSidePanel extends StatefulWidget {
  const StudioAnimatedSidePanel({
    super.key,
    required this.visible,
    required this.width,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
  });

  final bool visible;
  final double width;
  final Widget? child;
  final Duration duration;

  @override
  State<StudioAnimatedSidePanel> createState() =>
      _StudioAnimatedSidePanelState();
}

class _StudioAnimatedSidePanelState extends State<StudioAnimatedSidePanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;
  Widget? _lastChild;

  @override
  void initState() {
    super.initState();
    _lastChild = widget.child;
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.visible ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted) {
          setState(() => _lastChild = null);
        }
      });
    _curved = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant StudioAnimatedSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && widget.child != null) {
      _lastChild = widget.child;
    }
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.visible ? (widget.child ?? _lastChild) : _lastChild;
    if (activeChild == null || (!widget.visible && _ctrl.isDismissed)) {
      return const SizedBox.shrink();
    }
    return AnimatedBuilder(
      animation: _curved,
      builder: (context, child) {
        final v = _curved.value;
        if (v <= 0.001) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: v,
            child: Opacity(
              opacity: (v * 1.15).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset((1.0 - v) * 28.0, 0),
                child: SizedBox(width: widget.width, child: child),
              ),
            ),
          ),
        );
      },
      child: activeChild,
    );
  }
}

/// Docked right-hand contextual inspector drawer (AppFlowy / Linear style).
class StudioInspectorPanel extends StatelessWidget {
  const StudioInspectorPanel({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    required this.onClose,
    required this.child,
    this.footer,
    this.width = 360,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback onClose;
  final Widget child;
  final Widget? footer;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(left: BorderSide(color: tokens.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.foreground,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: LucideIcons.x,
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.hairline),
          Expanded(child: child),
          if (footer != null) ...[
            Divider(height: 1, color: tokens.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: footer!,
            ),
          ],
        ],
      ),
    );
  }
}

enum V2BadgeVariant {
  primary,
  secondary,
  outline,
  success,
  warning,
  info,
  danger,
  neutral,
}

class V2Badge extends StatelessWidget {
  const V2Badge({
    super.key,
    required this.label,
    this.variant = V2BadgeVariant.neutral,
    this.icon,
    this.mono = false,
    this.fontSize = 11,
    this.dot = false,
  });

  final String label;
  final V2BadgeVariant variant;
  final IconData? icon;
  final bool mono;
  final double fontSize;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (Color bg, Color fg, Color border) = switch (variant) {
      V2BadgeVariant.primary => (
          tokens.primary.withValues(alpha: isDark ? 0.22 : 0.12),
          tokens.primary,
          Colors.transparent,
        ),
      V2BadgeVariant.secondary => (
          tokens.secondary,
          tokens.secondaryForeground,
          Colors.transparent,
        ),
      V2BadgeVariant.outline => (
          Colors.transparent,
          tokens.foreground,
          tokens.hairline,
        ),
      V2BadgeVariant.success => (
          tokens.success.withValues(alpha: isDark ? 0.18 : 0.11),
          isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
          Colors.transparent,
        ),
      V2BadgeVariant.warning => (
          tokens.warning.withValues(alpha: isDark ? 0.18 : 0.12),
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          Colors.transparent,
        ),
      V2BadgeVariant.info => (
          tokens.info.withValues(alpha: isDark ? 0.18 : 0.11),
          isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
          Colors.transparent,
        ),
      V2BadgeVariant.danger => (
          tokens.destructive.withValues(alpha: isDark ? 0.20 : 0.11),
          isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
          Colors.transparent,
        ),
      V2BadgeVariant.neutral => (
          tokens.muted,
          tokens.mutedForeground,
          Colors.transparent,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: border == Colors.transparent ? null : Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: fontSize + 1, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: fg,
                fontFamily: mono ? 'monospace' : null,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum V2ButtonVariant { primary, outline, secondary, ghost, destructive }

enum V2ButtonSize { sm, md, icon }

class V2Button extends StatefulWidget {
  const V2Button({
    super.key,
    required this.onPressed,
    this.label,
    this.icon,
    this.trailingIcon,
    this.child,
    this.variant = V2ButtonVariant.primary,
    this.size = V2ButtonSize.md,
    this.fullWidth = false,
    this.destructiveText = false,
    this.loading = false,
    this.tooltip,
  });

  final VoidCallback? onPressed;
  final String? label;
  final IconData? icon;
  final IconData? trailingIcon;
  final Widget? child;
  final V2ButtonVariant variant;
  final V2ButtonSize size;
  final bool fullWidth;
  final bool destructiveText;
  final bool loading;
  final String? tooltip;

  @override
  State<V2Button> createState() => _V2ButtonState();
}

class _V2ButtonState extends State<V2Button> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null && !widget.loading;

    final (Color bg, Color hoverBg, Color fg, Color? border) =
        switch (widget.variant) {
      V2ButtonVariant.primary => (
          tokens.primary,
          tokens.primary.withValues(alpha: 0.88),
          tokens.primaryForeground,
          null,
        ),
      V2ButtonVariant.destructive => (
          tokens.destructive,
          tokens.destructive.withValues(alpha: 0.88),
          tokens.destructiveForeground,
          null,
        ),
      V2ButtonVariant.outline => (
          isDark ? tokens.surface : tokens.card,
          tokens.surfaceHover,
          widget.destructiveText ? tokens.destructive : tokens.foreground,
          tokens.input,
        ),
      V2ButtonVariant.secondary => (
          tokens.secondary,
          tokens.accent,
          widget.destructiveText ? tokens.destructive : tokens.foreground,
          null,
        ),
      V2ButtonVariant.ghost => (
          tokens.surfaceHover.withValues(alpha: 0),
          tokens.surfaceHover,
          widget.destructiveText ? tokens.destructive : tokens.foreground,
          null,
        ),
    };

    final double height = switch (widget.size) {
      V2ButtonSize.sm => 32,
      V2ButtonSize.md => 36,
      V2ButtonSize.icon => 32,
    };
    final double radius =
        widget.size == V2ButtonSize.sm ? tokens.r(7) : tokens.radiusLg;
    final EdgeInsets padding = switch (widget.size) {
      V2ButtonSize.sm => const EdgeInsets.symmetric(horizontal: 11),
      V2ButtonSize.md => const EdgeInsets.symmetric(horizontal: 14),
      V2ButtonSize.icon => EdgeInsets.zero,
    };
    final bool expandWidth =
        widget.size == V2ButtonSize.icon || widget.fullWidth;

    final content = widget.child ??
        Row(
          mainAxisSize: widget.fullWidth ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (widget.loading)
              SizedBox(
                width: widget.size == V2ButtonSize.sm ? 13 : 14,
                height: widget.size == V2ButtonSize.sm ? 13 : 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: fg,
                ),
              )
            else if (widget.icon != null)
              Icon(
                widget.icon,
                size: widget.size == V2ButtonSize.sm ? 14 : 15.5,
                color: fg,
              ),
            if ((widget.loading || widget.icon != null) && widget.label != null)
              const SizedBox(width: 6),
            if (widget.label != null)
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  widget.label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.size == V2ButtonSize.sm ? 12.5 : 13,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    height: 1.2,
                  ),
                ),
              ),
            if (widget.trailingIcon != null) ...[
              const SizedBox(width: 6),
              Icon(widget.trailingIcon, size: 13.5, color: fg),
            ],
          ],
        );

    Widget btn = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: enabled ? 1.0 : 0.45,
          child: SizedBox(
            height: height,
            width: widget.size == V2ButtonSize.icon
                ? height
                : (widget.fullWidth ? double.infinity : null),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: padding,
              alignment: expandWidth ? Alignment.center : null,
              decoration: BoxDecoration(
                color: (_hovered && enabled) ? hoverBg : bg,
                borderRadius: BorderRadius.circular(radius),
                border: border != null ? Border.all(color: border) : null,
              ),
              child: content,
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      btn = Tooltip(message: widget.tooltip!, child: btn);
    }
    return btn;
  }
}

/// Tactile Apple / Radix pill toggle switch.
class V2Switch extends StatelessWidget {
  const V2Switch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: enabled ? () => onChanged!(!value) : null,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: enabled ? 1.0 : 0.5,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOutCubic,
              width: 38,
              height: 21,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: value ? tokens.primary : tokens.input,
                borderRadius: BorderRadius.circular(999),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                alignment:
                    value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 2,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class V2SelectOption<T> {
  const V2SelectOption({
    required this.value,
    required this.label,
    this.leading,
  });

  final T value;
  final String label;
  final Widget? leading;
}

/// Base entry for AppFlowy-style floating popover menus.
sealed class StudioPopoverEntry<T> {
  const StudioPopoverEntry();
}

/// Non-interactive metadata header inside a [showStudioPopoverMenu].
class StudioPopoverHeader<T> extends StudioPopoverEntry<T> {
  const StudioPopoverHeader({
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.monoTitle = false,
  });

  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final bool monoTitle;
}

/// Hairline horizontal divider inside a [showStudioPopoverMenu].
class StudioPopoverDivider<T> extends StudioPopoverEntry<T> {
  const StudioPopoverDivider();
}

/// Inset rounded-7px hoverable action/option item inside a [showStudioPopoverMenu].
class StudioPopoverItem<T> extends StudioPopoverEntry<T> {
  const StudioPopoverItem({
    required this.value,
    required this.label,
    this.leading,
    this.icon,
    this.selected = false,
    this.destructive = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final Widget? leading;
  final IconData? icon;
  final bool selected;
  final bool destructive;
  final bool enabled;
}

/// Authentic AppFlowy / macOS floating popover menu:
/// - Instant subtle fade + 0.96→1.0 scale + 3px nudge (zero Android scroll-unroll!)
/// - `5px` outer padding + `7px` rounded inset hover/selected rows (matching AppFlowy)
/// - Automatically aligns flush with trigger edge and flips upward near screen bottom.
Future<T?> showStudioPopoverMenu<T>({
  required BuildContext context,
  required List<StudioPopoverEntry<T>> entries,
  double? width,
  double minWidth = 180,
  double maxHeight = 320,
  bool matchTriggerWidth = false,
  bool preferAbove = false,
  bool alignRight = false,
  Offset? anchorPosition,
  Widget? header,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final overlayBox =
      Overlay.of(context, rootOverlay: true).context.findRenderObject()
          as RenderBox?;
  if (overlayBox == null || (box == null && anchorPosition == null)) return null;

  final topLeft = anchorPosition != null
      ? overlayBox.globalToLocal(anchorPosition)
      : box!.localToGlobal(Offset.zero, ancestor: overlayBox);
  final triggerSize = anchorPosition != null ? Size.zero : box!.size;
  final screenSize = overlayBox.size;

  var menuW = width ??
      (matchTriggerWidth
          ? math.max(triggerSize.width, minWidth)
          : math.max(minWidth, 180.0));
  menuW = menuW.clamp(120.0, math.max(120.0, screenSize.width - 16.0));

  var estHeight = header == null ? 12.0 : 52.0;
  for (final e in entries) {
    if (e is StudioPopoverDivider<T>) {
      estHeight += 9.0;
    } else if (e is StudioPopoverHeader<T>) {
      estHeight += e.subtitle != null ? 44.0 : 28.0;
    } else {
      estHeight += 34.0;
    }
  }
  estHeight = math.min(estHeight, maxHeight);

  final spaceBelow = screenSize.height - (topLeft.dy + triggerSize.height) - 10;
  final spaceAbove = topLeft.dy - 10;
  final openAbove =
      preferAbove ? spaceAbove >= 80 : (spaceBelow < estHeight && spaceAbove > spaceBelow);

  double left = alignRight
      ? (topLeft.dx + triggerSize.width - menuW)
      : topLeft.dx;
  left = left.clamp(8.0, math.max(8.0, screenSize.width - menuW - 8.0));

  final double? top =
      openAbove ? null : (topLeft.dy + triggerSize.height + 5.0);
  final double? bottom =
      openAbove ? (screenSize.height - topLeft.dy + 5.0) : null;
  final availableMaxH = math.max(
    120.0,
    math.min(maxHeight, openAbove ? spaceAbove - 6 : spaceBelow - 6),
  );
  final scaleOrigin = openAbove
      ? (alignRight ? Alignment.bottomRight : Alignment.bottomLeft)
      : (alignRight ? Alignment.topRight : Alignment.topLeft);

  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierLabel: 'Dismiss menu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 115),
      reverseTransitionDuration: const Duration(milliseconds: 80),
      pageBuilder: (routeCtx, animation, _) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              width: menuW,
              child: AnimatedBuilder(
                animation: curved,
                builder: (ctx, child) {
                  final t = curved.value;
                  final dy = (openAbove ? 4.0 : -4.0) * (1.0 - t);
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: 0.965 + 0.035 * t,
                        alignment: scaleOrigin,
                        child: child,
                      ),
                    ),
                  );
                },
                child: _StudioPopoverSurface<T>(
                  entries: entries,
                  header: header,
                  maxHeight: availableMaxH,
                  onSelect: (val) => Navigator.of(routeCtx).pop(val),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _StudioPopoverSurface<T> extends StatelessWidget {
  const _StudioPopoverSurface({
    required this.entries,
    required this.maxHeight,
    required this.onSelect,
    this.header,
  });

  final List<StudioPopoverEntry<T>> entries;
  final double maxHeight;
  final ValueChanged<T> onSelect;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: tokens.popover,
          borderRadius: BorderRadius.circular(tokens.r(11)),
          border: Border.all(color: tokens.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.10),
              blurRadius: 22,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?header,
              for (final entry in entries)
                switch (entry) {
                  StudioPopoverHeader<T>() => Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: entry.monoTitle ? 'monospace' : null,
                              fontWeight: FontWeight.w500,
                              color: tokens.foreground,
                            ),
                          ),
                          if (entry.subtitle != null &&
                              entry.subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              entry.subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: entry.subtitleColor ??
                                    tokens.mutedForeground,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  StudioPopoverDivider<T>() => Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 5,
                      ),
                      child: Divider(height: 1, color: tokens.hairline),
                    ),
                  StudioPopoverItem<T>() => _StudioPopoverItemTile<T>(
                      entry: entry,
                      onTap: entry.enabled ? () => onSelect(entry.value) : null,
                    ),
                },
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioPopoverItemTile<T> extends StatefulWidget {
  const _StudioPopoverItemTile({
    required this.entry,
    required this.onTap,
  });

  final StudioPopoverItem<T> entry;
  final VoidCallback? onTap;

  @override
  State<_StudioPopoverItemTile<T>> createState() =>
      _StudioPopoverItemTileState<T>();
}

class _StudioPopoverItemTileState<T> extends State<_StudioPopoverItemTile<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final e = widget.entry;
    final hoverFill = e.destructive
        ? tokens.destructive.withValues(alpha: 0.08)
        : tokens.surfaceHover;
    final bg = _hovered
        ? hoverFill
        : (e.selected
            ? tokens.surfaceHover.withValues(alpha: 0.55)
            : hoverFill.withValues(alpha: 0));
    final fg = !e.enabled
        ? tokens.mutedForeground.withValues(alpha: 0.58)
        : e.destructive
        ? tokens.destructive
        : (e.selected ? tokens.foreground : tokens.popoverForeground);

    return MouseRegion(
      cursor: e.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: e.enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          height: 33,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(tokens.r(7)),
          ),
          child: Row(
            children: [
              if (e.leading != null) ...[
                e.leading!,
                const SizedBox(width: 9),
              ] else if (e.icon != null) ...[
                Icon(
                  e.icon,
                  size: 14.5,
                  color: !e.enabled || e.destructive
                      ? tokens.destructive
                      : tokens.mutedForeground,
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  e.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: e.selected ? FontWeight.w500 : FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
              if (e.selected) ...[
                const SizedBox(width: 8),
                Icon(LucideIcons.check, size: 14, color: tokens.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class V2Select<T> extends StatefulWidget {
  const V2Select({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width,
    this.height = 36,
    this.fontSize = 13,
    this.enabled = true,
    this.tonal = false,
  });

  final T value;
  final List<V2SelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final double? width;
  final double height;
  final double fontSize;
  final bool enabled;
  final bool tonal;

  @override
  State<V2Select<T>> createState() => _V2SelectState<T>();
}

class _V2SelectState<T> extends State<V2Select<T>> {
  bool _hovered = false;
  bool _open = false;

  Future<void> _openMenu() async {
    if (!widget.enabled || widget.onChanged == null || widget.options.isEmpty) {
      return;
    }
    setState(() => _open = true);
    final chosen = await showStudioPopoverMenu<T>(
      context: context,
      matchTriggerWidth: true,
      minWidth: widget.width ?? 160,
      entries: [
        for (final opt in widget.options)
          StudioPopoverItem<T>(
            value: opt.value,
            label: opt.label,
            leading: opt.leading,
            selected: opt.value == widget.value,
          ),
      ],
    );
    if (mounted) setState(() => _open = false);
    if (chosen != null) {
      widget.onChanged?.call(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.options.isEmpty) return const SizedBox.shrink();
    final tokens = AppTokens.of(context);
    final isEnabled = widget.enabled && widget.onChanged != null;
    final selected = widget.options.firstWhere(
      (o) => o.value == widget.value,
      orElse: () => widget.options.first,
    );

    final Color bgColor;
    final Color borderColor;
    if (widget.tonal) {
      bgColor = _open
          ? tokens.card
          : (_hovered && isEnabled ? tokens.tonalHover : tokens.tonalFill);
      borderColor = _open
          ? tokens.primary.withValues(alpha: 0.72)
          : tokens.primary.withValues(alpha: 0);
    } else {
      bgColor = (_hovered && isEnabled && !_open) ? tokens.surface : tokens.card;
      borderColor = _open
          ? tokens.ring
          : (_hovered && isEnabled
              ? tokens.mutedForeground.withValues(alpha: 0.4)
              : tokens.input);
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: MouseRegion(
        cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isEnabled ? _openMenu : null,
          child: Container(
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(
                tokens.r(widget.tonal ? 9 : 8),
              ),
              border: Border.all(
                color: borderColor,
                width: widget.tonal && _open ? 1.2 : 1,
              ),
            ),
            child: Row(
              children: [
                if (selected.leading != null) ...[
                  selected.leading!,
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    selected.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      fontWeight: FontWeight.w400,
                      color: isEnabled
                          ? tokens.foreground
                          : tokens.mutedForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronDown,
                  size: 14,
                  color: _open ? tokens.primary : tokens.mutedForeground,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlatformBadgeIcon extends StatelessWidget {
  const PlatformBadgeIcon({
    super.key,
    required this.platform,
    this.size = 16,
  });

  final String platform;
  final double size;

  @override
  Widget build(BuildContext context) {
    return PlatformSvgIcon(platform: platform, size: size);
  }
}

/// Miniature visual preview card for Theme Mode selection (macOS / Apple feel).
class StudioThemePreviewCard extends StatefulWidget {
  const StudioThemePreviewCard({
    super.key,
    required this.mode,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ThemeMode mode;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<StudioThemePreviewCard> createState() => _StudioThemePreviewCardState();
}

class _StudioThemePreviewCardState extends State<StudioThemePreviewCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 112,
              height: 70,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: widget.mode == ThemeMode.dark
                    ? const Color(0xFF0C0E13)
                    : const Color(0xFFF3F4F7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: widget.selected
                      ? tokens.primary
                      : (_hovered ? tokens.input : tokens.hairline),
                  width: widget.selected ? 2 : 1,
                ),
              ),
              child: widget.mode == ThemeMode.system
                  ? Row(
                      children: [
                        Expanded(child: _miniCanvas(dark: false)),
                        const SizedBox(width: 3),
                        Expanded(child: _miniCanvas(dark: true)),
                      ],
                    )
                  : _miniCanvas(dark: widget.mode == ThemeMode.dark),
            ),
            const SizedBox(height: 6),
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight:
                    widget.selected ? FontWeight.w600 : FontWeight.w400,
                color: widget.selected ? tokens.primary : tokens.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniCanvas({required bool dark}) {
    final railBg = dark ? const Color(0xFF12151C) : const Color(0xFFEAECEF);
    final canvasBg = dark ? const Color(0xFF181C26) : const Color(0xFFFFFFFF);
    final barColor = dark ? const Color(0xFF2B3142) : const Color(0xFFE3E6ED);
    return Row(
      children: [
        Container(
          width: 20,
          decoration: BoxDecoration(
            color: railBg,
            borderRadius: BorderRadius.circular(4),
          ),
          padding: const EdgeInsets.all(3),
          child: Column(
            children: [
              Container(
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF5250F5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                height: 3,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                height: 3,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: canvasBg,
              borderRadius: BorderRadius.circular(5),
            ),
            padding: const EdgeInsets.all(5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 4,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 5),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: barColor.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Clean tonal empty state placeholder for lists and sub-pages.
class V2EmptyState extends StatelessWidget {
  const V2EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(tokens.r(14)),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(tokens.r(12)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 20, color: tokens.primary),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: tokens.foreground,
            ),
          ),
          if (description != null && description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              description!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.mutedForeground,
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}
