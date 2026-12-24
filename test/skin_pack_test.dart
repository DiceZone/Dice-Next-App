import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:dice_next_app/skin/skin_pack.dart';
import 'package:dice_next_app/skin/skin_store.dart';
import 'package:dice_next_app/skin/skin_theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// Written by another program (deflate, inside a folder, dark mode only).
final _compressed = base64Decode('UEsDBBQAAAAIAAAAmF3oo9/BXAAAAO0BAAAQAAAAc2FtcGxlL3NraW4uanNvbqtWSssvyk0sUbIy1FHKTFGyUipOzC3ISVXSUcpLzE0F8p8v2fVkXzeQn5yfk19UrGRVrZSSWJQN'
    'oguKMnMTiyqBipQNDJwtTI2Vamt1lAoSi0pAymprFUbBoAIAUEsBAhQAFAAAAAgAAACYXeij38FcAAAA7QEAABAAAAAAAAAAAAAAAIABAAAAAHNhbXBsZS9za2luLmpzb25QSwUGAAAAAAEAAQA+AAAAigAAAAAA');

Uint8List _bytes(String text) => utf8.encode(text);
final _manifest = {
  'format': 1,
  'id': 'sample',
  'name': {'zh-Hans': '示例'},
  'colors': {'light': <String, Object?>{}},
  'parts': {
    'page': {
      'texture': {'kind': 'image', 'src': 'images/tile.png'},
    },
  },
};

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 4, 4), ui.Paint()..color = const ui.Color(0xFF00C853));
  final image = await recorder.endRecording().toImage(width, height);
  return Uint8List.sublistView((await image.toByteData(format: ui.ImageByteFormat.png))!);
}

Future<String> _problem(Uint8List bytes) async {
  try {
    await openSkinPack(bytes);
  } on SkinPackException catch (e) {
    return e.problem;
  }
  return 'opened';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('writes the same file as the WebUI', () {
    final zip = writeSkinZip({'skin.json': _bytes('{}'), 'images/a.png': Uint8List.fromList([for (var i = 0; i < 300; i++) i % 256])});
    // The same value is checked in Dice-Next-WebUI tests/unit/skin-pack.test.ts.
    expect(sha256.convert(zip).toString(), '589a353ec4d1f37ea407f18f40a9abf2bb813c56c03cda8bee4289f7eba40cf9');
    expect([for (final entry in readSkinZip(zip)) entry.name], ['skin.json', 'images/a.png']);
  });

  test('opens packs made with other programs', () async {
    final pack = await openSkinPack(_compressed);
    expect(pack.skin.id, 'sample');
    expect(pack.skin.modes, [SkinMode.dark]);
    expect(pack.skin.colors[SkinMode.dark]!['primary'], const ui.Color(0xFF00C853));
  });

  test('stops when an entry is larger than it claims', () {
    final packed = Uint8List.fromList(ZLibEncoder(raw: true).convert(Uint8List(4000000)));
    final zip = writeSkinZip({'a': packed}), view = ByteData.sublistView(zip), central = 31 + packed.length;
    for (final at in [8, central + 10]) {
      view.setUint16(at, 8, Endian.little);
    }
    for (final at in [22, central + 24]) {
      view.setUint32(at, 100, Endian.little);
    }
    expect(() => readSkinZip(zip).single.read(), throwsFormatException);
  });

  test('explains why a file cannot be used', () async {
    final manifest = _bytes(jsonEncode(_manifest));
    expect(await _problem(_bytes('PK damaged')), 'not_pack');
    expect(await _problem(writeSkinZip({'readme.txt': Uint8List(0)})), 'no_manifest');
    expect(await _problem(_bytes('{')), 'manifest');
    expect(await _problem(_bytes('{"format":1}')), 'rejected');
    expect(await _problem(writeSkinZip({'skin.json': manifest, 'images/tile.png': _bytes('<svg/>')})), 'image');
    expect(await _problem(writeSkinZip({'skin.json': manifest, 'images/tile.png': await _png(5000, 1)})), 'image');
    expect(await _problem(Uint8List((8 << 20) + 1)), 'too_large');
    expect(await _problem(writeSkinZip({'skin.json': manifest, 'images/tile.png': await _png(4, 4)})), 'opened');
  });

  test('keeps imported skins, their images and the original file', () async {
    final root = await Directory.systemTemp.createTemp('skins');
    addTearDown(() => root.delete(recursive: true));
    final library = SkinLibrary(root);
    expect(await library.list(), isEmpty);

    final file = writeSkinZip({'skin.json': _bytes(jsonEncode(_manifest)), 'web.css': _bytes('a{}'), 'images/tile.png': await _png(4, 4)});
    final pack = await openSkinPack(file);
    expect(pack.issues, isEmpty);
    expect(pack.hasCss, isTrue);
    await library.save(pack);
    // Damaged files are skipped instead of hiding the other skins.
    await File.fromUri(root.uri.resolve('skins/skin-broken.zip')).writeAsString('PK');
    expect([for (final skin in await library.list()) skin.id], ['sample']);
    expect(await library.read('sample'), file);

    final loaded = await library.load('sample');
    expect(loaded.id, 'user:sample');
    expect(loaded.images['images/tile.png']!.width, 4);

    await library.remove('sample');
    expect(await library.list(), isEmpty);
    expect(() => library.read('../sample'), throwsFormatException);
  });

  test('every problem has a text in each language', () {
    const codes = ['not_object', 'format', 'id', 'name', 'colors', 'color', 'value', 'contrast', 'too_many', 'missing_image', 'unknown_part', 'unknown_state', 'unknown_color', 'unknown_property'];
    const problems = ['too_large', 'not_pack', 'no_manifest', 'manifest', 'image', 'rejected'];
    for (final language in ['zh-Hans', 'zh-Hant', 'en', 'ja']) {
      final texts = (jsonDecode(File('assets/i18n/$language.json').readAsStringSync()) as Map)['skin_editor'] as Map;
      for (final key in [...codes.map(skinIssueKey), for (final problem in problems) 'pack_$problem']) {
        expect(texts[key], isA<String>(), reason: '$language $key');
      }
    }
    expect(joinSentences(['The ID is not valid.', 'Enter a name.']), 'The ID is not valid. Enter a name.');
    expect(joinSentences(['标识格式不正确。', '至少填写一种语言的名称。']), '标识格式不正确。至少填写一种语言的名称。');
  });

  test('an image missing from the pack is reported', () async {
    final pack = await openSkinPack(_bytes(jsonEncode(_manifest)));
    expect([for (final issue in pack.issues) '${issue.path} ${issue.code}'], contains('images/tile.png missing_image'));
  });
}
