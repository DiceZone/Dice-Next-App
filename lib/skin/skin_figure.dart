import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'skin.dart';
import 'skin_spec.dart';

typedef _Point = (double x, double y, double z);

final double _phi = (1 + math.sqrt(5)) / 2;

List<_Point> _signs(double x, double y, double z) => [
      for (final a in const [1, -1])
        for (final b in const [1, -1])
          for (final c in const [1, -1]) (x * a, y * b, z * c),
    ];
List<_Point> _turns(Iterable<_Point> points) => [
      for (final (x, y, z) in points) ...[(x, y, z), (y, z, x), (z, x, y)],
    ];

/// 各种骰子每一面的朝向，与中心到各面的距离。数值与 WebUI 的 backdrop.ts 相同。
final Map<String, (double, List<_Point>)> _faces = {
  'd4': (0.4, const [(1, 1, 1), (1, -1, -1), (-1, 1, -1), (-1, -1, 1)]),
  'd6': (0.57, const [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]),
  'd8': (0.57, _signs(1, 1, 1)),
  'd10': (0.64, [for (var i = 0; i < 10; i++) (math.cos(i * math.pi / 5), i.isOdd ? -0.9 : 0.9, math.sin(i * math.pi / 5))]),
  'd12': (0.79, _turns(_signs(0, 1, _phi).take(4))),
  'd20': (0.79, [..._signs(1, 1, 1), ..._turns(_signs(0, 1 / _phi, _phi).take(4))]),
};

/// 聚拢与散开所需的秒数。
const _gather = 1.8, _scatter = 1.3;

double _ease(double value) {
  final at = value.clamp(0.0, 1.0);
  return at * at * (3 - 2 * at);
}

/// 由整齐的方点画出的旋转骰子，变换形状时散开再聚拢。算法与 WebUI 的 backdrop.ts 相同。
///
/// [seconds] 为开始播放以来的秒数；停止特效时为 null，骰子保持完整且不动。
void paintSkinFigure(Canvas canvas, Size size, SkinEffect effect, double? seconds) {
  final all = effect.shape == 'all', time = seconds ?? 0;
  final order = all ? skinDice.sublist(1) : [effect.shape], hold = all ? math.max(6.0, effect.seconds / 2) : double.infinity;
  // 窄屏上内容占满宽度，骰子缩小并移到上方中央。
  final narrow = size.width < 960;
  final wide = narrow ? [effect.size, size.width * 0.6, size.height * 0.3].reduce(math.min) : math.min(effect.size, size.height * 0.92);
  final gap = math.max(4.0, wide / 92), reach = (wide / 2 / gap).ceil();
  if (reach < 1) return;
  final center = narrow ? Offset(size.width / 2, wide * 0.56) : Offset(size.width * effect.x / 100, size.height * effect.y / 100);
  final local = all ? time % hold : time;
  final (distance, faces) = _faces[order[all ? time ~/ hold % order.length : 0]]!;
  final apart = seconds == null ? 0.0 : local < _gather ? 1 - local / _gather : math.max(0.0, (local - hold + _scatter) / _scatter);
  // 绕竖轴旋转，同时缓慢俯仰。
  final angle = 0.5 + time / effect.seconds * math.pi * 2, tilt = 0.42 + 0.18 * math.sin(angle * 0.5);
  final sa = math.sin(angle), ca = math.cos(angle), st = math.sin(tilt), ct = math.cos(tilt);
  final front = <(double, double, double, double)>[], back = <_Point>[];
  for (final (a, b, c) in faces) {
    final length = math.sqrt(a * a + b * b + c * c), depth = c * ca - a * sa;
    final x = (a * ca + c * sa) / length, y = (b * ct - depth * st) / length;
    var z = (depth * ct + b * st) / length;
    if (z == 0) z = 0.001;
    if (z > 0) {
      front.add((x, y, z, math.max(0.0, x * -0.46 + y * -0.68 + z * 0.57)));
    } else {
      back.add((x, y, z));
    }
  }
  // 大小相近的方点一次画完。
  final groups = <int, List<double>>{};
  for (var row = -reach; row <= reach; row++) {
    for (var column = -reach; column <= reach; column++) {
      final u = column / reach, v = row / reach;
      if (u * u + v * v > 1.44) continue;
      var near = double.infinity, second = double.infinity, light = 0.0, far = double.negativeInfinity;
      for (final (x, y, z, bright) in front) {
        final at = (distance - x * u - y * v) / z;
        if (at < near) {
          second = near;
          near = at;
          light = bright;
        } else if (at < second) {
          second = at;
        }
      }
      for (final (x, y, z) in back) {
        far = math.max(far, (distance - x * u - y * v) / z);
      }
      if (near <= far) continue;
      // 棱线与轮廓最亮，其余按面的朝向决定大小。
      final edge = math.min(second - near, (near - far) * 0.6) < 0.05;
      final noise = (math.sin(column * 127.1 + row * 311.7) * 43758.5453).abs() % 1;
      var level = (edge ? 0.86 : 0.14 + 0.5 * light * light) * (0.86 + 0.14 * math.sin(time * 2.4 + noise * 40));
      var x = center.dx + column * gap, y = center.dy + row * gap;
      if (apart > 0) {
        final away = _ease(apart * 1.6 - noise * 0.6), turn = noise * 97;
        x += (u * 0.5 + math.cos(turn) * 0.75) * wide * away;
        y += (v * 0.5 + math.sin(turn) * 0.55) * wide * away;
        level *= 1 - 0.75 * away;
      }
      final side = gap * level;
      if (side >= 0.5) {
        (groups[(side * 8).round()] ??= [])
          ..add(x)
          ..add(y);
      }
    }
  }
  final paint = Paint()
    ..color = effect.color!
    ..strokeCap = StrokeCap.square;
  for (final MapEntry(key: side, value: points) in groups.entries) {
    canvas.drawRawPoints(ui.PointMode.points, Float32List.fromList(points), paint..strokeWidth = side / 8);
  }
}
