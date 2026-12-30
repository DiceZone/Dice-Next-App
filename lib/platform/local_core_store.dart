import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'core_discovery.dart';

/// Id of the core that ships with this App installation. Cores the user adds
/// are numbered from 2.
const mainCoreId = 'main';

/// The folders of the local cores.
///
/// A core keeps its settings and all its data below its working directory, so
/// every core has a folder of its own. The added ones live next to the folder
/// of the App's own core and are found by listing [coresDir]; there is no
/// separate register that could disagree with what is on disk. Two small files
/// in a core's folder belong to the App and are also read by native code:
///
/// - `.app-no-autostart`: the core is not started together with the App.
/// - `.app-name`: the name the user gave an added core. It is written last, so
///   a folder without it is not a finished core.
class LocalCoreStore {
  const LocalCoreStore({required this.mainRoot, required this.coresDir});

  /// Folder of the core that ships with the App.
  final String mainRoot;

  /// Folder that contains the folders of the added cores.
  final String coresDir;

  static const nameFile = '.app-name';
  static const noAutostartFile = '.app-no-autostart';
  static final _id = RegExp(r'^(?:[2-9]|[1-9][0-9]{1,3})$');

  String rootOf(String id) {
    if (id == mainCoreId) return mainRoot;
    if (!_id.hasMatch(id)) throw ArgumentError.value(id, 'id');
    return '$coresDir${Platform.pathSeparator}$id';
  }

  static File _file(String root, String name) =>
      File('$root${Platform.pathSeparator}$name');

  /// Ids of the added cores in creation order.
  List<String> addedIds() {
    final dir = Directory(coresDir);
    if (!dir.existsSync()) return const [];
    final ids = [
      for (final entry in dir.listSync(followLinks: false))
        if (entry is Directory)
          if (_id.stringMatch(_baseName(entry.path)) case final id?)
            if (_file(entry.path, nameFile).existsSync()) id,
    ];
    return ids..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  }

  String name(String id) {
    if (id == mainCoreId) return '';
    try {
      return _file(rootOf(id), nameFile).readAsStringSync().trim();
    } catch (_) {
      return '';
    }
  }

  void rename(String id, String name) {
    if (id == mainCoreId) return;
    _file(rootOf(id), nameFile).writeAsStringSync('${name.trim()}\n');
  }

  bool autostart(String id) => !_file(rootOf(id), noAutostartFile).existsSync();

  void setAutostart(String id, bool enabled) {
    final marker = _file(rootOf(id), noAutostartFile);
    if (!enabled) {
      marker.parent.createSync(recursive: true);
      marker.writeAsStringSync('');
    } else if (marker.existsSync()) {
      marker.deleteSync();
    }
  }

