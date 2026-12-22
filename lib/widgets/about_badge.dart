import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/dice_logo.dart';
import 'badge_motion.dart';
import 'badge_painter.dart';

const _fade = Duration(milliseconds: 300);

/// Decided each time the badge is opened: one in a hundred is struck in gold.
@visibleForTesting
bool strikesGold(math.Random random) => random.nextInt(100) == 0;

class AboutBadgeTrigger extends StatefulWidget {
  const AboutBadgeTrigger({super.key});

  @override
  State<AboutBadgeTrigger> createState() => _AboutBadgeTriggerState();
}

class _AboutBadgeTriggerState extends State<AboutBadgeTrigger> {
  Timer? _reset;
  int _taps = 0;
  bool _opening = false;

  Future<void> _tap() async {
    if (_opening) return;
    _reset?.cancel();
    if (++_taps < 5) {
      _reset = Timer(const Duration(milliseconds: 700), () => _taps = 0);
      return;
    }
    _taps = 0;
    // The page stands still until everything is on the GPU.
    _opening = true;
    final BadgeArt art;
    try {
      art = await BadgeArt.load();
    } catch (error) {
      debugPrint('Could not load the badge: $error');
      return;
    } finally {
      _opening = false;
    }
    if (!mounted) return;
    final host = context.findAncestorStateOfType<_AboutBadgeHostState>();
    if (host != null) {
      host.show(art);
      return;
    }
    // Native settings have their own navigator. On mobile a dialog route
    // also takes precedence over the page's swipe and system back handlers.
    await showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: _fade,
      pageBuilder: (context, _, _) =>
          _BadgeOverlay(art: art, onClose: () => Navigator.of(context).pop()),
    );
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _tap,
    child: const DiceNextLogo(size: 66),
  );
}

/// The in-app desktop settings panel lives above the root navigator. Keep the
/// overlay inside its clipped frame, leaving the rest of the app undimmed.
class AboutBadgeHost extends StatefulWidget {
  const AboutBadgeHost({super.key, required this.child});
  final Widget child;

  @override
  State<AboutBadgeHost> createState() => _AboutBadgeHostState();
}

class _AboutBadgeHostState extends State<AboutBadgeHost> {
  BadgeArt? _art;

  void show(BadgeArt art) => setState(() => _art = art);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeFocus(
        excluding: _art != null,
        child: IgnorePointer(ignoring: _art != null, child: widget.child),
      ),
      Positioned.fill(
        child: AnimatedSwitcher(
          duration: _fade,
          child: _art != null
              ? _BadgeOverlay(
                  art: _art!,
                  onClose: () => setState(() => _art = null),
                )
              : null,
        ),
      ),
    ],
  );
}

class _BadgeOverlay extends StatefulWidget {
  const _BadgeOverlay({required this.art, required this.onClose});
  final BadgeArt art;
  final VoidCallback onClose;

  @override
  State<_BadgeOverlay> createState() => _BadgeOverlayState();
}

class _BadgeOverlayState extends State<_BadgeOverlay>
    with SingleTickerProviderStateMixin {
  final _motion = BadgeMotion();
  late final _painter = BadgePainter(_motion, widget.art);
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _closing = false;

  // Twenty taps in a row, none more than a second after the last, turn silver
  // into gold until the badge is closed.
  static const _tapsToGold = 20;
  static const _tapGap = Duration(seconds: 1);
  static const _gildSeconds = 1.2;
  int _taps = 0;
  Duration _lastTap = Duration.zero;
  double? _gilding;

  void _tap() {
    _motion.spin();
    if (_painter.gold > 0 || _gilding != null) return;
    _taps = _last - _lastTap > _tapGap ? 1 : _taps + 1;
    _lastTap = _last;
    if (_taps >= _tapsToGold) _gilding = 0;
  }

  @override
  void initState() {
    super.initState();
    _painter.gold = strikesGold(math.Random()) ? 1 : 0;
    _ticker = createTicker((elapsed) {
      final dt = elapsed - _last;
      _last = elapsed;
      final seconds = dt.inMicroseconds / Duration.microsecondsPerSecond;
      // The light comes up over the first second.
      final light = 1 - math.exp(-7 * elapsed.inMicroseconds / 1e6);
      _painter
        ..glow = light
        ..beam = light
        ..time = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
      if (_gilding case final done? when done < 1) {
        final next = math.min(1.0, done + seconds / _gildSeconds);
        _gilding = next;
        _painter.gold = Curves.easeInOut.transform(next);
      }
      _motion.advance(seconds);
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _painter.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
    child: FocusScope(
      autofocus: true,
      child: BlockSemantics(
        child: Material(
          key: const ValueKey('about-badge-overlay'),
          color: const Color(0xCC000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  _painter.devicePixelRatio = MediaQuery.devicePixelRatioOf(
                    context,
                  );
                  final side = math.min(
                    448.0,
                    constraints.biggest.shortestSide * 0.88,
                  );
                  final diameter = side * BadgePainter.diameterFraction;
                  return Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.52, end: 1.0),
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) =>
                          Transform.scale(scale: scale, child: child),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: GestureDetector(
                          key: const ValueKey('about-badge'),
                          behavior: HitTestBehavior.opaque,
                          dragStartBehavior: DragStartBehavior.down,
                          onTap: _tap,
                          onPanStart: (_) => _motion.grab(),
                          onPanUpdate: (d) => _motion.drag(d.delta / diameter),
                          onPanEnd: (d) => _motion.release(
                            d.velocity.pixelsPerSecond / diameter,
                          ),
                          onPanCancel: () => _motion.release(Offset.zero),
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size.square(side),
                              painter: _painter,
                              willChange: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: IconButton(
                      key: const ValueKey('about-badge-close'),
                      tooltip: context.tr('common.close'),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 22,
                        color: Colors.white,
                      ),
                      onPressed: _close,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
