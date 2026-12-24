import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'skin_pack.dart';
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
  for (final src in skinImages(skin)) {
    images[src] = await _decode(Uint8List.sublistView(await assets.load('$_root$id/$src')));
  }
  return LoadedSkin(skin, images);
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodecFromBuffer(await ui.ImmutableBuffer.fromUint8List(bytes));
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  return image;
}

Future<Skin> _read(AssetBundle assets, String path) async {
  final (:skin, :issues) = parseSkin(jsonDecode(await assets.loadString(path)));
  return skin ?? (throw FormatException('$path: ${issues.map((issue) => '${issue.path} ${issue.code}').join(', ')}'));
}

/* ── 导入的皮肤 ────────────────────────────────────────────── */

/// 与内置皮肤区分：启用时 id 前面加上这个前缀。
const userSkinPrefix = 'user:';

/// 导入的皮肤原样保存为 zip，放在 App 的数据目录里。
class SkinLibrary {
  const SkinLibrary([this._directory]);
  final Directory? _directory;

  Future<Directory> _folder() async => Directory.fromUri((_directory ?? await getApplicationSupportDirectory()).uri.resolve('skins/'));
  Future<File> _file(String id) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{1,47}$').hasMatch(id)) throw const FormatException('skin id');
    // 加上前缀，避开 Windows 保留的文件名。
    return File.fromUri((await _folder()).uri.resolve('skin-$id.zip'));
  }

  Future<List<Skin>> list() async {
    final folder = await _folder();
    if (!folder.existsSync()) return const [];
    final files = [
      await for (final item in folder.list(followLinks: false))
        if (item is File && item.path.endsWith('.zip')) item,
    ]..sort((a, b) => a.path.compareTo(b.path));
    final skins = <Skin>[];
    for (final file in files) {
      try {
        skins.add((await openSkinPack(await file.readAsBytes())).skin);
      } catch (e) {
        debugPrint('Skin ${file.path} not loaded: $e');
      }
    }
    return skins;
  }

  Future<void> save(SkinPack pack) async {
    final file = await _file(pack.skin.id);
    await file.parent.create(recursive: true);
    // 写完再改名，中途失败时原有的皮肤仍然完整。
    final part = File('${file.path}.part');
    await part.writeAsBytes(pack.bytes, flush: true);
    await part.rename(file.path);
  }

  Future<Uint8List> read(String id) async => (await _file(id)).readAsBytes();
  Future<void> remove(String id) async {
    final file = await _file(id);
    if (file.existsSync()) await file.delete();
  }

  Future<LoadedSkin> load(String id) async {
    final pack = await openSkinPack(await read(id));
    return LoadedSkin(pack.skin, {
      for (final src in skinImages(pack.skin))
        if (pack.images[src] case final bytes?) src: await _decode(bytes),
    }, true);
  }
}
