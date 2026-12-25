import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'skin.dart';
import 'skin_assets.dart';
import 'skin_spec.dart';

typedef _Report = void Function(String level, String path, String code, [String? detail]);

/// 读取一份 skin.json，规则与 WebUI 的 `src/skin/parse.ts` 相同。
///
/// - error：整份皮肤不能使用。
/// - warning：忽略有问题的那一项，其余照常使用。新版本才有的零件也按此处理。
({Skin? skin, List<SkinIssue> issues}) parseSkin(Object? input) {
  final issues = <SkinIssue>[];
  void report(String level, String path, String code, [String? detail]) => issues.add(SkinIssue(level, path, code, detail));

  if (input is! Map<String, dynamic>) {
    report('error', '', 'not_object');
    return (skin: null, issues: issues);
  }
  if (input['format'] != skinFormat) {
    report('error', 'format', 'format', '${input['format'] ?? 'undefined'}');
    return (skin: null, issues: issues);
  }
  final rawId = input['id'];
  final id = rawId is String && RegExp(r'^[a-z0-9][a-z0-9-]{1,47}$').hasMatch(rawId) ? rawId : '';
  if (id.isEmpty) report('error', 'id', 'id');
  final name = _localized(input['name']);
  if (name.isEmpty) report('error', 'name', 'name');

  final source = _object(input['colors']) ?? const {};
  final modes = [for (final mode in SkinMode.values) if (_object(source[mode.name]) != null) mode];
  if (modes.isEmpty) report('error', 'colors', 'colors');
  if (issues.isNotEmpty) return (skin: null, issues: issues);

  final colors = <SkinMode, Map<String, Color>>{};
  for (final mode in SkinMode.values) {
    // 只提供一种明暗时，另一种沿用它：App 会固定在该模式。
    final from = modes.contains(mode) ? mode : modes.first;
    colors[mode] = _palette(_object(source[from.name])!, from, mode == from ? report : _silent);
  }

  final assets = readSkinAssets(input, (path, code) => report('warning', path, code));
  final rawParts = _object(input['parts']) ?? const {};
  for (final key in rawParts.keys) {
    if (!skinParts.containsKey(key) && !skinGroups.contains(key)) report('warning', 'parts.$key', 'unknown_part');
  }

  final parts = <String, Map<SkinMode, SkinPart>>{};
  for (final MapEntry(key: part, value: spec) in skinParts.entries) {
    final group = part.contains('.') ? part.substring(0, part.indexOf('.')) : '';
    final parent = skinInherits[part];
    final own = _object(rawParts[part]);
    // 继承来的内容有问题时，指出它原本所在的零件。
    final layers = [
      if (skinGroups.contains(group))
        if (_object(rawParts[group]) case final raw?) (raw, part),
      if (_object(rawParts[parent]) case final raw?) (raw, parent!),
      if (own != null) (own, part),
    ];
    if (layers.isEmpty) continue;
    parts[part] = {
      for (final mode in SkinMode.values)
        mode: _part(part, spec, layers, own,
            _Reader(part, modes.contains(mode) ? mode : modes.first, colors[mode]!, spec.allows, assets, mode == modes.first ? report : _silent)),
    };
  }

  final skin = Skin(
    id: id,
    name: name,
    version: _text(input['version'], 32),
    author: _text(input['author'], 64),
    description: _localized(input['description'], 300),
    modes: modes,
    colors: colors,
    parts: parts,
  );
  for (final mode in modes) {
    _checkContrast(skin, mode, report);
  }
  // 同一处问题在继承它的每个零件上都会出现一次，只保留第一条。
  final seen = <String>{};
  return (skin: skin, issues: [for (final issue in issues) if (seen.add('${issue.level}|${issue.path}|${issue.code}')) issue]);
}

void _silent(String level, String path, String code, [String? detail]) {}

