import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart' show SchedulerBinding, timeDilation;
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Light ↔ dark switching for a whole app.
///
/// Interpolating ThemeData only moves what reads theme colours each frame.
/// Anything that picks a colour by `brightness == Brightness.dark` flips
/// halfway, and implicit animations (AnimatedContainer…) chase a moving
/// target and land late. Instead the old frame is captured, the new theme is
/// applied at once underneath, and the capture fades out on top, so every
/// pixel changes in the same step whatever the widget does.
///
/// While the capture still covers the window, time runs a thousand times
/// faster for two frames, so implicit animations under it (AnimatedContainer,
/// Material's text colour…) reach the new colours before the fade starts.
///
/// [builder] gets the theme mode to hand to MaterialApp (system is resolved
/// here, so a change of the OS setting crossfades too) and the duration for
/// MaterialApp.themeAnimationDuration: zero during a brightness switch, the
/// normal lerp for other theme changes such as the accent colour.
class ThemeModeCrossfade extends StatefulWidget {
  const ThemeModeCrossfade({
    super.key,
    required this.themeMode,
    required this.builder,
  });

  final ThemeMode themeMode;
  final Widget Function(
    BuildContext context,
    ThemeMode themeMode,
    Duration themeAnimationDuration,
  ) builder;

  @override
  State<ThemeModeCrossfade> createState() => _ThemeModeCrossfadeState();
}

class _ThemeModeCrossfadeState extends State<ThemeModeCrossfade>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _boundary = GlobalKey();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: AppTheme.transitionDuration,
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) _dropSnapshot();
    });

  late Brightness _shown = _resolve(widget.themeMode);
  ui.Image? _snapshot;
  bool _pending = false;
  int _settleFrames = 0;

  Brightness _resolve(ThemeMode mode) => switch (mode) {
        ThemeMode.light => Brightness.light,
        ThemeMode.dark => Brightness.dark,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangePlatformBrightness() => _sync();

  @override
  void didUpdateWidget(covariant ThemeModeCrossfade oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_pending || _resolve(widget.themeMode) == _shown) return;
    // Keep showing the old brightness for this frame; once it is painted,
    // capture it and switch.
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _switch());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _switch() {
    _pending = false;
    if (!mounted) return;
    final target = _resolve(widget.themeMode);
    if (target == _shown) return;
    final ui.Image? image = _capture();
    _fade.stop();
    setState(() {
      _shown = target;
      _dropSnapshot(rebuild: false);
      _snapshot = image;
    });
    if (image == null) return;
    _fade.value = 0;
    timeDilation = 1 / 1000;
    _settleFrames = 2;
    _afterSettleFrame();
  }

  void _afterSettleFrame() {
    if (!mounted) return;
    if (_settleFrames-- > 0) {
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => _afterSettleFrame())
        ..scheduleFrame();
      return;
    }
    timeDilation = 1;
    _fade.forward(from: 0);
  }

  ui.Image? _capture() {
    final RenderObject? found = _boundary.currentContext?.findRenderObject();
    if (found is! RenderRepaintBoundary) return null;
    final RenderRepaintBoundary box = found;
    if (!box.hasSize || box.debugNeedsPaint) return null;
    try {
      final view = View.maybeOf(_boundary.currentContext!);
      return box.toImageSync(pixelRatio: view?.devicePixelRatio ?? 1);
    } catch (_) {
      return null;
    }
  }

  void _dropSnapshot({bool rebuild = true}) {
    final old = _snapshot;
    if (old == null) return;
    _snapshot = null;
    old.dispose();
    if (rebuild && mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_settleFrames >= 0 && timeDilation != 1) timeDilation = 1;
    WidgetsBinding.instance.removeObserver(this);
    _fade.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode =
        _shown == Brightness.dark ? ThemeMode.dark : ThemeMode.light;
    final app = RepaintBoundary(
      key: _boundary,
      child: widget.builder(
        context,
        mode,
        // Zero while the capture covers the switch; the normal lerp after.
        _snapshot != null || _pending
            ? Duration.zero
            : AppTheme.transitionDuration,
      ),
    );
    final image = _snapshot;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.passthrough,
      children: [
        app,
        if (image != null)
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: ReverseAnimation(
                  CurvedAnimation(
                    parent: _fade,
                    curve: AppTheme.transitionCurve,
                  ),
                ),
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.none,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
