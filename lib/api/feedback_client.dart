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
          ticket.remove('token');
          list.add({...ticket, 'direct': true});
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
      };
      await _createPrivate(file);
      await file.writeAsString(jsonEncode(saved), flush: true);
    } else {
      saved = jsonDecode(await file.readAsString()) as Ticket;
    }
    if (saved['endpoint'] != url || saved['id'] != code) {
      throw const FormatException('endpoint');
    }
    final uri = Uri.parse('$url/v1/tickets${create ? '' : '/$code'}');
    if (uri.scheme != 'https' &&
        !['127.0.0.1', 'localhost'].contains(uri.host)) {
      throw const FormatException('endpoint');
    }
    final body = {...payload}..remove('source');
    if (create) {
      body.remove('action');
      body['id'] = code;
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
      final data = jsonDecode(utf8.decode(res.bodyBytes)) as Ticket;
      if (res.statusCode != 200 ||
          data['id'] != code ||
          data['messages'] is! List) {
        throw FormatException(data['error']?.toString() ?? 'unavailable');
      }
      final messages = data['messages'] as List;
      saved['unread'] =
          !markRead &&
          (saved['unread'] == true ||
              (messages.length > (saved['count'] as int? ?? 0) &&
                  messages.last['role'] == 'team'));
      saved['count'] = messages.length;
      for (final key in ['title', 'status', 'updated']) {
        saved[key] = data[key];
      }
      saved['sync'] = 'sent';
      final temp = File('${file.path}.${feedbackRandom(6)}.tmp');
      try {
        await _createPrivate(temp);
        await temp.writeAsString(jsonEncode(saved), flush: true);
        await temp.rename(file.path);
      } finally {
        if (await temp.exists()) await temp.delete();
      }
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