SkinPart _part(String part, SkinPartSpec spec, List<(Map<String, dynamic>, String)> layers, Map<String, dynamic>? own, _Reader reader) {
  var normal = SkinBox.empty;
  for (final (layer, from) in layers) {
    normal = normal.merge(reader.box(layer, 'parts.$from'));
  }
  // 动效属于整个元件，不按状态分别设置。
  final inState = _Reader(part, reader.mode, reader.palette, [for (final key in reader.allows) if (key != 'motion') key], reader.assets, reader.report);
  final states = <SkinState, SkinBox>{};
  for (final state in spec.states) {
    final overrides = [for (final (layer, _) in layers) ?_object(_object(layer['states'])?[state.name])];
    if (overrides.isEmpty) continue;
    var result = normal;
    for (final override in overrides) {
      result = result.merge(inState.box(override, 'parts.$part.states.${state.name}'));
    }
    states[state] = result;
  }
  for (final (layer, _) in layers) {
    for (final name in (_object(layer['states']) ?? const {}).keys) {
      final state = SkinState.values.where((item) => item.name == name).firstOrNull;
      if (state == null || (identical(layer, own) && !spec.states.contains(state))) {
        reader.report('warning', 'parts.$part.states.$name', 'unknown_state');
      }
    }
  }
  return SkinPart(normal, states);
}

Map<String, dynamic>? _object(Object? value) => value is Map<String, dynamic> ? value : null;

String _text(Object? value, int max) {
  if (value is! String) return '';
  final trimmed = value.trim();
  return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
}

Map<String, String> _localized(Object? value, [int max = 40]) {
  if (value is String) return _text(value, max).isEmpty ? const {} : {'zh-Hans': _text(value, max)};
  final map = _object(value) ?? const {};
  return {
    for (final MapEntry(:key, value: item) in map.entries)
      if (const ['zh-Hans', 'zh-Hant', 'en', 'ja'].contains(key) && _text(item, max).isNotEmpty) key: _text(item, max),
  };
}

Map<String, Color> _palette(Map<String, dynamic> raw, SkinMode mode, _Report report) {
  final result = <String, Color>{};
  for (final key in skinColorKeys) {
    final color = parseSkinHex(raw[key]);
    if (raw[key] != null && color == null) report('warning', 'colors.${mode.name}.$key', 'color');
    result[key] = color ?? result[skinColorFallbacks[key]] ?? parseSkinHex(skinDefaultColors[mode]![key])!;
  }
  for (final key in raw.keys) {
    if (!skinColorKeys.contains(key)) report('warning', 'colors.${mode.name}.$key', 'unknown_color');
  }
  return result;
}

final _reference = RegExp(r'^\$([a-zA-Z]+)(?:/(\d{1,3}))?$');
final _imagePath = RegExp(r'^images/[A-Za-z0-9][A-Za-z0-9._-]{0,79}\.(?:png|webp|jpe?g)$');

double _number(Object? value, double min, double max, double fallback) =>
    value is num && value.isFinite ? math.min(max, math.max(min, value.toDouble())) : fallback;

String? _image(Object? value) => value is String && _imagePath.hasMatch(value) && !value.contains('..') ? value : null;

class _Reader {
  const _Reader(this.part, this.mode, this.palette, this.allows, this.assets, this.report);
  final String part;
  final SkinMode mode;
  final Map<String, Color> palette;
  final List<String> allows;
  final SkinAssets assets;
  final _Report report;

  /// 引用的自带图形；没有这个图形时给出提示。
  SkinFigure? figure(Object? value, String path) {
    final name = skinAssetName(value), found = assets.shapes[name];
    if (found == null) name.isEmpty ? report('warning', path, 'value') : report('warning', path, 'missing_shape', name);
    return found;
  }

  /// 自带的字体；没有指定，或指定的是附带的字形时为 null。
  SkinGlyphs? ownFace(Object? value, String path) {
    final name = skinAssetName(value), found = assets.fonts[name];
    if (name.isNotEmpty && found == null) report('warning', '$path.face', 'missing_font', name);
    return found;
  }