  /// Makes the folder of a new core. [fill] puts the files the core needs into
  /// it before the core becomes visible; a failure leaves nothing behind.
  Future<String> create(
    String name, {
    int? maxCores,
    Future<void> Function(String root)? fill,
  }) async {
    await _removeLeftovers();
    final parent = Directory(coresDir)..createSync(recursive: true);
    final taken = {
      for (final entry in parent.listSync(followLinks: false))
        _baseName(entry.path),
    };
    var number = 2;
    while (taken.contains('$number')) {
      number++;
    }
    if (maxCores != null && number > maxCores) {
      throw const FileSystemException('No free place for another core');
    }
    final staging = Directory(
      '$coresDir${Platform.pathSeparator}$_newPrefix$number-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync();
    try {
      await fill?.call(staging.path);
      _file(staging.path, nameFile).writeAsStringSync('${name.trim()}\n');
      await _renameWithRetry(staging, rootOf('$number'));
    } catch (_) {
      try {
        await staging.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
    return '$number';
  }

  /// Deletes an added core with all its data. The folder is taken out of the
  /// list in one step first, so a file that is still in use fails the deletion
  /// before anything is lost.
  Future<void> delete(String id) async {
    if (id == mainCoreId) throw ArgumentError.value(id, 'id');
    final root = Directory(rootOf(id));
    if (!root.existsSync()) return;
    final removed =
        '$coresDir${Platform.pathSeparator}$_removedPrefix$id-${DateTime.now().microsecondsSinceEpoch}';
    await _renameWithRetry(root, removed);
    await _removeLeftovers();
  }

  static const _newPrefix = '.new-';
  static const _removedPrefix = '.removed-';

  /// Clears what an interrupted [create] or [delete] left behind.
  Future<void> _removeLeftovers() async {
    final dir = Directory(coresDir);
    if (!dir.existsSync()) return;
    for (final entry in dir.listSync(followLinks: false)) {
      final base = _baseName(entry.path);
      if (entry is! Directory ||
          !base.startsWith(_newPrefix) && !base.startsWith(_removedPrefix)) {
        continue;
      }
      try {
        await entry.delete(recursive: true);
      } catch (_) {
        // Still in use; the next change tries again.
      }
    }
  }

  // A virus scanner may hold a file for a moment after it was written, or after
  // the core that used it has exited.
  static Future<void> _renameWithRetry(Directory from, String to) async {
    for (var attempt = 0; ; attempt++) {
      try {
        from.renameSync(to);
        return;
      } on FileSystemException {
        if (attempt == 15) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  // ── Program files ───────────────────────────────────────────────────────

  /// What a Windows core needs besides its own data. A core restarts and
  /// updates itself in the folder it was started from, so each has its own
  /// copy. Nothing the user made (settings, database, plugins, decks) is taken
  /// over from the core that is copied.
  static const windowsProgramFiles = [
    'app',
    'lib',
    'i18n',
    'web',
    'docs',
    'decks',
    'card-templates',
    r'data\helpdoc\COC',
    r'data\helpdoc\DND',
    'dice-next.exe',
    'update-mirrors.json',
  ];

  static Future<void> copyProgramFiles(String from, String to) =>
      Isolate.run(() {
        for (final item in windowsProgramFiles) {
          _copy('$from${Platform.pathSeparator}$item',
              '$to${Platform.pathSeparator}$item');
        }
      });

  static void _copy(String from, String to) {
    switch (FileSystemEntity.typeSync(from, followLinks: false)) {
      case FileSystemEntityType.directory:
        Directory(to).createSync(recursive: true);
        for (final entry in Directory(from).listSync(followLinks: false)) {
          _copy(entry.path, '$to${Platform.pathSeparator}${_baseName(entry.path)}');
        }
      case FileSystemEntityType.file:
        File(to).parent.createSync(recursive: true);
        File(from).copySync(to);
      default:
        break;
    }
  }

  static String _baseName(String path) =>
      path.split(RegExp(Platform.isWindows ? r'[\\/]' : '/')).last;

  // ── Ports ───────────────────────────────────────────────────────────────

  /// The port a core saved in its settings, whether it runs or not.
  int? savedPort(String id) {
    try {
      final config = jsonDecode(
        File('${rootOf(id)}/config/server.json').readAsStringSync(),
      );
      final port = config is Map ? config['port'] : null;
      return port is int && port > 0 && port < 65536 ? port : null;
    } catch (_) {
      return null;
    }
  }

  // Windows lets a second socket bind 127.0.0.1 while a core listens on all
  // addresses, and would then send the core's local visitors to that socket.
  static Future<bool> _answers(int port) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(milliseconds: 500),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Occupies the ports of all other cores until the returned callback runs.
  ///
  /// A new core takes the first free port from 18088 up and keeps it. Without
  /// this it would take the port of a core that happens to be stopped, and that
  /// core would come back under another address.
  Future<Future<void> Function()> reservePortsOfOthers(String id) async {
    final held = <ServerSocket>[];
    final ports = {
      savedPort(mainCoreId) ?? Uri.parse(CoreDiscovery.defaultCoreUrl).port,
      for (final other in addedIds())
        if (other != id) ?savedPort(other),
    };
    await Future.wait(ports.map((port) async {
      if (await _answers(port)) return;
      try {
        held.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, port));
      } catch (_) {
        // Not free after all, so the new core cannot take it either.
      }
    }));
    return () async {
      for (final socket in held) {
        await socket.close();
      }
    };
  }
}
