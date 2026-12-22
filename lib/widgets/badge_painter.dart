import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'badge_motion.dart';

/// The shader and its pictures. They are read once, before the badge starts to
/// move, and then kept: some Windows graphics drivers hang or crash when large
/// pictures reach the GPU, or leave it, while frames are being presented.
class BadgeArt {
  BadgeArt._(this._program, this._maps);
  final ui.FragmentProgram _program;
  final List<ui.Image> _maps;
  static Future<BadgeArt>? _loading;

  static Future<BadgeArt> load() => _loading ??= _load().onError((e, stack) {
    _loading = null;
    return Future.error(e!, stack);
  });

  static Future<BadgeArt> _load() async {
    final program = await ui.FragmentProgram.fromAsset('shaders/silver.frag');
    final maps = <ui.Image>[];
    try {
      for (final name in const [
        'strike.png',
        'normal.png',
        'silver.webp',
        'beam.png',
      ]) {
        final data = await rootBundle.loadBuffer('assets/medal/$name');
        final codec = await ui.instantiateImageCodecFromBuffer(data);
        try {
          maps.add((await codec.getNextFrame()).image);
        } finally {
          codec.dispose();
        }
      }
    } catch (_) {
      for (final map in maps) {
        map.dispose();
      }
      rethrow;
    }
    return BadgeArt._(program, maps);
  }

  ui.FragmentShader _bind() => _program.fragmentShader()
    ..setImageSampler(0, _maps[0], filterQuality: ui.FilterQuality.low)
    ..setImageSampler(1, _maps[1], filterQuality: ui.FilterQuality.low)
    ..setImageSampler(2, _maps[2], filterQuality: ui.FilterQuality.medium);

  ui.Image get _cone => _maps[3];
}

/// A ray-cast silver strike and a faceted die in a shared object space.
class BadgePainter extends CustomPainter {
  BadgePainter(this.motion, this.art)
    : _shader = art._bind(),
      _bright = art._bind(),
      super(repaint: motion);

  static const diameterFraction = .82;
  final BadgeMotion motion;
  final BadgeArt art;

  /// Set by the host. Low density screens get four samples per pixel, high
  /// density ones two.
  double devicePixelRatio = 1;

  /// 0 is silver, 1 is gold.
  double gold = 0;

  /// Strength of the bloom around the highlights, and of the light falling in
  /// from the upper left. Both 0 to 1.
  double glow = 0;
  double beam = 0;

  /// Seconds since the overlay opened, for the dust in the light.
  double time = 0;
  final ui.FragmentShader _shader;
  final ui.FragmentShader _bright;

  void dispose() {
    _shader.dispose();
    _bright.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide * diameterFraction / 2;
    final middle = size.center(Offset.zero);
    final center = middle + Offset(0, motion.lift * radius);
    if (glow > 0) _paintAura(canvas, center, radius);
    if (beam > 0) _paintBeam(canvas, center, radius, 1);
    _paintFloor(canvas, middle, radius);

    final rect = Rect.fromCircle(center: center, radius: radius * 1.02);
    _setPose(_shader, center, radius);
    canvas.drawRect(rect, Paint()..shader = _shader);

    if (glow > 0) {
      _paintBloom(canvas, _bright, rect, radius);
    }
    if (beam > 0) {
      _paintBeam(canvas, center, radius, 0.42);
      _paintDust(canvas, center, radius);
    }
    if (glow > 0) _paintGlint(canvas, center, radius);
  }

  void _setPose(
    ui.FragmentShader shader,
    Offset center,
    double radius, {
    bool bloom = false,
  }) {
    final pose = motion.pose.asRotationMatrix();
    shader
      ..setFloat(0, center.dx)
      ..setFloat(1, center.dy)
      ..setFloat(2, radius);
    for (var row = 0; row < 3; ++row) {
      for (var col = 0; col < 3; ++col) {
        shader.setFloat(3 + 3 * row + col, pose.entry(row, col));
      }
    }
    shader
      ..setFloat(12, 1 / ((bloom ? 1 : devicePixelRatio) * radius))
      ..setFloat(13, bloom || devicePixelRatio < 1.75 ? 4 : 2)
      ..setFloat(14, gold)
      ..setFloat(15, bloom ? 1 : 0);
  }