  Object face(Object? value, List<String> options, String fallback, String path) =>
      ownFace(value, path) ?? (options.contains(value) ? value! : fallback);

  static SkinGlyphs? _part(SkinGlyphs? face, String text) => face == null ? null : skinSubset(face, text) as SkinGlyphs;

  /// "#RRGGBB"、"#RRGGBBAA"、"$token"、"$token/60"，或 { light, dark }。
  Color? color(Object? value, String path) {
    final picked = value is Map<String, dynamic> ? value[mode.name] : value;
    final direct = parseSkinHex(picked);
    if (direct != null) return direct;
    final match = picked is String ? _reference.firstMatch(picked) : null;
    final base = palette[match?.group(1)];
    final percent = int.parse(match?.group(2) ?? '100');
    if (base == null || percent > 100) {
      report('warning', path, 'color');
      return null;
    }
    return base.withAlpha((base.a * 255 * percent / 100).round());
  }

  SkinBox box(Map<String, dynamic> source, String path) {
    final result = <String, Object?>{};
    void bad(String key, [String code = 'value']) => report('warning', '$path.$key', code);
    final raw = <String, dynamic>{};
    for (final MapEntry(:key, :value) in source.entries) {
      if (allows.contains(key)) {
        raw[key] = value;
      } else if (key != 'states') {
        bad(key, 'unknown_property');
      }
    }

    /// 写明为 null 时记为“去掉”；不是对象时报告错误；否则交给 [read]。
    void property(String key, Object? Function(Map<String, dynamic> value) read) {
      if (!raw.containsKey(key)) return;
      final value = raw[key];
      if (value == null) {
        result[key] = null;
      } else if (value is Map<String, dynamic>) {
        final parsed = read(value);
        if (parsed != null) result[key] = parsed;
      } else {
        bad(key);
      }
    }

    if (raw.containsKey('fill')) {
      final fill = raw['fill'];
      if (fill == null) {
        result['fill'] = null;
      } else if (fill is Map<String, dynamic> && fill.containsKey('from')) {
        final from = color(fill['from'], '$path.fill.from'), to = color(fill['to'], '$path.fill.to');
        if (from != null && to != null) result['fill'] = SkinGradient(from, to, _number(fill['angle'], 0, 360, 180));
      } else if (color(fill, '$path.fill') case final value?) {
        result['fill'] = value;
      }
    }
    for (final key in ['text', 'accent', 'iconColor']) {
      if (!raw.containsKey(key)) continue;
      if (color(raw[key], '$path.$key') case final value?) result[key] = value;
    }
    if (raw.containsKey('iconSize')) {
      if (raw['iconSize'] is num) {
        result['iconSize'] = _number(raw['iconSize'], 16, 40, 28);
      } else {
        bad('iconSize');
      }
    }
    property('border', (border) {
      final value = color(border['color'] ?? r'$border', '$path.border.color');
      return value == null ? null : SkinBorder(value, _number(border['width'], 0.5, 4, 1));
    });
    if (raw.containsKey('shape')) {
      final shape = _object(raw['shape']);
      if (const ['round', 'cut', 'pill'].contains(shape?['style'])) {
        final size = shape!['size'];
        final corners = size is List && size.length == 4 ? size : [size, size, size, size];
        result['shape'] = SkinShape(shape['style'] as String, [for (final corner in corners) _number(corner, 0, 32, 0)]);
      } else if (shape?['style'] == 'custom') {
        final found = figure(shape!['shape'], '$path.shape.shape'), slice = shape['slice'];
        if (found != null) {
          result['shape'] = SkinShape('custom', const [0, 0, 0, 0],
              SkinPlate(found, _number(shape['height'], 8, 400, 40), [for (final side in slice is List && slice.length == 4 ? slice : const [12, 12, 12, 12]) _number(side, 0, 200, 12)]));
        }
      } else {
        bad('shape');
      }
    }
    property('image', (image) {
      final src = _image(image['src']), slice = image['slice'];
      if (src == null || slice is! List || slice.length != 4 || !slice.every((edge) => edge is num && edge >= 0 && edge <= 512)) {
        bad('image');
        return null;
      }
      return SkinImage(src, [for (final edge in slice) (edge as num).toDouble()], _number(image['scale'], 1, 4, 1));
    });
    property('texture', (texture) {
      final parsed = _texture(texture, '$path.texture');
      if (parsed == null && texture['kind'] != 'shape') bad('texture');
      return parsed;
    });
    if (raw.containsKey('marks')) {
      final marks = raw['marks'];
      if (marks == null) {
        result['marks'] = null;
      } else if (marks is List) {
        result['marks'] = [for (final (i, mark) in marks.take(skinMaxMarks).indexed) ?_mark(mark, '$path.marks.$i')];
        if (marks.length > skinMaxMarks) bad('marks', 'too_many');
      } else {
        bad('marks');
      }
    }
    property('shadow', (shadow) {
      final value = color(shadow['color'], '$path.shadow.color');
      return value == null ? null : SkinShadow(value, _number(shadow['x'], -16, 16, 0), _number(shadow['y'], -16, 16, 0), _number(shadow['blur'], 0, 48, 0));
    });
    if (raw.containsKey('font')) {
      if (_object(raw['font']) case final font?) {
        Object? typeface;
        double? size;
        if (part == 'brand' || part == 'breadcrumb') {
          if (font['size'] is num) {
            size = part == 'brand' ? _number(font['size'], 12, 28, 18) : _number(font['size'], 10, 22, 12);
          } else if (font.containsKey('size')) {
            bad('font.size');
          }
          final name = font['face'];
          if (skinAssetName(name).isNotEmpty) {
            final own = ownFace(name, '$path.font');
            typeface = part == 'brand' ? _part(own, 'Dice!NextDICE!NEXT') : own;
          } else if (const ['system', 'sans', 'serif', 'mono'].contains(name)) {
            typeface = name;
          } else if (font.containsKey('face')) {
            bad('font.face');
          }
        }
        result['font'] = SkinFont(
          face: typeface,
          size: size,
          weight: font.containsKey('weight') ? (_number(font['weight'], 400, 800, 500) / 100).round() * 100.0 : null,
          spacing: font.containsKey('spacing') ? _number(font['spacing'], 0, 0.2, 0) : null,
          upper: font.containsKey('upper') ? font['upper'] == true : null,
          italic: font.containsKey('italic') ? font['italic'] == true : null,
        );
      } else {
        bad('font');
      }
    }
    void choice(String key, List<String> options) {
      if (!raw.containsKey(key)) return;
      if (options.contains(raw[key])) {
        result[key] = raw[key];
      } else {
        bad(key);
      }
    }

    choice('place', skinPlaces);
    if (_object(raw['spinner']) case final spinner? when spinner['kind'] == 'shape') {
      final found = figure(spinner['shape'], '$path.spinner.shape'), move = skinSpinMoves.containsKey(spinner['move']) ? spinner['move'] as String : 'spin';
      if (found != null) {
        result['spinner'] = SkinSpinner(found, size: _number(spinner['size'], 12, 240, 48), move: move, seconds: _number(spinner['seconds'], 0.2, 6, skinSpinMoves[move]!));
      }
    } else {
      choice('spinner', skinSpinners);
    }
    if (raw.containsKey('symbol')) {
      if (figure(raw['symbol'], '$path.symbol') case final symbol?) result['symbol'] = symbol;
    }
    if (raw.containsKey('thickness')) result['thickness'] = _number(raw['thickness'], 1, 16, 4);
    if (raw.containsKey('blur')) result['blur'] = _number(raw['blur'], 0, 32, 12);
    if (raw.containsKey('label')) {
      // “有新版本”的标记很小，字数较少，默认为粗体、不加字间距。
      final sign = part == 'sign.new', from = _object(raw['label']) ?? {'text': raw['label']};
      final look = face(from['face'], sign ? const ['bold', 'mono'] : skinFaces, sign ? 'bold' : 'line', '$path.label'), text = _label(from['text'], look, sign ? 8 : 24);
      result['label'] = SkinLabel(text,
          face: skinSubset(look, text),
          size: _number(from['size'], 6, 32, 9),
          outline: sign ? 0 : _number(from['outline'], 0, 2, 0),
          stretch: _number(from['stretch'], 0.5, 1.6, 1),
          spacing: _number(from['spacing'], 0, 1, sign ? 0 : 0.32),
          italic: from['italic'] == true);
    }
    property('frame', (frame) {
      final kind = frame['kind'], value = skinFrameKinds.contains(kind) ? color(frame['color'] ?? '#262626', '$path.frame.color') : null;
      if (value == null) {
        bad('frame');
        return null;
      }
      final src = _image(frame['src']), own = ownFace(frame['face'], '$path.frame'), text = _label(frame['text'], own);
      if (src == null && frame.containsKey('src')) bad('frame.src');
      return SkinFrame(kind as String,
          color: value,
          text: text,
          face: _part(own, text),
          width: _number(frame['width'], 480, 960, 704),
          vents: frame['vents'] != false,
          arrow: frame['arrow'] != false,
          size: _number(frame['size'], 120, 800, 420),
          x: _number(frame['x'], -400, 400, -96),
          y: _number(frame['y'], -400, 400, -104),
          rotate: _number(frame['rotate'], -45, 45, 0),
          src: src);
    });
    property('motion', (motion) {
      final kind = motion['kind'], value = skinMotionsOf(part).contains(kind) ? color(motion['color'] ?? skinMotionColor(kind as String), '$path.motion.color') : null;
      if (value == null) {
        bad('motion');
        return null;
      }
      final drive = kind == 'drive', tab = kind == 'pop' && part == 'tabs.item';
      double? option(String key, double min, double max, double fallback) => motion.containsKey(key) ? _number(motion[key], min, max, fallback) : null;
      return SkinMotion(kind as String, value,
          seconds: option('seconds', 0.2, 6, skinMotionSeconds[kind]!),
          words: drive ? motion['words'] != false : null,
          face: drive ? _part(ownFace(motion['face'], '$path.motion'), skinTextChars) : null,
          speed: drive ? option('speed', 4, 120, skinWordsSpeed) : null,
          grow: (drive || kind == 'pop') && skinGrows(part) ? option('grow', 0, 15, skinGrowOf(part)) : null,
          next: part != 'sign.new' ? null : color(motion['next'] ?? skinHopNext, '$path.motion.next') ?? parseSkinHex(skinHopNext),
          plate: tab ? motion['plate'] != false : null,
          caps: tab ? motion['caps'] != false : null);
    });
    if (raw.containsKey('effects')) {
      final effects = raw['effects'];
      if (effects == null) {
        result['effects'] = null;
      } else if (effects is List) {
        final list = <SkinEffect>[];
        for (final (i, item) in effects.indexed) {
          final parsed = _effect(item, '$path.effects.$i');
          if (parsed == null || list.any((other) => other.kind == parsed.kind)) {
            bad('effects.$i');
          } else {
            list.add(parsed);
          }
        }
        result['effects'] = list;
      } else {
        bad('effects');
      }
    }
    if (raw.containsKey('pad')) {
      final pad = raw['pad'];
      result['pad'] = [for (final side in pad is List && pad.length == 4 ? pad : [pad, pad, pad, pad]) _number(side, 0, 24, 0)];
    }
    return SkinBox(result);
  }

