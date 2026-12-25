import 'dart:math' as math;
import 'dart:ui' show Color;

import 'skin_assets.dart';
import 'skin_spec.dart';

export 'skin_assets.dart' show SkinFigure, SkinGlyphs;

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
  Color? get accent => values['accent'] as Color?;
  Color? get iconColor => values['iconColor'] as Color?;
  double? get iconSize => values['iconSize'] as double?;
  SkinBorder? get border => values['border'] as SkinBorder?;
  SkinShape? get shape => values['shape'] as SkinShape?;
  SkinImage? get image => values['image'] as SkinImage?;
  SkinTexture? get texture => values['texture'] as SkinTexture?;
  List<SkinMark> get marks => values['marks'] as List<SkinMark>? ?? const [];
  SkinBox withMarks(bool Function(SkinMark mark) keep) => SkinBox({...values, 'marks': marks.where(keep).toList()});
  SkinShadow? get shadow => values['shadow'] as SkinShadow?;
  SkinFont? get font => values['font'] as SkinFont?;

  /// 登录卡片在宽屏上的位置：left、center 或 right。
  String get place => values['place'] as String? ?? 'center';

  /// 进度条的粗细。
  double? get thickness => values['thickness'] as double?;

  /// 载入动画：样式的名称，或 [SkinSpinner]。
  Object get spinner => values['spinner'] ?? 'ring';

  /// 整页载入时显示的文字。
  SkinLabel? get label => values['label'] as SkinLabel?;

  /// 代替标记默认样子的自带图形。
  SkinFigure? get symbol => values['symbol'] as SkinFigure?;

  /// 动态背景，每种最多一个。
  List<SkinEffect> get effects => values['effects'] as List<SkinEffect>? ?? const [];
  SkinMotion? get motion => values['motion'] as SkinMotion?;

  /// 登录卡片的外框。
  SkinFrame? get frame => values['frame'] as SkinFrame?;

  /// 遮罩下方内容的模糊程度。
  double get blur => values['blur'] as double? ?? 0;

  /// 页首右侧的页码或实色页名。标题与说明需要为它让出位置。
  SkinMark? get sideIndex => marks.where((mark) => mark.kind == 'index' && mark.side.endsWith('r') || mark.separateName).firstOrNull;
  List<double>? get pad => values['pad'] as List<double>?;

  /// 后者整项覆盖前者；只有 font 逐项合并。
  SkinBox merge(SkinBox over) {
    final result = {...values, ...over.values};
    final base = font, next = over.font;
    if (base != null && next != null) {
      result['font'] = SkinFont(face: next.face ?? base.face, size: next.size ?? base.size, weight: next.weight ?? base.weight, spacing: next.spacing ?? base.spacing, upper: next.upper ?? base.upper, italic: next.italic ?? base.italic);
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
  const SkinShape(this.style, this.corners, [this.plate]);

  /// round、cut、pill 或 custom；custom 使用自带图形的轮廓，见 [plate]。
  final String style;
  final List<double> corners;
  final SkinPlate? plate;

  /// 外形由裁切形成，不绘制阴影与外侧的光，与 WebUI 一致。
  bool get clipped => style == 'cut' || style == 'custom';

  Map<String, Object?> toJson() => {'style': style, 'corners': corners, if (plate case final plate?) 'plate': plate.toJson()};
}

/// 自带图形作为元件外形：[height] 为图形原本的高度，[slice] 依次为上、右、下、左不拉伸的部分，单位都是像素。
class SkinPlate {
  const SkinPlate(this.figure, this.height, this.slice);
  final SkinFigure figure;
  final double height;
  final List<double> slice;
  Map<String, Object?> toJson() => {'figure': figure.toJson(), 'height': height, 'slice': slice};
}

/// 自带图形作为载入动画，见 [skinSpinMoves]。
class SkinSpinner {
  const SkinSpinner(this.figure, {required this.size, required this.move, required this.seconds});
  final SkinFigure figure;
  final double size, seconds;
  final String move;
  Map<String, Object?> toJson() => {'kind': 'shape', 'figure': figure.toJson(), 'size': size, 'move': move, 'seconds': seconds};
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
  const SkinTexture(this.kind, {this.color, this.size = 0, this.side = '', this.src = '', this.scale = 1, this.fit = 'tile', this.figure, this.gap = 0, this.rotate = 0, this.stagger = false});
  final String kind;
  final Color? color;
  final double size;

  /// 半调网点靠近的一边：top 或 bottom。
  final String side;
  final String src;
  final double scale;

  /// 图片：tile 平铺，cover 铺满整个零件。
  final String fit;

  /// 重复排列的自带图形：[size] 为高度，[gap] 为间隔，[stagger] 时单双行错开半格。
  final SkinFigure? figure;
  final double gap, rotate;
  final bool stagger;

  /// 图块横向、纵向重复一次的距离；不能无缝移动的底纹为 null。
  (double, double)? get period {
    if (kind == 'image' || kind == 'halftone') return null;
    if (figure case final figure?) {
      final (wide, high) = skinExtent(figure, size, rotate);
      double step(double length) => math.max(2, (length + gap).roundToDouble());
      return (step(wide), step(high) * (stagger ? 2 : 1));
    }
    final side = switch (kind) { 'stripes' || 'hatch' => size * math.sqrt2, 'checker' => size * 2, _ => size };
    return (side, side);
  }

  Map<String, Object?> toJson() => kind == 'image'
      ? {'kind': kind, 'src': src, 'scale': scale, 'fit': fit}
      : kind == 'shape'
      ? {'kind': kind, 'figure': figure!.toJson(), 'color': skinHex(color!), 'size': size, 'gap': gap, 'rotate': rotate, 'stagger': stagger}
      : {'kind': kind, 'color': skinHex(color!), 'size': size, if (side.isNotEmpty) 'side': side};
}

/// 图形旋转后占用的宽度与高度，[size] 为图形的高度。
(double, double) skinExtent(SkinFigure figure, double size, double rotate) {
  final turn = rotate * math.pi / 180, sin = math.sin(turn).abs(), cos = math.cos(turn).abs(), wide = figure.width * size / 1000;
  return (wide * cos + size * sin, wide * sin + size * cos);
}

class SkinMark {
  bool get separateName => kind == 'text' && text == skinPageName && side == 'tr' && color.a == 1;

  const SkinMark(
    this.kind,
    this.side,
    this.size,
    this.color, {
    this.align = '',
    this.length = 0,
    this.pattern = '',
    this.width = 0,
    this.inset = 0,
    this.text = '',
    this.outline = 0,
    this.stretch = 1,
    this.spacing = 0,
    this.italic = false,
    this.rotate = 0,
    this.x = 0,
    this.y = 0,
    this.face = '',
    this.rows = 0,
    this.ink,
    this.label = '',
    this.figure,
  });

  /// bar 色条、corner 角标、bracket 角框、dots 渐淡的点阵、text 装饰文字、
  /// index 页码与页面名称的组合、shape 自带图形。
  final String kind;

  /// 色条为 left / right / top / bottom；自带图形见 [skinSpots]；其余为 tl / tr / br / bl。
  final String side;
  final double size;
  final Color color;

  /// 色条：solid、stripes 或 checker。
  final String align, pattern;
  final double length;

  /// 角框的线宽与内缩。
  final double width, inset;

  /// 装饰文字。
  final String text;
  final double outline, stretch, spacing;
  final bool italic;
  final double rotate, x, y;

  /// 装饰文字：bold 为粗体，mono 为等宽字体，line 为细线字母，或自带的字体 [SkinGlyphs]。页码组合没有指定时为空字符串。
  final Object face;

  /// 点阵的排数。
  final int rows;

  /// 页码组合里页码以外的文字颜色，与右侧的小字。
  final Color? ink;
  final String label;

  final SkinFigure? figure;

  Map<String, Object?> toJson() => {
        'kind': kind,
        kind == 'bar' ? 'side' : 'at': side,
        'size': size,
        'color': skinHex(color),
        ...switch (kind) {
          'bar' => {'align': align, 'length': length, 'pattern': pattern},
          'bracket' => {'width': width, 'inset': inset},
          'dots' => {'rows': rows},
          'index' => {'ink': skinHex(ink!), 'label': label, 'x': x, 'y': y, if (face != '') 'face': skinFaceJson(face)},
          'shape' => {'figure': figure!.toJson(), 'outline': outline, 'rotate': rotate, 'x': x, 'y': y},
          'text' => {'text': text, 'face': skinFaceJson(face), 'outline': outline, 'stretch': stretch, 'spacing': spacing, 'italic': italic, 'rotate': rotate, 'x': x, 'y': y},
          _ => const {},
        },
      };
}

/// 登录卡片的外框，宽屏上加宽到 [width]。reel 上下各有一个机壳，卡片从两端的开口之间展开；wide 只有加宽的卡片。
/// [src] 为左上角的图案，超出卡片的部分不显示。
class SkinFrame {
  const SkinFrame(this.kind, {required this.color, required this.text, required this.width, required this.vents, required this.arrow, required this.size, required this.x, required this.y, required this.rotate, this.src, this.face});
  final String kind, text;
  final Color color;
  final double width, size, x, y, rotate;
  final bool vents, arrow;
  final String? src;

  /// [text] 使用的自带字体。
  final SkinGlyphs? face;

  Map<String, Object?> toJson() => {
        'kind': kind, 'color': skinHex(color), 'text': text, 'width': width, 'vents': vents, 'arrow': arrow, 'size': size, 'x': x, 'y': y, 'rotate': rotate, 'src': ?src,
        if (face case final face?) 'face': skinFaceJson(face),
      };
}

/// 载入动画旁的文字，用字母轮廓绘制。各项的含义与装饰文字相同。
class SkinLabel {
  const SkinLabel(this.text, {this.face = 'line', this.size = 9, this.outline = 0, this.stretch = 1, this.spacing = 0.32, this.italic = false});
  final String text;

  /// 附带字形的名称，或自带的字体。
  final Object face;
  final double size, outline, stretch, spacing;
  final bool italic;

  Map<String, Object?> toJson() =>
      {'text': text, 'face': skinFaceJson(face), 'size': size, 'outline': outline, 'stretch': stretch, 'spacing': spacing, 'italic': italic};
}

/// 元件的动效，见 [skinMotions]。
class SkinMotion {
  const SkinMotion(this.kind, this.color, {this._seconds, this.speed, this._grow, this.words, this.plate, this.caps, this.next, this.face});
  final String kind;
  final Color color;
  final double? _seconds, _grow;

  /// drive：底纹每秒移动的像素数，以及是否显示按钮文字对应的英文。
  final double? speed;
  final bool? words;

  /// drive：英文使用的自带字体。
  final SkinGlyphs? face;

  /// 选项卡的 pop：横排的选中项是否画成斜边底板。[caps] 是竖排两端的横条，App 没有竖排的选项卡。
  final bool? plate, caps;

  /// “有新版本”的标记依次闪过的第二种颜色，[color] 为第一种。
  final Color? next;

  /// 一轮的秒数。
  double get seconds => _seconds ?? skinMotionSeconds[kind]!;

  /// 按钮与横排选项卡放大的百分比。
  double growOf(String part) => _grow ?? skinGrowOf(part);

  /// 来回变化的动效在 [now] 秒时的进度。
  double phase(double now) => .5 - .5 * math.cos(now * math.pi / seconds);

  Map<String, Object?> toJson() => {
        'kind': kind, 'color': skinHex(color), 'seconds': ?_seconds, 'grow': ?_grow, 'speed': ?speed, 'words': ?words, 'plate': ?plate, 'caps': ?caps,
        if (next case final next?) 'next': skinHex(next),
        if (face case final face?) 'face': skinFaceJson(face),
      };
}

/// 页面与登录页的动态背景。
///
/// - drift：底纹向 [to] 匀速移动，[speed] 为每秒像素数。
/// - particles：[count] 为每百万平方像素的粒子数。
/// - marquee：横向缓慢移动的一行大字；[size] 为字高，[y] 为垂直位置的百分比。
/// - bands：倾斜的特大文字与图形，分成两组缓慢移动；[angle] 为倾斜的度数，[lines] 依次替换默认的短句，[figures] 为 false 时不穿插图形。
/// - sweep：切换页面的过场，[color]、[next]、[last] 为三层色块，[stripes] 为斜线的间隔，[angle] 为斜线的角度，[edge] 为色块两侧的形状，
///   [band] 与 [ink] 为横带与名称的颜色，[seconds] 为全长。只用在页面。
/// - figure：由粒子聚成的骰子；[size] 为直径，[x] 与 [y] 为中心位置的百分比，[seconds] 为旋转一圈所需的时间。
///
/// 停止特效后，marquee、bands 与 figure 保持不动，particles 不显示。
class SkinEffect {
  const SkinEffect(this.kind, {this.to = '', this.speed = 0, this.color, this.next, this.size = 0, this.seconds = 0, this.style = '', this.shape = '', this.count = 0, this.text = '', this.stretch = 1, this.x = 0, this.y = 0,
      this.angle = 0, this.figures = true, this.lines = const [], this.last, this.band, this.ink, this.edge = '', this.stripes = 0, this.name = true, this.face, this.shapes = const [], this.particle});
  final String kind, to, style, shape, text, edge;
  final double speed, size, seconds, stretch, x, y, angle, stripes;
  final Color? color, next, last, band, ink;
  final bool figures, name;
  final List<String> lines;
  final int count;

  /// 文字使用的自带字体。
  final SkinGlyphs? face;

  /// bands：依次代替默认图形的自带图形。
  final List<SkinFigure> shapes;

  /// particles：自带图形，高度为 [size] 的两倍；没有时由 [shape] 决定。
  final SkinFigure? particle;

  Map<String, Object?> toJson() => {
        'kind': kind,
        ...switch (kind) {
          'drift' => {'to': to, 'speed': speed},
          'bands' => {'text': text, 'color': skinHex(color!), 'size': size, 'speed': speed, 'angle': angle, 'to': to, 'figures': figures, if (lines.isNotEmpty) 'lines': lines, if (shapes.isNotEmpty) 'shapes': [for (final shape in shapes) shape.toJson()]},
          'sweep' => {
              'color': skinHex(color!), 'next': skinHex(next!), 'last': skinHex(last!), 'seconds': seconds, 'to': to, 'edge': edge, 'stripes': stripes, 'angle': angle,
              'name': name, 'band': skinHex(band!), 'ink': skinHex(ink!),
            },
          'marquee' => {'text': text, 'color': skinHex(color!), 'size': size, 'stretch': stretch, 'y': y, 'to': to, 'speed': speed},
          'figure' => {'shape': shape, 'color': skinHex(color!), 'size': size, 'x': x, 'y': y, 'seconds': seconds},
          _ => {'style': style, 'shape': particle?.toJson() ?? shape, 'color': skinHex(color!), 'size': size, 'count': count, 'speed': speed},
        },
        if (face case final face?) 'face': skinFaceJson(face),
      };
}

class SkinShadow {
  const SkinShadow(this.color, this.x, this.y, this.blur);
  final Color color;
  final double x, y, blur;
  Map<String, Object?> toJson() => {'color': skinHex(color), 'x': x, 'y': y, 'blur': blur};
}

class SkinFont {
  const SkinFont({this.face, this.size, this.weight, this.spacing, this.upper, this.italic});
  /// 导航字体预设或皮肤自带的 [SkinGlyphs]。
  final Object? face;
  final double? size;
  final double? weight, spacing;
  final bool? upper, italic;
  Map<String, Object?> toJson() => {if (face != null) 'face': skinFaceJson(face!), 'size': ?size, 'weight': ?weight, 'spacing': ?spacing, 'upper': ?upper, 'italic': ?italic};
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
