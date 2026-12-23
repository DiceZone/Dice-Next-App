// Copies the built-in skins and the shared test vectors from Dice-Next-WebUI.
//
// Skins live in Dice-Next-WebUI/skins only; never edit the copies here.
// Usage: dart run tool/sync_skins.dart [--check] [Dice-Next-WebUI]
// --check writes nothing and fails when the App's copies are out of date.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final check = args.contains('--check');
  final app = File.fromUri(Platform.script).parent.parent.path;
  final webui = args.where((arg) => !arg.startsWith('--')).firstOrNull ?? '$app/../Dice-Next-WebUI';
  final source = Directory('$webui/skins');
  if (!source.existsSync()) {
    stderr.writeln('$webui/skins not found');
    exit(2);
  }

  final wanted = <String, List<int>>{
    'test/skin_vectors.json': _read(File('${source.path}/vectors.json')),
  };
  final skins = [
    for (final dir in source.listSync().whereType<Directory>())
      if (File('${dir.path}/skin.json').existsSync()) dir,
  ];
  for (final dir in skins) {
    final id = dir.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    for (final file in dir.listSync(recursive: true).whereType<File>()) {
      wanted['assets/skins/$id${file.path.substring(dir.path.length).replaceAll(r'\', '/')}'] = _read(file);
    }
  }

  final folder = Directory('$app/assets/skins');
  final removed = [
    if (folder.existsSync())
      for (final file in folder.listSync(recursive: true).whereType<File>())
        if (!wanted.containsKey(file.path.substring(app.length + 1).replaceAll(r'\', '/'))) file,
  ];
  final stale = [
    for (final MapEntry(:key, :value) in wanted.entries)
      if (!_same(File('$app/$key'), value)) key,
  ];
  if (!check) {
    for (final path in stale) {
      File('$app/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(wanted[path]!);
    }
    for (final file in removed) {
      file.deleteSync();
    }
  }
  final changed = [...stale, for (final file in removed) file.path.substring(app.length + 1)];
  if (changed.isNotEmpty) stdout.writeln('${check ? 'Out of date' : 'Updated'}: ${changed.join(', ')}');

  // Flutter does not include sub-folders of an asset folder by itself.
  final pubspec = File('$app/pubspec.yaml').readAsStringSync();
  final folders = {for (final path in wanted.keys) if (path.startsWith('assets/')) path.substring(0, path.lastIndexOf('/') + 1)};
  final missing = [for (final path in folders) if (!pubspec.contains('- $path')) path];
  if (missing.isNotEmpty) stdout.writeln('Add to pubspec.yaml: ${missing.join(', ')}');
  if (missing.isNotEmpty || check && changed.isNotEmpty) exitCode = 1;
}

// A checkout may turn line endings into CRLF; the copies always use LF.
List<int> _read(File file) => file.path.endsWith('.json')
    ? utf8.encode(file.readAsStringSync().replaceAll('\r\n', '\n'))
    : file.readAsBytesSync();

bool _same(File file, List<int> bytes) => file.existsSync() && base64Encode(_read(file)) == base64Encode(bytes);
