import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'skin.dart';
import 'skin_parser.dart';

/// 皮肤包：zip 文件，内含 skin.json 与 images/。web.css 只供 WebUI 使用，App 不读取。
class SkinPack {
  const SkinPack(this.skin, this.issues, this.images, this.bytes, {this.hasCss = false});
  final Skin skin;
  final List<SkinIssue> issues;

  /// 键为 `images/...`，值为图片文件的内容。
  final Map<String, Uint8List> images;

  /// 可以直接保存或转交他人的 zip 文件。
  final Uint8List bytes;
  final bool hasCss;
}

/// [problem] 对应 `skin_editor.pack_*` 的文案。上限与 WebUI 的 src/skin/pack.ts 相同。
class SkinPackException implements Exception {
  const SkinPackException(this.problem, {this.detail = '', this.issues = const []});
  final String problem;
  final String detail;
  final List<SkinIssue> issues;
  @override
  String toString() => 'SkinPackException($problem $detail)';
}

const _maxFile = 8 << 20, _maxManifest = 256 << 10, _maxImage = 1 << 20, _maxImages = 3 << 20, _maxCount = 64, _maxSide = 4096;
final _imageName = RegExp(r'^images/[A-Za-z0-9][A-Za-z0-9._-]{0,79}\.(?:png|webp|jpe?g)$');

/// 检查结果对应的文案键，与 WebUI 的 issueKey 相同。
String skinIssueKey(String code) => 'issue_${code.startsWith('unknown_') ? 'unknown' : code == 'not_object' ? 'value' : code}';

/// 连接多个完整句子：英文之间留空格，中文与日文之间不留。
String joinSentences(Iterable<String> parts) => parts.join(' ').replaceAll('。 ', '。');

/// 打开皮肤包；也接受单独的 skin.json。
Future<SkinPack> openSkinPack(Uint8List bytes) async {
  if (bytes.length > _maxFile) throw const SkinPackException('too_large');
  if (bytes.length < 2 || bytes[0] != 0x50 || bytes[1] != 0x4b) {
    final (skin, issues) = _parse(bytes);
    return SkinPack(skin, [...issues, ..._missing(skin, const {})], const {}, writeSkinZip({'skin.json': bytes}));
  }
  final List<SkinZipEntry> entries;
  try {
    entries = readSkinZip(bytes);
  } catch (_) {
    throw const SkinPackException('not_pack');
  }
  // 压缩文件夹时，内容可能多套一层目录。
  final manifests = entries.where((entry) => RegExp(r'^(?:[^/]+/)?skin\.json$').hasMatch(entry.name)).toList()
    ..sort((a, b) => a.name.length - b.name.length);
  if (manifests.isEmpty) throw const SkinPackException('no_manifest');
  final root = manifests.first.name.substring(0, manifests.first.name.length - 'skin.json'.length);
  Uint8List read(SkinZipEntry entry, int limit, String problem) {
    if (entry.size > limit) throw SkinPackException(problem, detail: entry.name.substring(root.length));
    try {
      return entry.read();
    } catch (_) {
      throw const SkinPackException('not_pack');
    }
  }

  final (skin, issues) = _parse(read(manifests.first, _maxManifest, 'too_large'));
  final pictures = [
    for (final entry in entries)
      if (entry.name.startsWith(root) && _imageName.hasMatch(entry.name.substring(root.length))) entry,
  ];
  if (pictures.length > _maxCount || pictures.fold(0, (sum, entry) => sum + entry.size) > _maxImages) throw const SkinPackException('too_large');
  final images = <String, Uint8List>{};
  for (final entry in pictures) {
    final name = entry.name.substring(root.length), data = read(entry, _maxImage, 'image');
    if (!await _usable(data)) throw SkinPackException('image', detail: name);
    images[name] = data;
  }
  return SkinPack(
    skin,
    [...issues, ..._missing(skin, images)],
    images,
    bytes,
    hasCss: entries.any((entry) => entry.name == '${root}web.css' && entry.size > 0),
  );
}

List<SkinIssue> _missing(Skin skin, Map<String, Uint8List> images) =>
    [for (final src in skinImages(skin)) if (!images.containsKey(src)) SkinIssue('warning', src, 'missing_image')];

(Skin, List<SkinIssue>) _parse(Uint8List bytes) {
  if (bytes.length > _maxManifest) throw const SkinPackException('too_large');
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    throw const SkinPackException('manifest');
  }
  if (json is! Map<String, dynamic>) throw const SkinPackException('manifest');
  final (:skin, :issues) = parseSkin(json);
  if (skin == null) throw SkinPackException('rejected', issues: [for (final issue in issues) if (issue.level == 'error') issue]);
  return (skin, issues);
}

/// 以文件内容而不是扩展名判断图片格式，并在解码前检查尺寸。
Future<bool> _usable(Uint8List data) async {
  bool at(int start, List<int> bytes) => data.length >= start + bytes.length && [for (var i = 0; i < bytes.length; i++) data[start + i] == bytes[i]].every((same) => same);
  final known = at(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) || at(0, [0xff, 0xd8, 0xff]) || at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits);
  if (!known) return false;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(data));
    if (descriptor.width > _maxSide || descriptor.height > _maxSide) return false;
    final codec = await descriptor.instantiateCodec();
    (await codec.getNextFrame()).image.dispose();
    codec.dispose();
    descriptor.dispose();
    return true;
  } catch (_) {
    return false;
  }
}

