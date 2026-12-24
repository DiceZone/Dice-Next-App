import 'skin_spec.dart';

/// 皮肤自带的图形与字体。保存的是轮廓而不是原来的文件，只含整数、绝对坐标的 M、L、Q、C、Z。
/// 读取规则与 WebUI 的 `src/skin/assets.ts` 相同。
class SkinFigure {
  const SkinFigure(this.width, this.path, [this.line]);

  /// 高度为 1000 时的宽度。
  final double width;
  final String path;

  /// 线条图形的粗细；没有时为填满的图形。
  final double? line;

  Map<String, Object?> toJson() => {'width': width, 'path': path, 'line': ?line};
}

/// 每个字的宽度与轮廓。大写字母的高度为 1000，基线在 1000。
typedef SkinGlyphs = Map<String, (int advance, String path)>;

class SkinAssets {
  const SkinAssets(this.shapes, this.fonts);
  final Map<String, SkinFigure> shapes;
  final Map<String, SkinGlyphs> fonts;
}

final _name = RegExp(r'^[\p{L}\p{N}][\p{L}\p{N}_-]{0,31}$', unicode: true);

/// “@名称”引用皮肤自带的图形或字体；不是这种写法时返回空字符串。
String skinAssetName(Object? value) => value is String && value.startsWith('@') && _name.hasMatch(value.substring(1)) ? value.substring(1) : '';

/// 轮廓是否符合 `(M点 (L点 | Q点 点 | C点 点 点)* Z?)+`，坐标最多五位。
bool _isOutline(String path) {
  var at = 0;
  int next() => at < path.length ? path.codeUnitAt(at) : 0;
  bool number() {
    if (next() == 0x2d) at++;
    final from = at;
    while (at - from < 5 && next() >= 0x30 && next() <= 0x39) {
      at++;
    }
    return at > from;
  }

  bool skip(int code) => next() == code && ++at > 0;
  bool point() => number() && skip(0x20) && number();
  const points = {0x4c: 1, 0x51: 2, 0x43: 3};
  do {
    if (!skip(0x4d) || !point()) return false;
    for (int? count; (count = points[next()]) != null;) {
      at++;
      for (var i = 0; i < count!; i++) {
        if (i > 0 && !skip(0x20) || !point()) return false;
      }
    }
    skip(0x5a);
  } while (at < path.length);
  return true;
}

final _digits = RegExp(r'^\d{1,5}$');

/// 每个字写成“宽度 轮廓”，空格等没有轮廓的字只有宽度。
(int, String)? _glyph(String char, Object? text) {
  if (text is! String || char.runes.length != 1 || text.length > skinGlyphLimit) return null;
  final gap = text.indexOf(' '), width = gap < 0 ? text : text.substring(0, gap), path = gap < 0 ? '' : text.substring(gap + 1);
  if (!_digits.hasMatch(width) || int.parse(width) > skinAdvanceLimit || gap >= 0 && !_isOutline(path)) return null;
  return (int.parse(width), path);
}

/// 读取 skin.json 的 shapes 与 fonts。有问题的一项会被忽略，其余照常使用。
SkinAssets readSkinAssets(Map<String, dynamic> input, void Function(String path, String code) report) {
  final shapes = <String, SkinFigure>{}, fonts = <String, SkinGlyphs>{};
  var total = 0;
  bool fits(int length) {
    if (total + length > skinAssetsLimit) return false;
    total += length;
    return true;
  }

  String shape(String name, Object? raw) {
    final map = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
    final (low, high) = skinShapeWidth;
    final width = map['width'], path = map['path'], line = map['line'], lined = map.containsKey('line');
    if (width is! num || width < low || width > high || path is! String || path.length > skinShapeLimit || !_isOutline(path)) return 'value';
    if (lined && (line is! num || line < 1 || line > 2000)) return 'value';
    if (!fits(path.length)) return 'asset_limit';
    shapes[name] = SkinFigure(width.roundToDouble(), path, line is num ? line.roundToDouble() : null);
    return '';
  }

  String font(String name, Object? raw) {
    if (raw is! Map<String, dynamic> || raw.isEmpty) return 'value';
    final glyphs = <String, (int, String)>{};
    var size = 0;
    for (final MapEntry(key: char, value: text) in raw.entries) {
      final glyph = _glyph(char, text);
      if (glyph == null) return 'value';
      glyphs[char] = glyph;
      size += glyph.$2.length;
    }
    if (raw.length > skinMostGlyphs || !fits(size)) return 'asset_limit';
    fonts[name] = glyphs;
    return '';
  }

  for (final (table, most, held, add) in [('shapes', skinMostShapes, shapes, shape), ('fonts', skinMostFonts, fonts, font)]) {
    if (!input.containsKey(table)) continue;
    final raw = input[table];
    if (raw is! Map<String, dynamic>) {
      report(table, 'value');
      continue;
    }
    for (final MapEntry(key: name, :value) in raw.entries) {
      final problem = !_name.hasMatch(name) ? 'value' : held.length >= most ? 'asset_limit' : add(name, value);
      if (problem.isNotEmpty) report('$table.$name', problem);
    }
  }
  return SkinAssets(shapes, fonts);
}

/// 页面名称与页码会用到的字。
final String skinPageChars = {...skinPages.join().split(''), ...skinLoginName.split(''), ...'0123456789'.split('')}.join();

/// 按字拆开；汉字、表情等占两个编码单位的字不会拆成两半。
List<String> skinChars(String text) => [for (final rune in text.runes) String.fromCharCode(rune)];

/// 只留下用得到的字。[face] 为附带的字形时原样返回。
Object skinSubset(Object face, String text) => face is SkinGlyphs ? {for (final char in skinChars(text).toSet()) char: ?face[char]} : face;

/// 可以用字母轮廓绘制的文字，最多 [max] 个字：字体 [face] 里有的字原样保留；其余转成大写，并去掉没有字形的字符。
String skinDrawable(String value, int max, [Object? face]) {
  final own = face is SkinGlyphs ? face : const <String, (int, String)>{};
  final kept = [
    for (final char in skinChars(value))
      if (own.containsKey(char)) char else ...char.toUpperCase().split('').where(skinTextChars.contains),
  ];
  return skinChars(kept.join().replaceAll(RegExp(' +'), ' ').trim()).take(max).join().trim();
}

/// [face] 写进 JSON 时的样子：附带字形的名称，或各个字的宽度与轮廓。
Object skinFaceJson(Object face) => face is SkinGlyphs ? {for (final MapEntry(:key, :value) in face.entries) key: [value.$1, value.$2]} : face;
