import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef Ticket = Map<String, dynamic>;

String feedbackRandom(int bytes) {
  final rng = Random.secure();
  return List.generate(
    bytes,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join().toUpperCase();
}

/// Each ticket owns an independent capability. Never pass it to a connected core,
/// store it in the URL or follow an HTTP redirect with the credential.
class FeedbackClient {
  FeedbackClient({
    this.directory,
    this.client,
    this.url = const String.fromEnvironment(
      'DICE_FEEDBACK_URL',
      defaultValue: 'https://feedback.dice.zone',
    ),
  });
  final Directory? directory;
  final http.Client? client;
  final String url;
  Future<Directory> _folder() async {
    final root = directory ?? await getApplicationSupportDirectory();
    final folder = Directory.fromUri(root.uri.resolve('feedback/'));
    await folder.create(recursive: true);
    return folder;
  }

  Future<void> _createPrivate(File file) async {
    await file.create(exclusive: true);
    if (Platform.isMacOS || Platform.isLinux) {
      final rc = await Process.run('/bin/chmod', ['600', file.path]);
      if (rc.exitCode != 0) throw const FileSystemException('feedback');
    }
  }

  static final _valid = RegExp(r'^D[A-F0-9]{12}$');
  Future<File> _file(String id) async {
    if (!_valid.hasMatch(id)) throw const FormatException('invalid');
    return File.fromUri((await _folder()).uri.resolve('$id.json'));
  }

  Future<List<Ticket>> list() async {
    final list = <Ticket>[];
    await for (final file in (await _folder()).list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final ticket = jsonDecode(await file.readAsString());
        if (ticket is Ticket &&
            ticket['endpoint'] == url &&
            ticket['title'] is String &&
            ticket['updated'] is int &&
            ticket['id'] is String &&
            _valid.hasMatch(ticket['id']) &&
            file.uri.pathSegments.last == '${ticket['id']}.json') {
          list.add(_public(ticket));
        }
      } on FormatException {
        continue;
      } on FileSystemException {
        // Another window may have removed a local record while listing it.
        continue;
      }
    }
    return list;
  }

  /// What the page may see of a saved record: never the credential, and only a
  /// flag for a submission that has not reached the server yet.
  Ticket _public(Ticket saved) => {
    for (final e in saved.entries)
      if (!const {'token', 'pending', 'pendingAction'}.contains(e.key))
        e.key: e.value,
    'direct': true,
    if (saved['pending'] is Map) 'undelivered': true,
  };

  /// A submission that never reached the server, shown from the local copy.
  Future<Ticket> localView(String id) async {
    final saved = await _read(await _file(id));
    final pending = saved['pending'];
    return {
      ..._public(saved),
      'messages': [
        if (pending is Map)
          {'role': 'user', 'text': pending['text'], 'time': saved['updated']},
      ],
    };
  }

  /// Sends a saved submission again, with the same number and credential, so
  /// the server returns the original ticket if an earlier attempt did arrive.
  Future<Ticket> resend(String id) async {
    final saved = await _read(await _file(id));
    final pending = saved['pending'];
    if (pending is! Map) return send({'action': 'get'}, id: id);
    return send({...pending.cast<String, dynamic>(), 'action': 'submit'}, id: id);
  }

  Future<Ticket> _read(File file) async =>
      jsonDecode(await file.readAsString()) as Ticket;

  Future<void> _write(File file, Ticket saved) async {
    final temp = File('${file.path}.${feedbackRandom(6)}.tmp');
    try {
      await _createPrivate(temp);
      await temp.writeAsString(jsonEncode(saved), flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  /// Answers that will not change by sending the same request again.
  static String? _finalReason(int status, String code) => switch (status) {
    400 when code == 'duplicate' => 'duplicate',
    400 || 401 || 415 => 'invalid',
    404 => 'missing',
    413 => 'size',
    _ => null,
  };

  Future<void> forget(String id) async =>
      (await _file(id)).delete().then((_) {});
  Future<Ticket> send(
    Ticket payload, {
    String? id,
    bool markRead = true,
  }) async {
    final create = payload['action'] == 'submit';
    final code = id ?? 'D${feedbackRandom(6)}';
    final file = await _file(code);
    final body = {...payload}..remove('source');
    if (create) {
      body.remove('action');
      body['id'] = code;
    }
    Ticket saved;
    if (create && !await file.exists()) {
      saved = {
        'id': code,
        'endpoint': url,
        'token': feedbackRandom(32),
        'title': payload['title'],
        'status': 'open',
        'sync': 'unavailable',
        'updated': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        // Kept until the server answers, so the report survives a restart.
        'pending': body,
      };
      await _createPrivate(file);
      await file.writeAsString(jsonEncode(saved), flush: true);
    } else {
      saved = await _read(file);
    }
    if (saved['endpoint'] != url || saved['id'] != code) {
      throw const FormatException('endpoint');
    }
    final mutation = const {'reply', 'close'}.contains(payload['action']);
    if (mutation) {
      // A retry of the same reply or close reuses its nonce, so the server can
      // recognise it instead of recording it twice.
      final previous = saved['pendingAction'];
      final nonce =
          previous is Map &&
              previous['action'] == payload['action'] &&
              previous['text'] == (payload['text'] ?? '')
          ? previous['nonce'] as String
          : feedbackRandom(12);
      body['nonce'] = nonce;
      saved['pendingAction'] = {
        'action': payload['action'],
        'text': payload['text'] ?? '',
        'nonce': nonce,
      };
      await _write(file, saved);
    }
    final uri = Uri.parse('$url/v1/tickets${create ? '' : '/$code'}');
    if (uri.scheme != 'https' &&
        !['127.0.0.1', 'localhost'].contains(uri.host)) {
      throw const FormatException('endpoint');
    }
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${saved['token']}',
      })
      ..bodyBytes = utf8.encode(jsonEncode(body));
    final transport = client ?? http.Client();
    try {
      final stream = await transport
          .send(request)
          .timeout(const Duration(seconds: 20));
      final res = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 15));
      dynamic data;
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } on FormatException {
        data = null; // a proxy or CDN error page
      }
      final error = data is Map ? data['error']?.toString() ?? '' : '';
      if (res.statusCode != 200 ||
          data is! Ticket ||
          data['id'] != code ||
          data['messages'] is! List) {
        final reason = _finalReason(res.statusCode, error);
        if (reason != null) {
          saved['sync'] = 'rejected';
          saved['retryError'] = reason;
          // A refused reply or close is dropped; the thread stays usable.
          saved.remove('pendingAction');
          await _write(file, saved);
          throw FormatException(reason);
        }
        if (res.statusCode == 409 && mutation) {
          saved.remove('pendingAction');
          await _write(file, saved);
        }
        throw FormatException(
          res.statusCode == 429
              ? 'rate'
              : error.isNotEmpty
              ? error
              : 'unavailable',
        );
      }
      final messages = data['messages'] as List;
      saved['unread'] =
          !markRead &&
          (saved['unread'] == true ||
              (messages.length > (saved['count'] as int? ?? 0) &&
                  messages.last['role'] == 'team'));
      saved['count'] = messages.length;
      for (final key in ['title', 'status', 'updated', 'version']) {
        saved[key] = data[key];
      }
      saved['sync'] = 'sent';
      saved
        ..remove('pending')
        ..remove('pendingAction')
        ..remove('retryError');
      await _write(file, saved);
      return {
        ...data,
        'direct': true,
        'sync': 'sent',
        'unread': saved['unread'],
      };
    } finally {
      if (client == null) transport.close();
    }
  }
}
