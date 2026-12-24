import 'dart:math' as math;
import 'dart:ui';

import 'skin.dart';

/// 自带图形作为元件的外形。四边各有一段不拉伸，其余随元件的大小伸缩；元件太小、放不下两侧不拉伸的部分时，按比例缩小。
/// 换算与 WebUI 的 `src/skin/plate.ts` 相同。
Path skinPlatePath(SkinPlate plate, Size size) {
  final drawn = _paths[plate] ??= {};
  if (drawn.length > 32) drawn.clear();
  return drawn[size] ??= () {
    final SkinPlate(:figure, :height, slice: [top, right, bottom, left]) = plate;
    final scale = height / 1000, width = figure.width * scale, path = Path();
    final (l, r) = _fit(left, right, width);
    final (t, b) = _fit(top, bottom, height);
    for (final contour in _contours[plate] ??= _flatten(figure.path, scale)) {
      path.addPolygon([for (final Offset(:dx, :dy) in contour) Offset(_place(dx * scale, width, l, r, size.width), _place(dy * scale, height, t, b, size.height))], true);
    }
    return path;
  }();
}

final _paths = Expando<Map<Size, Path>>();
final _contours = Expando<List<List<Offset>>>();

/// 两侧不拉伸的长度；合计超过图形原本的长度时按比例缩小。
(double, double) _fit(double near, double far, double whole) {
  final ratio = math.min(1.0, whole / math.max(1e-6, near + far));
  return (near * ratio, far * ratio);
}

/// 图形上的一个坐标在长度为 [length] 的元件上的位置。
double _place(double value, double whole, double near, double far, double length) {
  if (value <= 0) return 0;
  if (value >= whole) return length;
  final rest = length - near - far, ratio = rest < 0 ? length / (near + far) : 1.0;
  if (value <= near) return value * ratio;
  if (value >= whole - far) return length - (whole - value) * ratio;
  return near * ratio + (value - near) / (whole - near - far) * math.max(0, rest);
}

/// 曲线换成折线；[scale] 为一单位对应的像素数，每段约三像素。
List<List<Offset>> _flatten(String path, double scale) {
  final contours = <List<Offset>>[];
  for (final match in RegExp(r'([MLQC])([^MLQCZ]*)').allMatches(path)) {
    final numbers = [for (final item in RegExp(r'-?\d+').allMatches(match[2]!)) double.parse(item[0]!)];
    final points = [for (var i = 0; i < numbers.length; i += 2) Offset(numbers[i], numbers[i + 1])];
    switch (match[1]) {
      case 'M':
        contours.add([points.first]);
      case 'L':
        contours.last.add(points.first);
      default:
        final hull = [contours.last.last, ...points];
        var length = 0.0;
        for (var i = 1; i < hull.length; i++) {
          length += (hull[i] - hull[i - 1]).distance * scale;
        }
        final steps = (length / 3).ceil().clamp(2, 16);
        for (var step = 1; step <= steps; step++) {
          contours.last.add(_bezier(hull, step / steps));
        }
    }
  }
  return [for (final contour in contours) if (contour.length > 2) contour];
}

Offset _bezier(List<Offset> points, double t) => points.length == 1
    ? points.first
    : _bezier([for (var i = 1; i < points.length; i++) Offset.lerp(points[i - 1], points[i], t)!], t);