  SkinTexture? _texture(Map<String, dynamic> raw, String path) {
    final kind = raw['kind'];
    if (kind == 'image') {
      final src = _image(raw['src']);
      return src == null ? null : SkinTexture('image', src: src, scale: _number(raw['scale'], 1, 4, 1), fit: raw['fit'] == 'cover' ? 'cover' : 'tile');
    }
    if (kind == 'shape') {
      final found = figure(raw['shape'], '$path.shape'), value = color(raw['color'] ?? r'$foreground/8', '$path.color');
      if (found == null || value == null) return null;
      return SkinTexture('shape',
          figure: found,
          color: value,
          size: _number(raw['size'], 6, 400, 32),
          gap: _number(raw['gap'], 0, 400, 16),
          rotate: _number(raw['rotate'], -180, 180, 0),
          stagger: raw['stagger'] != false);
    }
    final range = skinTextureSizes[kind];
    if (range == null) return null;
    final value = color(raw['color'] ?? r'$foreground/8', '$path.color');
    if (value == null) return null;
    final (min, max, fallback) = range;
    return SkinTexture(kind as String,
        color: value, size: _number(raw['size'], min, max, fallback), side: kind != 'halftone' ? '' : raw['side'] == 'top' ? 'top' : 'bottom');
  }

  SkinEffect? _effect(Object? source, String path) {
    final raw = _object(source), kind = raw?['kind'];
    String pick(String key, List<String> options, String fallback) => options.contains(raw![key]) ? raw[key] as String : fallback;
    if (kind == 'drift') return SkinEffect('drift', to: pick('to', skinDrifts, 'left'), speed: _number(raw!['speed'], 2, 60, 8));
    if (!const ['particles', 'marquee', 'bands', 'figure'].contains(kind) && (kind != 'sweep' || part != 'page')) return null;
    final value = color(raw!['color'] ?? r'$primary/40', '$path.color');
    if (value == null) return null;
    final own = ownFace(raw['face'], path);
    if (kind == 'figure') {
      return SkinEffect('figure',
          shape: pick('shape', skinDice, 'all'),
          color: value,
          size: _number(raw['size'], 120, 900, 480),
          x: _number(raw['x'], 0, 100, 50),
          y: _number(raw['y'], 0, 100, 50),
          seconds: _number(raw['seconds'], 8, 90, 24));
    }
    if (kind == 'sweep') {
      final next = color(raw['next'] ?? r'$primary', '$path.next');
      final last = color(raw['last'] ?? r'$background', '$path.last');
      final band = color(raw['band'] ?? '#000000', '$path.band'), ink = color(raw['ink'] ?? '#FFFFFF', '$path.ink');
      if (next == null || last == null || band == null || ink == null) return null;
      return SkinEffect('sweep',
          color: value,
          next: next,
          last: last,
          band: band,
          ink: ink,
          seconds: _number(raw['seconds'], 0.4, 2, 0.8),
          to: raw['to'] == 'right' ? 'right' : 'left',
          edge: pick('edge', skinSweepEdges, 'arrow'),
          stripes: _number(raw['stripes'], 0, 40, 0),
          angle: _number(raw['angle'], 0, 180, 40),
          name: raw['name'] != false,
          face: _part(own, skinPageChars));
    }
    if (kind == 'bands') {
      final text = _label(raw['text'] ?? 'DICE!NEXT', own), source = raw['lines'], items = raw['shapes'];
      final lines = [
        for (final line in (source is List ? source : const []).take(8))
          if (line is String) if (_bandLine(line, own) case final text when text.isNotEmpty) text,
      ];
      final shapes = [for (final (i, item) in (items is List ? items : const []).take(12).indexed) ?figure(item, '$path.shapes.$i')];
      if (text.isEmpty) return null;
      return SkinEffect('bands',
          text: text,
          color: value,
          size: _number(raw['size'], 48, 640, 120),
          speed: _number(raw['speed'], 2, 60, 14),
          angle: _number(raw['angle'], -45, 45, 14),
          to: raw['to'] == 'right' ? 'right' : 'left',
          figures: raw['figures'] != false,
          lines: lines,
          shapes: shapes,
          face: _part(own, '$text${lines.join()}$skinTextChars'));
    }
    if (kind == 'marquee') {
      final text = _label(raw['text'] ?? 'DICE!NEXT', own);
      if (text.isEmpty) return null;
      return SkinEffect('marquee',
          face: _part(own, text),
          text: text,
          color: value,
          size: _number(raw['size'], 60, 640, 220),
          stretch: _number(raw['stretch'], 0.5, 1.6, 1),
          y: _number(raw['y'], -50, 150, 100),
          to: raw['to'] == 'right' ? 'right' : 'left',
          speed: _number(raw['speed'], 2, 60, 14));
    }
    return SkinEffect('particles',
        style: pick('style', skinParticles, 'float'),
        shape: raw['shape'] == 'square' ? 'square' : 'dot',
        particle: skinAssetName(raw['shape']).isEmpty ? null : figure(raw['shape'], '$path.shape'),
        color: value,
        size: _number(raw['size'], 1, 40, 2),
        count: _number(raw['count'], 5, 150, 40).round(),
        speed: _number(raw['speed'], 2, 120, 16));
  }