  /// Light picked up from the metal.
  Color _metal(double alpha) => Color.lerp(
    const Color(0xFFDDE6F5),
    const Color(0xFFFFC65A),
    gold,
  )!.withValues(alpha: alpha);

  /// The highlights, blurred at a quarter of the size and scaled back up by
  /// the layer's own filter, so no picture has to be made for each frame.
  void _paintBloom(
    Canvas canvas,
    ui.FragmentShader bright,
    Rect rect,
    double radius,
  ) {
    const scale = 0.25;
    final sigma = radius * 0.075;
    final small = radius * scale;
    final center = rect.center;
    _setPose(bright, Offset.zero, small, bloom: true);
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..saveLayer(
        Rect.fromCircle(center: Offset.zero, radius: radius + sigma * 3),
        Paint()
          ..blendMode = BlendMode.screen
          ..color = Color.fromRGBO(0, 0, 0, 0.55 * glow)
          ..imageFilter = ui.ImageFilter.compose(
            outer: ui.ImageFilter.matrix(
              Matrix4.diagonal3Values(1 / scale, 1 / scale, 1).storage,
              filterQuality: FilterQuality.medium,
            ),
            inner: ui.ImageFilter.blur(
              sigmaX: sigma * scale,
              sigmaY: sigma * scale,
              tileMode: TileMode.decal,
            ),
          ),
      )
      ..drawRect(
        Rect.fromCircle(center: Offset.zero, radius: small * 1.02),
        Paint()..shader = bright,
      )
      ..restore()
      ..restore();
  }