/// 皮肤引用的全部图片。
Set<String> skinImages(Skin skin) => {
      for (final modes in skin.parts.values)
        for (final part in modes.values)
          for (final box in [part.normal, ...part.states.values]) ...[
            if (box.image case final image?) image.src,
            if (box.texture case final texture? when texture.kind == 'image') texture.src,
            ?box.frame?.src,
          ],
    };

/* ── zip ─────────────────────────────────────────────────── */

class SkinZipEntry {
  const SkinZipEntry(this.name, this.size, this.read);
  final String name;
  final int size;

  /// 解压，且不会超过目录里写明的大小。
  final Uint8List Function() read;
}

List<SkinZipEntry> readSkinZip(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  int u16(int at) => view.getUint16(at, Endian.little);
  int u32(int at) => view.getUint32(at, Endian.little);
  Never bad() => throw const FormatException('zip');

  var end = bytes.length - 22;
  while (end >= 0 && u32(end) != 0x06054b50) {
    end--;
  }
  if (end < 0) bad();
  final entries = <SkinZipEntry>[];
  var at = u32(end + 16);
  for (var i = 0, count = u16(end + 10); i < count; i++) {
    if (at + 46 > bytes.length || u32(at) != 0x02014b50) bad();
    final flags = u16(at + 8), method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24), length = u16(at + 28), local = u32(at + 42);
    final name = utf8.decode(Uint8List.sublistView(bytes, at + 46, at + 46 + length), allowMalformed: true).replaceAll('\\', '/');
    at += 46 + length + u16(at + 30) + u16(at + 32);
    if (name.endsWith('/')) continue;
    entries.add(SkinZipEntry(name, size, () {
      if (flags & 1 != 0 || method != 0 && method != 8 || local + 30 > bytes.length || u32(local) != 0x04034b50) bad();
      final start = local + 30 + u16(local + 26) + u16(local + 28);
      if (start + packed > bytes.length) bad();
      final data = Uint8List.sublistView(bytes, start, start + packed);
      if (method == 8) return _inflate(data, size);
      if (packed != size) bad();
      return Uint8List.fromList(data);
    }));
  }
  return entries;
}

Uint8List _inflate(Uint8List data, int size) {
  final sink = _Limited(size);
  final decoder = ZLibDecoder(raw: true).startChunkedConversion(sink);
  for (var at = 0; at < data.length; at += 1024) {
    decoder.add(Uint8List.sublistView(data, at, at + 1024 < data.length ? at + 1024 : data.length));
  }
  decoder.close();
  final out = sink.out.takeBytes();
  if (out.length != size) throw const FormatException('zip');
  return out;
}

class _Limited implements Sink<List<int>> {
  _Limited(this.size);
  final int size;
  final out = BytesBuilder(copy: false);
  @override
  void add(List<int> data) {
    if (out.length + data.length > size) throw const FormatException('zip');
    out.add(data);
  }

  @override
  void close() {}
}

/// 不压缩，直接存放。时间固定为 1980-01-01，相同内容得到相同的文件。
Uint8List writeSkinZip(Map<String, Uint8List> files) {
  final out = BytesBuilder(copy: false), directory = BytesBuilder(copy: false);
  for (final MapEntry(key: name, value: data) in files.entries) {
    final title = utf8.encode(name), crc = _crc32(data), offset = out.length;
    Uint8List header({required bool central}) {
      final view = ByteData((central ? 46 : 30) + title.length);
      var at = 0;
      void u16(int value) => view.setUint16((at += 2) - 2, value, Endian.little);
      void u32(int value) => view.setUint32((at += 4) - 4, value, Endian.little);
      u32(central ? 0x02014b50 : 0x04034b50);
      if (central) u16(20);
      [20, 0x0800, 0, 0, 0x21].forEach(u16);
      [crc, data.length, data.length].forEach(u32);
      [title.length, 0].forEach(u16);
      if (central) {
        [0, 0, 0].forEach(u16);
        [0, offset].forEach(u32);
      }
      return view.buffer.asUint8List()..setAll(at, title);
    }

    out
      ..add(header(central: false))
      ..add(data);
    directory.add(header(central: true));
  }
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, files.length, Endian.little)
    ..setUint16(10, files.length, Endian.little)
    ..setUint32(12, directory.length, Endian.little)
    ..setUint32(16, out.length, Endian.little);
  out
    ..add(directory.takeBytes())
    ..add(end.buffer.asUint8List());
  return out.takeBytes();
}

final _crcTable = Uint32List.fromList([
  for (var n = 0; n < 256; n++)
    [for (var k = 0; k < 8; k++) k].fold(n, (c, _) => c & 1 != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1),
]);
int _crc32(Uint8List bytes) => bytes.fold(0xffffffff, (c, byte) => _crcTable[(c ^ byte) & 0xff] ^ (c >> 8)) ^ 0xffffffff;
