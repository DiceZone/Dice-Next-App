import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer, RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

/// Push / pop for an area whose surroundings change along with the page,
/// such as a detail page that also hides the category rail or the top bar.
///
/// Sliding only the inner content would let the old page jump into the
/// space the rail leaves before it slides away. Here the last frame of the
/// whole area is captured and slides as the old page, while the new layout
/// is live from the first frame, so each part moves with its own page.
///
/// [pageKey] names the page shown; a change starts the transition, in the
/// direction of [forward]. Set [animate] to false for a change that is
/// already animated, such as the end of a swipe back.
///
/// With a transparent [surfaceColor] (a wallpaper shows through) the pages
/// cannot cover each other, so the old one fades out before the new one
/// fades in.
class StudioSnapshotSlide extends StatefulWidget {
  const StudioSnapshotSlide({
    super.key,
    required this.pageKey,
    required this.child,
    required this.surfaceColor,
    this.forward = true,
    this.animate = true,
    this.duration = const Duration(milliseconds: 260),
  });

  final Object? pageKey;
  final Widget child;
  final Color surfaceColor;
  final bool forward;
  final bool animate;
  final Duration duration;

  @override
  State<StudioSnapshotSlide> createState() => _StudioSnapshotSlideState();
}

class _StudioSnapshotSlideState extends State<StudioSnapshotSlide>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) _drop();
    });

  ui.Image? _image;
  bool _forward = true;

  @override
  void didUpdateWidget(covariant StudioSnapshotSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ctrl.duration = widget.duration;
    if (widget.pageKey == oldWidget.pageKey) return;
    _drop(rebuild: false);
    _ctrl.value = 1;
    if (!widget.animate ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return;
    }
    // The boundary still holds the frame painted before this change.
    final image = _capture();
    if (image == null) return;
    _image = image;
    _forward = widget.forward;
    _ctrl.forward(from: 0);
  }

  ui.Image? _capture() {
    final found = _boundary.currentContext?.findRenderObject();
    if (found is! RenderRepaintBoundary || !found.hasSize) return null;
    final ratio = View.maybeOf(context)?.devicePixelRatio ?? 1;
    try {
      // A ripple may already have marked the area for repaint; its layer
      // still holds the last frame. (debugNeedsPaint is false in release.)
      if (found.debugNeedsPaint) {
        final layer = found.debugLayer;
        if (layer is! OffsetLayer) return null;
        return layer.toImageSync(Offset.zero & found.size, pixelRatio: ratio);
      }
      return found.toImageSync(pixelRatio: ratio);
    } catch (_) {
      return null;
    }
  }

  void _drop({bool rebuild = true}) {
    final old = _image;
    if (old == null) return;
    _image = null;
    old.dispose();
    if (rebuild && mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _image?.dispose();
    super.dispose();
  }

  Widget _layer({
    required Key key,
    required double dx,
    required double opacity,
    required double shadow,
    required double dim,
    required Color? color,
    required Widget child,
  }) {
    return KeyedSubtree(
      key: key,
      child: Transform.translate(
        offset: Offset(dx, 0),
        child: Opacity(
          opacity: opacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              boxShadow: shadow > 0.001
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: shadow),
                        blurRadius: 16,
                        offset: const Offset(-4, 0),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                child,
                if (dim > 0.002)
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dim),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = RepaintBoundary(key: _boundary, child: widget.child);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.isFinite ? box.maxWidth : 0.0;
        return ClipRect(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final image = _image;
              const liveKey = ValueKey('studio-snapshot-live');
              const snapKey = ValueKey('studio-snapshot-image');
              if (image == null) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _layer(
                      key: liveKey,
                      dx: 0,
                      opacity: 1,
                      shadow: 0,
                      dim: 0,
                      color: null,
                      child: live,
                    ),
                  ],
                );
              }
              final snapshot = IgnorePointer(
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              );
              final progress = _ctrl.value;
              final List<Widget> layers;
              if (widget.surfaceColor.a < 1) {
                const handoff = 0.27;
                final leaving = const Interval(0, handoff, curve: Curves.easeOut)
                    .transform(progress);
                final entering =
                    const Interval(handoff, 1, curve: Curves.easeOutSine)
                        .transform(progress);
                layers = [
                  _layer(
                    key: snapKey,
                    dx: 0,
                    opacity: 1 - leaving,
                    shadow: 0,
                    dim: 0,
                    color: null,
                    child: snapshot,
                  ),
                  _layer(
                    key: liveKey,
                    dx: 0,
                    opacity: entering,
                    shadow: 0,
                    dim: 0,
                    color: null,
                    child: live,
                  ),
                ];
              } else {
                final t = Curves.easeOutCubic.transform(progress);
                final surface = widget.surfaceColor;
                final dimMax = isDark ? 0.18 : 0.06;
                final shadowMax = isDark ? 0.36 : 0.10;
                if (_forward) {
                  // The new page slides in over the old one, which shifts
                  // slightly left and dims.
                  layers = [
                    _layer(
                      key: snapKey,
                      dx: -width * 0.08 * t,
                      opacity: 1,
                      shadow: 0,
                      dim: dimMax * t,
                      color: surface,
                      child: snapshot,
                    ),
                    _layer(
                      key: liveKey,
                      dx: width * (1 - t),
                      opacity: 1,
                      shadow: shadowMax * t,
                      dim: 0,
                      color: surface,
                      child: live,
                    ),
                  ];
                } else {
                  // The old page slides away on top of the returning one.
                  layers = [
                    _layer(
                      key: liveKey,
                      dx: -width * 0.08 * (1 - t),
                      opacity: 1,
                      shadow: 0,
                      dim: dimMax * (1 - t),
                      color: surface,
                      child: live,
                    ),
                    _layer(
                      key: snapKey,
                      dx: width * t,
                      opacity: 1,
                      shadow: shadowMax * (1 - t),
                      dim: 0,
                      color: surface,
                      child: snapshot,
                    ),
                  ];
                }
              }
              return Stack(fit: StackFit.expand, children: layers);
            },
          ),
        );
      },
    );
  }
}
