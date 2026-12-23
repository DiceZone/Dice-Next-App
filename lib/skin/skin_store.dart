import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'skin_parser.dart';
import 'skin_theme.dart';

const _root = 'assets/skins/';

/// 随 App 附带的皮肤。
Future<List<Skin>> builtinSkins([AssetBundle? bundle]) async {
  final assets = bundle ?? rootBundle;
  final manifest = await AssetManifest.loadFromAssetBundle(assets);
  final files = manifest.listAssets().where((path) => path.startsWith(_root) && path.endsWith('/skin.json')).toList()..sort();
  return [for (final path in files) await _read(assets, path)];
}

/// 载入皮肤与其中的图片，完成后即可直接绘制。
Future<LoadedSkin> loadBuiltinSkin(String id, [AssetBundle? bundle]) async {
  final assets = bundle ?? rootBundle;
  final skin = (await builtinSkins(assets)).firstWhere((skin) => skin.id == id, orElse: () => throw StateError('Skin $id not found'));
  final images = <String, ui.Image>{};
  for (final src in _imageSources(skin)) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(Uint8List.sublistView(await assets.load('$_root$id/$src')));
    final codec = await ui.instantiateImageCodecFromBuffer(buffer);
    images[src] = (await codec.getNextFrame()).image;
    codec.dispose();
  }
  return LoadedSkin(skin, images);
}

Future<Skin> _read(AssetBundle assets, String path) async {
  final (:skin, :issues) = parseSkin(jsonDecode(await assets.loadString(path)));
  return skin ?? (throw FormatException('$path: ${issues.map((issue) => '${issue.path} ${issue.code}').join(', ')}'));
}

Set<String> _imageSources(Skin skin) => {
      for (final modes in skin.parts.values)
        for (final part in modes.values)
          for (final box in [part.normal, ...part.states.values]) ...[
            if (box.image case final image?) image.src,
            if (box.texture case final texture? when texture.kind == 'image') texture.src,
          ],
    };