  void _paintAura(Canvas canvas, Offset center, double radius) {
    final reach = radius * 1.75;
    canvas.drawCircle(
      center,
      reach,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          reach,
          [
            _metal(0.24 * glow),
            _metal(0.19 * glow),
            _metal(0.055 * glow),
            _metal(0),
          ],
          const [0, 0.54, 0.76, 1],
        ),
    );
  }

  /// The shadow, and with the light on also what the coin throws on the floor.
  void _paintFloor(Canvas canvas, Offset middle, double radius) {
    canvas.save();
    canvas.translate(middle.dx, middle.dy + radius * 1.105);
    canvas.scale(1, .077);
    canvas.drawCircle(
      Offset.zero,
      radius * .76,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, radius * .76, const [
          Color(0x82000000),
          Color(0x00000000),
        ]),
    );
    if (beam > 0) {
      final at = Offset(radius * .34, radius * .9);
      canvas.drawCircle(
        at,
        radius * 1.05,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            at,
            radius * 1.05,
            [_metal(0.26 * beam), _metal(0.09 * beam), _metal(0)],
            const [0, 0.45, 1],
          ),
      );
    }
    canvas.restore();
  }

  // The light comes from the upper left, the same side as in the shader.
  static const _toLight = Offset(-0.62, -0.785);

  // How far beam.png reaches from the center, in radii of the coin. It holds
  // three times the real strength, to stay well above 8 bit steps.
  static const _coneReach = 3.6;

  void _paintBeam(Canvas canvas, Offset center, double radius, double amount) {
    final cone = art._cone;
    final tone = Color.lerp(
      const Color(0xFFEAF1FF),
      const Color(0xFFFFE3AE),
      gold,
    )!;
    canvas.drawImageRect(
      cone,
      Offset.zero & Size(cone.width.toDouble(), cone.height.toDouble()),
      Rect.fromCircle(center: center, radius: radius * _coneReach),
      Paint()
        ..blendMode = BlendMode.plus
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(
          tone.withValues(alpha: amount * beam / 3),
          BlendMode.modulate,
        ),
    );
  }

  void _paintDust(Canvas canvas, Offset center, double radius) {
    const across = Offset(0.785, -0.62);
    double hash(int i, double k) {
      final v = math.sin(i * 127.1 + k * 311.7) * 43758.5453;
      return v - v.floorToDouble();
    }

    for (var i = 0; i < 30; i++) {
      final along = (hash(i, 1) + time * (0.010 + 0.014 * hash(i, 2))) % 1.0;
      final width = 0.24 + 0.72 * (1 - along);
      final sway = math.sin(time * (0.25 + 0.3 * hash(i, 4)) + i);
      final side = (hash(i, 3) * 2 - 1) * width + 0.03 * sway;
      final at =
          center +
          _toLight * (radius * (2.9 * along - 0.45)) +
          across * (radius * side);
      final twinkle = 0.5 + 0.5 * math.sin(time * (0.9 + hash(i, 5)) + i * 2.4);
      final fade = math.sin(math.pi * along);
      canvas.drawCircle(
        at,
        radius * (0.0035 + 0.0055 * hash(i, 6)),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = _metal(0.55 * beam * fade * (0.25 + 0.75 * twinkle)),
      );
    }
  }

  /// A star on the lit edge, for the moment the field throws the light back.
  void _paintGlint(Canvas canvas, Offset center, double radius) {
    final pose = motion.pose.asRotationMatrix();
    final facing = pose.entry(2, 2) < 0 ? -1.0 : 1.0;
    final normal = Offset(pose.entry(0, 2), pose.entry(1, 2)) * facing;
    final tilt =
        2 * facing * pose.entry(2, 2) * (normal.dx * .77 + normal.dy * .64);
    final flash = math.exp(-math.pow((tilt + 0.24) / 0.17, 2)) * glow;
    if (flash < 0.02) return;
    // The rim point nearest to the light, carried through the rotation.
    var x = pose.entry(0, 0) * _toLight.dx + pose.entry(1, 0) * _toLight.dy;
    var y = pose.entry(0, 1) * _toLight.dx + pose.entry(1, 1) * _toLight.dy;
    final length = math.sqrt(x * x + y * y);
    if (length < 1e-6) return;
    x *= 0.965 / length;
    y *= 0.965 / length;
    final z = 0.06 * facing;
    final at =
        center +
        Offset(
              pose.entry(0, 0) * x +
                  pose.entry(0, 1) * y +
                  pose.entry(0, 2) * z,
              pose.entry(1, 0) * x +
                  pose.entry(1, 1) * y +
                  pose.entry(1, 2) * z,
            ) *
            radius;
    final core = radius * 0.16 * flash;
    canvas.drawCircle(
      at,
      core * 1.5,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          at,
          core * 1.5,
          [
            Colors.white.withValues(alpha: 0.85 * flash),
            _metal(0.28 * flash),
            _metal(0),
          ],
          const [0, 0.28, 1],
        ),
    );
    for (final (angle, reach, alpha) in const [
      (0.0, 0.46, 0.95),
      (math.pi / 2, 0.38, 0.95),
      (math.pi / 4, 0.15, 0.5),
      (-math.pi / 4, 0.15, 0.5),
    ]) {
      final long = radius * reach * flash;
      final thin = radius * 0.011;
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(angle + 0.12);
      canvas.drawPath(
        Path()
          ..moveTo(-long, 0)
          ..quadraticBezierTo(0, -thin * .6, 0, -thin)
          ..quadraticBezierTo(0, -thin * .6, long, 0)
          ..quadraticBezierTo(0, thin * .6, 0, thin)
          ..quadraticBezierTo(0, thin * .6, -long, 0)
          ..close(),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            long,
            [
              Colors.white.withValues(alpha: alpha * flash),
              _metal(0.5 * alpha * flash),
              _metal(0),
            ],
            const [0, 0.35, 1],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(BadgePainter oldDelegate) => oldDelegate.motion != motion;
}
