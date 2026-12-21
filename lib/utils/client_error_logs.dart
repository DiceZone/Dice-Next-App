import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../platform/android_bridge.dart';

typedef ClientErrorLogFile = ({String name, int size, DateTime modified});

/// Local diagnostics shared by the Flutter error handlers and System Settings.
class ClientErrorLogs {
  ClientErrorLogs(this._locateDirectory);

  static final instance = ClientErrorLogs(() async {
    if (Platform.isAndroid) {
      return Directory(await AndroidBridge.errorLogDirectory());
    }
    final support = await getApplicationSupportDirectory();
    return Directory.fromUri(support.uri.resolve('error-logs/'));
  });

  static const _maxFiles = 20;
  static const _maxFileBytes = 512 * 1024;
  static const _maxEntryCharacters = 24 * 1024;
  static final _logName = RegExp(
    r'^(?:flutter|native)-(?:android|ios|macos|windows|linux)-[0-9-]+\.log$',
  );
  static final _header = RegExp(
    r'\b(authorization|proxy-authorization|cookie|set-cookie)\s*:\s*[^\r\n]*',
    caseSensitive: false,
  );
  static final _secret = RegExp(
    r'''(\b(?:password|passphrase|access[_-]?token|refresh[_-]?token|token|secret|api[_-]?key)["']?\s*[:=]\s*)(?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s,;}&]+)''',
    caseSensitive: false,
  );
  static final _url = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false);

  final Future<Directory> Function() _locateDirectory;
  final _pending = Queue<List<int>>();
  final _startedAt = DateTime.now().millisecondsSinceEpoch;
  Directory? _directory;
  Future<Directory>? _opening;
  int _part = 0;
  int? _lastError;
  DateTime? _lastRecordedAt;

  void installHandlers() {
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      record('Flutter framework', details.exception, details.stack);
      previousFlutterHandler?.call(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final previousDispatcherHandler = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      record('Uncaught Dart error', error, stack);
      return previousDispatcherHandler?.call(error, stack) ?? false;
    };
  }

  Future<Directory> _open() => _opening ??= _openDirectory();

  Future<Directory> _openDirectory() async {
    try {
      final directory = await _locateDirectory();
      await directory.create(recursive: true);
      _directory = directory;
      while (_pending.isNotEmpty) {
        _append(directory, _pending.removeFirst());
      }
      return directory;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<void> prepare() async {
    try {
      await _open();
      await _prune();
    } catch (_) {
      // A storage failure must not block application startup.
    }
  }

  void record(String source, Object error, StackTrace? stack) {
    try {
      final now = DateTime.now().toUtc();
      final details = '$error\n${stack ?? ''}';
      final message = _redact(
        details.length <= _maxEntryCharacters
            ? details
            : '${details.substring(0, _maxEntryCharacters)}\n[truncated]',
      );
      final fingerprint = Object.hash(source, message);
      if (fingerprint == _lastError &&
          now.difference(_lastRecordedAt!) < const Duration(seconds: 3)) {
        return;
      }
      _lastError = fingerprint;
      _lastRecordedAt = now;
      final bytes = utf8.encode(
        '${now.toIso8601String()} [$source] '
        '${Platform.operatingSystem} (${Platform.operatingSystemVersion})\n'
        '$message\n\n',
      );
      final directory = _directory;
      if (directory == null) {
        if (_pending.length == 8) _pending.removeFirst();
        _pending.addLast(bytes);
      } else {
        _append(directory, bytes);
      }
    } catch (_) {
      // Never throw from an error handler or obscure the original error.
    }
  }

  static String redactForFeedback(String text) => _redact(text);

  static String _redact(String text) => text
      .replaceAllMapped(_header, (m) => '${m[1]}: [redacted]')
      .replaceAllMapped(_secret, (m) => '${m[1]}[redacted]')
      .replaceAllMapped(_url, (m) {
        final url = Uri.tryParse(m[0]!);
        if (url == null || !url.hasAuthority) return '[URL redacted]';
        final authority = url.authority.split('@').last;
        return '${url.scheme}://$authority${url.path}';
      });

  void _append(Directory directory, List<int> bytes) {
    File file() => File.fromUri(
      directory.uri.resolve(
        'flutter-${Platform.operatingSystem}-$_startedAt-$pid-$_part.log',
      ),
    );
    var target = file();
    if (target.existsSync() &&
        target.lengthSync() + bytes.length > _maxFileBytes) {
      _part++;
      target = file();
      // Rotate at the size boundary, so a long-running session stays bounded.
      final expiredPart = _part - _maxFiles;
      if (expiredPart >= 0) {
        final expired = File.fromUri(
          directory.uri.resolve(
            'flutter-${Platform.operatingSystem}-$_startedAt-$pid-$expiredPart.log',
          ),
        );
        if (expired.existsSync()) expired.deleteSync();
      }
    }
    // Flush immediately: the process may exit before another Dart event runs.
    target.writeAsBytesSync(bytes, mode: FileMode.append, flush: true);
  }

  Future<void> _prune() async {
    final files = await list();
    for (final file in files.skip(_maxFiles)) {
      await delete(file.name);
    }
  }

  Future<List<ClientErrorLogFile>> list() async {
    final directory = await _open();
    final logs = <ClientErrorLogFile>[];
    await for (final entity in directory.list(followLinks: false)) {
      final name = entity.uri.pathSegments.last;
      if (entity is! File || !_logName.hasMatch(name)) continue;
      final stat = await entity.stat();
      if (stat.type == FileSystemEntityType.file && stat.size > 0) {
        logs.add((name: name, size: stat.size, modified: stat.modified));
      }
    }
    logs.sort((a, b) => b.modified.compareTo(a.modified));
    return logs;
  }

  Future<File> _file(String name) async {
    if (!_logName.hasMatch(name)) throw ArgumentError.value(name, 'name');
    final directory = await _open();
    return File.fromUri(directory.uri.resolve(name));
  }

  Future<Uint8List> read(String name) async {
    final file = await _file(name);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FileSystemException(
        'The error log is no longer available',
        file.path,
      );
    }
    return file.readAsBytes();
  }

  Future<void> delete(String name) async {
    final file = await _file(name);
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      try {
        await file.delete();
      } on PathNotFoundException {
        // A concurrent refresh or rotation already removed the file.
      }
    }
  }
}
