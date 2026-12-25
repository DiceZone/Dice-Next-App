import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../skin/skin_theme.dart';
import '../theme/app_tokens.dart';
import 'windows_frame_style.dart';

class WindowsCaptionNavigation extends StatelessWidget {
  const WindowsCaptionNavigation({super.key, this.onBack, this.onForward});

  static const width = 72;
  static const _arrow = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M19 12H5m7-7-7 7 7 7" fill="none" stroke="black"
    stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>
</svg>''';

  final VoidCallback? onBack;
  final VoidCallback? onForward;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      width: width.toDouble(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final forward in [false, true])
            IconButton(
              tooltip: context.tr(forward
                  ? 'app_native.desktop.navigation_forward'
                  : 'app_native.desktop.navigation_back'),
              onPressed: forward ? onForward : onBack,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(30),
                minimumSize: Size.zero,
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Transform.flip(
                flipX: forward,
                child: SvgPicture.string(
                  _arrow,
                  width: 17,
                  height: 17,
                  colorFilter: ColorFilter.mode(
                    (forward ? onForward : onBack) == null
                        ? tokens.skinBox('topbar').ink(tokens.mutedForeground).withValues(alpha: 0.45)
                        : tokens.topbarInk,
                    BlendMode.srcIn,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The runner leaves the workspace switcher and controls interactive.
class WindowsCaptionBar extends StatefulWidget {
  const WindowsCaptionBar({
    super.key,
    this.leading,
    this.leadingWidth = 0,
    this.railColor,
  });

  final Widget? leading;
  final int leadingWidth;
  final Color? railColor;

  @override
  State<WindowsCaptionBar> createState() => _WindowsCaptionBarState();
}

class _WindowsCaptionBarState extends State<WindowsCaptionBar> {
  static const _channel = MethodChannel('dicenext/desktop');
  static const _height = 38.0;
  static final _maximized = ValueNotifier(false);
  static bool _listening = false;

  @override
  void initState() {
    super.initState();
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'windowMaximizedChanged' && call.arguments is bool) {
          _maximized.value = call.arguments as bool;
        }
      });
      unawaited(_loadWindowState());
    }
    _syncLeadingWidth();
  }

  Future<void> _loadWindowState() async {
    final maximized = await _channel.invokeMethod<bool>('isWindowMaximized');
    if (maximized != null) _maximized.value = maximized;
  }

  @override
  void didUpdateWidget(covariant WindowsCaptionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leadingWidth != widget.leadingWidth) _syncLeadingWidth();
  }

  void _syncLeadingWidth() => unawaited(
    _channel.invokeMethod<void>('setCaptionLeadingWidth', widget.leadingWidth),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topbar = tokens.skinBox('topbar')?.values['fill'];
    final captionColor = Color.alphaBlend(
      topbar is Color
          ? topbar
          : Colors.black.withValues(alpha: isDark ? 0.22 : 0.035),
      widget.railColor ?? tokens.rail,
    );
    final lowerEdge = widget.railColor ??
        (widget.leading == null ? tokens.background : tokens.rail);
    final bar = Material(
      color: captionColor,
      child: Container(
        height: _height,
        decoration: tokens.skinned('topbar', const BoxDecoration()),
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            if (widget.leading case final leading?)
              SizedBox(width: widget.leadingWidth.toDouble(), child: leading),
            const Spacer(),
            _button(
              context.tr('app_native.desktop.window_minimize'),
              LucideIcons.minus,
              'minimizeWindow',
            ),
            ValueListenableBuilder(
              valueListenable: _maximized,
              builder: (context, maximized, _) => _button(
                maximized
                    ? context.tr('app_native.desktop.window_restore')
                    : context.tr('app_native.desktop.window_maximize'),
                maximized ? LucideIcons.copy : LucideIcons.square,
                'toggleWindowMaximized',
              ),
            ),
            _button(
              context.tr('app_native.desktop.window_close'),
              LucideIcons.x,
              'closeWindow',
              close: true,
            ),
          ],
        ),
      ),
    );
    return WindowsFrameStyle(
      radius: tokens.windowRadius,
      colors: [captionColor, captionColor, lowerEdge, lowerEdge, tokens.border],
      child: bar,
    );
  }

  Widget _button(
    String label,
    IconData icon,
    String command, {
    bool close = false,
  }) {
    final tokens = AppTokens.of(context);
    return Semantics(
      label: label,
      button: true,
      child: SizedBox(
        width: 44,
        height: _height,
        child: InkWell(
          hoverColor: close
              ? tokens.destructive.withValues(alpha: 0.18)
              : tokens.railHover,
          onTap: () => _channel.invokeMethod<void>(command),
          child: Center(child: Icon(icon, color: tokens.topbarInk, size: 14)),
        ),
      ),
    );
  }
}
