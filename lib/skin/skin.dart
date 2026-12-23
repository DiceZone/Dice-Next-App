import 'dart:math' as math;
import 'dart:ui' show Color;

import 'skin_spec.dart';

/// 一个零件在某个明暗模式、某个状态下的外观。
///
/// 没有填写的内容（[has] 为 false）沿用元件原有外观；填写为 null 表示去掉，
/// 例如 `"border": null` 是没有外框。
class SkinBox {
  const SkinBox(this.values);
  static const empty = SkinBox({});

  final Map<String, Object?> values;

  bool has(String key) => values.containsKey(key);
  Color? get text => values['text'] as Color?;
  SkinBorder? get border => values['border'] as SkinBorder?;
  SkinShape? get shape => values['shape'] as SkinShape?;
  SkinImage? get image => values['image'] as SkinImage?;
  SkinTexture? get texture => values['texture'] as SkinTexture?;
  List<SkinMark> get marks => values['marks'] as List<SkinMark>? ?? const [];
  SkinShadow? get shadow => values['shadow'] as SkinShadow?;
  SkinFont? get font => values['font'] as SkinFont?;
  List<double>? get pad => values['pad'] as List<double>?;

  /// 后者整项覆盖前者；只有 font 逐项合并。
  SkinBox merge(SkinBox over) {
    final result = {...values, ...over.values};
    final base = font, next = over.font;
    if (base != null && next != null) {
      result['font'] = SkinFont(weight: next.weight ?? base.weight, spacing: next.spacing ?? base.spacing, upper: next.upper ?? base.upper);
    }
    return SkinBox(result);
  }

  Map<String, Object?> toJson() => {for (final MapEntry(:key, :value) in values.entries) key: _json(value)};
}

class SkinGradient {
  const SkinGradient(this.from, this.to, this.angle);
  final Color from, to;
  final double angle;
  Map<String, Object?> toJson() => {'from': skinHex(from), 'to': skinHex(to), 'angle': angle};
}

class SkinBorder {
  const SkinBorder(this.color, this.width);
  final Color color;
  final double width;
  Map<String, Object?> toJson() => {'color': skinHex(color), 'width': width};
}

/// [corners] 依次为左上、右上、右下、左下。
class SkinShape {
  const SkinShape(this.style, this.corners);
  final String style;
  final List<double> corners;
  Map<String, Object?> toJson() => {'style': style, 'corners': corners};
}

/// [slice] 依次为上、右、下、左保留不拉伸的像素。
class SkinImage {
  const SkinImage(this.src, this.slice, this.scale);
  final String src;
  final List<double> slice;
  final double scale;
  Map<String, Object?> toJson() => {'src': src, 'slice': slice, 'scale': scale};
}

class SkinTexture {
  const SkinTexture(this.kind, {this.color, this.size = 0, this.src = '', this.scale = 1});
  final String kind;
  final Color? color;
  final double size;
  final String src;
  final double scale;
  Map<String, Object?> toJson() => kind == 'image'
      ? {'kind': kind, 'src': src, 'scale': scale}
      : {'kind': kind, 'color': skinHex(color!), 'size': size};
}

class SkinMark {
  const SkinMark.corner(this.side, this.size, this.color)
      : kind = 'corner', align = '', length = 0, stripes = false;
  const SkinMark.bar(this.side, this.align, this.size, this.length, this.stripes, this.color) : kind = 'bar';
  final String kind;

  /// 色条为 left / right / top / bottom；角标为 tl / tr / br / bl。
  final String side;
  final String align;
  final double size;
  final double length;
  final bool stripes;
  final Color color;
  Map<String, Object?> toJson() => kind == 'corner'
      ? {'kind': kind, 'at': side, 'size': size, 'color': skinHex(color)}
      : {'kind': kind, 'side': side, 'align': align, 'size': size, 'length': length, 'pattern': stripes ? 'stripes' : 'solid', 'color': skinHex(color)};
}

class SkinShadow {
  const SkinShadow(this.color, this.x, this.y, this.blur);
  final Color color;
  final double x, y, blur;
  Map<String, Object?> toJson() => {'color': skinHex(color), 'x': x, 'y': y, 'blur': blur};
}

class SkinFont {
  const SkinFont({this.weight, this.spacing, this.upper});
  final double? weight, spacing;
  final bool? upper;
  Map<String, Object?> toJson() => {'weight': ?weight, 'spacing': ?spacing, 'upper': ?upper};
}

class SkinPart {
  const SkinPart(this.normal, this.states);
  final SkinBox normal;
  final Map<SkinState, SkinBox> states;

  /// 同时处于多个状态时，以 [SkinState] 中靠后的为准。
  SkinBox resolve(Iterable<SkinState> active) {
    for (final state in SkinState.values.reversed) {
      if (active.contains(state) && states.containsKey(state)) return states[state]!;
    }
    return normal;
  }

  Map<String, Object?> toJson() => {
        'normal': normal.toJson(),
        'states': {for (final state in SkinState.values) if (states[state] case final box?) state.name: box.toJson()},
      };
}

class Skin {
  const Skin({
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    required this.modes,
    required this.colors,
    required this.parts,
  });

  final String id, version, author;
  final Map<String, String> name, description;

  /// 只提供一种时，App 固定使用该明暗模式。
  final List<SkinMode> modes;
  final Map<SkinMode, Map<String, Color>> colors;
  final Map<String, Map<SkinMode, SkinPart>> parts;

  Map<String, Object?> toJson() => {
        'format': skinFormat,
        'id': id,
        'name': name,
        'version': version,
        'author': author,
        'description': description,
        'modes': [for (final mode in modes) mode.name],
        'colors': {
          for (final MapEntry(:key, :value) in colors.entries)
            key.name: value.map((name, color) => MapEntry(name, skinHex(color))),
        },
        'parts': {
          for (final MapEntry(:key, :value) in parts.entries)
            key: value.map((mode, part) => MapEntry(mode.name, part.toJson())),
        },
      };
}

class SkinIssue {
  const SkinIssue(this.level, this.path, this.code, [this.detail]);
  final String level, path, code;
  final String? detail;
  Map<String, Object?> toJson() => {'level': level, 'path': path, 'code': code, 'detail': ?detail};
}

Object? _json(Object? value) => switch (value) {
      Color() => skinHex(value),
      List() => [for (final item in value) _json(item)],
      num() || String() || bool() || null => value,
      _ => (value as dynamic).toJson(),
    };

int _byte(double part) => (part * 255).round().clamp(0, 255);

String skinHex(Color color) => '#${[color.r, color.g, color.b, color.a].map((part) => _byte(part).toRadixString(16).padLeft(2, '0')).join()}'.toUpperCase();

final _hex = RegExp(r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

Color? parseSkinHex(Object? value) {
  if (value is! String || !_hex.hasMatch(value)) return null;
  int at(int index) => int.parse(value.substring(index, index + 2), radix: 16);
  return Color.fromARGB(value.length == 9 ? at(7) : 255, at(1), at(3), at(5));
}

/// 半透明颜色叠在不透明底色上的结果。
Color skinFlatten(Color top, Color base) {
  int part(double over, double under) => (over * 255 * top.a + under * 255 * (1 - top.a)).round();
  return Color.fromARGB(255, part(top.r, base.r), part(top.g, base.g), part(top.b, base.b));
}

double _luminance(Color color) {
  double channel(double value) => value <= 0.03928 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
}

/// WCAG 对比度，1 到 21。
double skinContrast(Color a, Color b) {
  final x = _luminance(a), y = _luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}