  static String _label(Object? value, [Object? face, int max = 24]) => value is String ? skinDrawable(value, max, face) : '';

  /// 字带里的短句；用 | 分成最多三行。
  static String _bandLine(String value, SkinGlyphs? face) => value.split('|').take(3).map((line) => skinDrawable(line, 80, face)).where((line) => line.isNotEmpty).join('|');

  String _markText(Object? value, Object face) {
    if (value == skinPageName) return skinNamedParts.contains(part) ? skinPageName : '';
    return value is String ? skinDrawable(value, 48, face) : '';
  }

  SkinMark? _mark(Object? source, String path) {
    final raw = _object(source);
    final value = raw == null ? null : color(raw['color'] ?? r'$primary', '$path.color');
    if (raw != null && value != null) {
      final corner = const ['tl', 'tr', 'br', 'bl'].contains(raw['at']) ? raw['at'] as String : null;
      if (raw['kind'] == 'corner' && corner != null) {
        return SkinMark('corner', corner, _number(raw['size'], 2, 32, 8), value);
      }
      if (raw['kind'] == 'bar' && const ['left', 'right', 'top', 'bottom'].contains(raw['side'])) {
        return SkinMark('bar', raw['side'] as String, _number(raw['size'], 1, 16, 3), value,
            align: const ['start', 'end'].contains(raw['align']) ? raw['align'] as String : 'center',
            length: _number(raw['length'], 5, 100, 100),
            pattern: const ['stripes', 'checker'].contains(raw['pattern']) ? raw['pattern'] as String : 'solid');
      }
      if (raw['kind'] == 'bracket' && corner != null) {
        return SkinMark('bracket', corner, _number(raw['size'], 4, 48, 12), value,
            width: _number(raw['width'], 1, 6, 2), inset: _number(raw['inset'], 0, 24, 0));
      }
      if (raw['kind'] == 'dots' && corner != null) {
        return SkinMark('dots', corner, _number(raw['size'], 4, 24, 8), value, rows: _number(raw['rows'], 6, 60, 28).round());
      }
      if (raw['kind'] == 'index' && corner != null && skinNamedParts.contains(part)) {
        final ink = color(raw['ink'] ?? r'$foreground', '$path.ink'), own = ownFace(raw['face'], path), label = _label(raw['label'], own);
        if (ink != null) {
          return SkinMark('index', corner, _number(raw['size'], 24, 200, 72), value,
              ink: ink, label: label, face: _part(own, '$skinPageChars$label') ?? '', x: _number(raw['x'], -64, 64, 0), y: _number(raw['y'], -64, 64, 0));
        }
      }
      if (raw['kind'] == 'shape' && skinSpots.contains(raw['at'])) {
        final found = figure(raw['shape'], '$path.shape');
        if (found == null) return null;
        return SkinMark('shape', raw['at'] as String, _number(raw['size'], 4, 800, 32), value,
            figure: found,
            outline: _number(raw['outline'], 0, 12, 0),
            rotate: _number(raw['rotate'], -180, 180, 0),
            x: _number(raw['x'], -400, 400, 0),
            y: _number(raw['y'], -400, 400, 0));
      }
      if (raw['kind'] == 'text' && corner != null) {
        final look = face(raw['face'], skinFaces, 'bold', path), text = _markText(raw['text'], look);
        if (text.isNotEmpty) {
          return SkinMark('text', corner, _number(raw['size'], 6, 160, 24), value,
              text: text,
              face: skinSubset(look, text == skinPageName ? skinPageChars : text),
              outline: _number(raw['outline'], 0, 4, 0),
              stretch: _number(raw['stretch'], 0.5, 1.6, 1),
              spacing: _number(raw['spacing'], 0, 1, 0),
              italic: raw['italic'] == true,
              rotate: raw['rotate'] == 90 || raw['rotate'] == -90 ? (raw['rotate'] as num).toDouble() : 0,
              x: _number(raw['x'], -64, 64, 0),
              y: _number(raw['y'], -64, 64, 0));
        }
      }
    }
    report('warning', path, 'value');
    return null;
  }
}

