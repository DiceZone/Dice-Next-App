import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart' show Quaternion, Vector3;

/// Rotations are around screen-space axes so dragging still follows the pointer
/// after the badge has turned over. Distances are fractions of its diameter.
class BadgeMotion extends ChangeNotifier {
  static final _up = Vector3(0, 1, 0);
  static const spinSeconds = 2.25;
  static const _drag = 1.6;
  static const _idleRate = math.pi / 9;
  static const _floatRate = 1.7;
  Quaternion _pose =
      Quaternion.axisAngle(Vector3(1, 0, 0), -0.14) *
      Quaternion.axisAngle(_up, -0.28);
  Quaternion? _beforeSpin;
  double _spinTime = 0;
  double _floatTime = 0;
  Offset _velocity = Offset.zero;
  bool _held = false;

  Quaternion get pose => _pose;
  double get lift =>
      0.04 *
      math.sin(_floatTime * _floatRate + _phase(_floatRate, 2 * math.pi));
  bool get spinning => _beforeSpin != null;

  // Keep the idle speed at both joins. The extra speed follows t²(1-t)⁴,
  // peaking one third of the way in and tapering off over the remaining time.
  // Its normalized integral completes exactly the requested number of turns.
  double _phase(double rate, double total) {
    if (_spinTime == 0) return 0;
    final t = _spinTime / spinSeconds;
    final eased = 1 - math.pow(1 - t, 5) * (1 + 5 * t + 15 * t * t);
    return rate * _spinTime + (total - rate * spinSeconds) * eased;
  }

  void spin() {
    if (spinning) return;
    _beforeSpin = _pose;
    _spinTime = 0;
    _velocity = Offset.zero;
  }

  void grab() {
    _held = true;
    _floatTime += _phase(_floatRate, 2 * math.pi) / _floatRate;
    _spinTime = 0;
    _beforeSpin = null;
    _velocity = Offset.zero;
  }

  void drag(Offset delta) {
    _turn(delta * math.pi);
    notifyListeners();
  }

  void release(Offset velocity) {
    _held = false;
    // Fine movements stop quickly. Fast flicks can coast for several turns.
    final speed = velocity.distance;
    if (speed < 0.12) return;
    final gain = math.pi + math.min(4.0, speed * 0.8);
    _velocity = velocity / speed * math.min(44.0, speed * gain);
  }

  void _turn(Offset angle) {
    if (angle == Offset.zero) return;
    final axis = Vector3(-angle.dy, angle.dx, 0);
    _pose = (Quaternion.axisAngle(axis, angle.distance) * _pose).normalized();
  }

  void advance(double seconds) {
    if (_held || seconds <= 0) return;
    final start = _beforeSpin;
    if (start != null) {
      _spinTime += seconds;
      if (_spinTime >= spinSeconds) {
        // Keep the fraction of this frame that belongs to idle motion.
        seconds = _spinTime - spinSeconds;
        _spinTime = 0;
        _pose = start;
        _beforeSpin = null;
      } else {
        _pose =
            Quaternion.axisAngle(_up, _phase(_idleRate, 6 * math.pi)) * start;
      }
    }
    if (!spinning && seconds > 0) {
      _floatTime += seconds;
      // Integrate exponential damping exactly, independent of refresh rate.
      final decay = math.exp(-_drag * seconds);
      _turn(_velocity * ((1 - decay) / _drag) + Offset(_idleRate * seconds, 0));
      _velocity *= decay;
      if (_velocity.distanceSquared < 0.0001) _velocity = Offset.zero;
    }
    notifyListeners();
  }
}
