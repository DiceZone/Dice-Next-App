import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps the native antialiased edge in sync with the window's theme.
class WindowsFrameStyle extends StatefulWidget {
  const WindowsFrameStyle({
    super.key,
    required this.colors,
    required this.radius,
    required this.child,
    this.settings = false,
  });

  final List<Color> colors;
  final double radius;
  final Widget child;
  final bool settings;

  @override
  State<WindowsFrameStyle> createState() => _WindowsFrameStyleState();
}

class _WindowsFrameStyleState extends State<WindowsFrameStyle> {
  static const _channel = MethodChannel('dicenext/desktop');

  @override
  void initState() {
    super.initState();
    _sendStyle();
  }

  @override
  void didUpdateWidget(covariant WindowsFrameStyle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.radius != oldWidget.radius ||
        !listEquals(widget.colors, oldWidget.colors)) {
      _sendStyle();
    }
  }

  void _sendStyle() {
    final colors = widget.colors;
    final radius = widget.radius;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.radius != radius ||
          !listEquals(widget.colors, colors)) {
        return;
      }
      unawaited(
        _channel.invokeMethod<void>(
          widget.settings ? 'setSettingsFrameStyle' : 'setFrameStyle',
          {
            'radius': radius,
            'colors': colors.map((color) => color.toARGB32()).toList(),
          },
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