const _surfaces = {
  'page': 'background', 'loading': 'background', 'page.header': 'background', 'page.title': 'background', 'topbar': 'card',
  'sidebar': 'sidebar', 'brand': 'sidebar', 'nav.item': 'sidebar', 'nav.destructive': 'sidebar',
  'dialog': 'card', 'menu': 'popover', 'menu.item': 'popover', 'tooltip': 'popover',
};

void _checkContrast(Skin skin, SkinMode mode, _Report report) {
  final colors = skin.colors[mode]!;
  for (final (front, back, least) in const [
    ('foreground', 'background', 4.5), ('cardForeground', 'card', 4.5), ('popoverForeground', 'popover', 4.5),
    ('foreground', 'sidebar', 4.5), ('primaryForeground', 'primary', 4.5), ('primaryText', 'card', 4.5),
    ('mutedForeground', 'card', 4.5), ('mutedForeground', 'background', 4.5), ('destructiveForeground', 'destructive', 3.0),
  ]) {
    // 侧栏指定了独立文字色时，下面按零件的实际文字色和底色检查。
    if (back == 'sidebar' && skin.parts['sidebar']?[mode]?.normal.text != null) continue;
    final under = skinFlatten(colors[back]!, colors['background']!);
    final ratio = skinContrast(skinFlatten(colors[front]!, under), under);
    if (ratio < least) report('warning', 'colors.${mode.name}.$front', 'contrast', '$back ${ratio.toStringAsFixed(1)}');
  }
  for (final MapEntry(key: part, value: entry) in skin.parts.entries) {
    final parent = skin.parts[skinInherits[part]]?[mode];
    if (parent != null && jsonEncode(parent.toJson()) == jsonEncode(entry[mode]!.toJson())) continue;
    final base = colors[_surfaces[part] ?? 'card']!;
    // 选项与菜单项放在各自的底上。
    final holder = switch (part) { 'tabs.item' => 'tabs', 'menu.item' => 'menu', 'brand' => 'sidebar', 'breadcrumb' => 'topbar', _ => null };
    final held = skin.parts[holder]?[mode]?.normal.values['fill'];
    final under = held is Color ? skinFlatten(held, base) : base;
    for (final (state, box) in [('', entry[mode]!.normal), for (final item in entry[mode]!.states.entries) (item.key.name, item.value)]) {
      if (box.text == null || box.image != null || state == 'disabled') continue;
      final fill = box.values['fill'];
      final ratio = [
        for (final color in switch (fill) { SkinGradient() => [fill.from, fill.to], Color() => [fill], _ => [under] })
          skinContrast(skinFlatten(box.text!, skinFlatten(color, under)), skinFlatten(color, under)),
      ].reduce(math.min);
      if (ratio < 4.5) report('warning', 'parts.$part${state.isEmpty ? '' : '.states.$state'}.${mode.name}', 'contrast', ratio.toStringAsFixed(1));
    }
  }
}
