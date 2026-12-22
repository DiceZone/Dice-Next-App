import 'dart:convert';
import 'dart:io';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/api/feedback_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/feedback_view.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class NoReports extends FeedbackClient {
  final sent = <Ticket>[];

  @override
  Future<Ticket> send(
    Ticket payload, {
    String? id,
    bool markRead = true,
  }) async {
    sent.add(payload);
    return {'id': id, 'sync': 'sent'};
  }

  @override
  Future<List<Ticket>> list() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);
  test('report keys stay on this client, survive restart and never follow redirects', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    String? token;
    final mock = MockClient((req) async {
      final body = jsonDecode(req.body);
      expect(req.followRedirects, isFalse);
      token ??= req.headers['authorization'];
      expect(token, startsWith('Bearer '));
      expect(req.headers['authorization'], token);
      expect(req.url.toString(), isNot(contains(token!)));
      expect(body.containsKey('token'), isFalse);
      final id = body['id'] ?? req.url.pathSegments.last;
      return http.Response(
        jsonEncode({
          'id': id,
          'title': 'demo',
          'status': 'open',
          'messages': [],
          'updated': 1,
        }),
        200,
      );
    });
    FeedbackClient client() => FeedbackClient(client: mock, directory: dir);
    final report = await client().send({
      'action': 'submit',
      'title': 'demo',
      'text': 'test',
    });
    final saved = (await client().list()).single;
    expect(saved['id'], report['id']);
    expect(saved.containsKey('token'), isFalse);
    final other = FeedbackClient(
      client: mock,
      directory: dir,
      url: 'https://elsewhere.invalid',
    );
    expect(await other.list(), isEmpty);
    await expectLater(
      other.send({'action': 'get'}, id: saved['id']),
      throwsFormatException,
    );
    await client().send({'action': 'get'}, id: saved['id']);
    await client().forget(saved['id']);
    expect(await client().list(), isEmpty);
  });
  test('a failed submission keeps its content and is resent with the same number', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final seen = <Map<String, dynamic>>[];
    final tokens = <String?>[];
    var fail = true;
    final mock = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      seen.add(body);
      tokens.add(req.headers['authorization']);
      if (fail) return http.Response('<html>bad gateway</html>', 502);
      return http.Response(
        jsonEncode({'id': body['id'], 'title': 'demo', 'status': 'open',
          'updated': 2, 'messages': [{'role': 'user', 'text': body['text'], 'time': 2}]}),
        200,
      );
    });
    final client = FeedbackClient(client: mock, directory: dir);
    await expectLater(
      client.send({'action': 'submit', 'title': 'demo', 'text': 'body'}),
      throwsA(isA<FormatException>().having((e) => e.message, 'message', 'unavailable')),
    );
    final saved = (await client.list()).single;
    expect(saved['undelivered'], isTrue);
    expect(saved.containsKey('pending'), isFalse);
    expect(saved.containsKey('token'), isFalse);
    expect((await client.localView(saved['id']))['messages'].single['text'], 'body');
    fail = false;
    final sent = await FeedbackClient(client: mock, directory: dir).resend(saved['id']);
    expect(sent['sync'], 'sent');
    expect(seen.last['id'], seen.first['id']);
    expect(seen.last['text'], 'body');
    expect(tokens.last, tokens.first);
    expect((await client.list()).single['undelivered'], isNull);
  });

  test('a final refusal is recorded as rejected, not retried as unavailable', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final mock = MockClient((req) async => http.Response(jsonEncode({'error': 'limit'}), 413));
    final client = FeedbackClient(client: mock, directory: dir);
    await expectLater(
      client.send({'action': 'submit', 'title': 'demo', 'text': 'body'}),
      throwsA(isA<FormatException>().having((e) => e.message, 'message', 'size')),
    );
    final saved = (await client.list()).single;
    expect(saved['sync'], 'rejected');
    expect(saved['retryError'], 'size');
  });

  test('retrying the same reply reuses its nonce', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final nonces = <String?>[];
    var replies = 0;
    final mock = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final id = body['id'] ?? req.url.pathSegments.last;
      if (body['action'] == 'reply') {
        nonces.add(body['nonce'] as String?);
        if (++replies == 1) throw http.ClientException('offline');
      }
      return http.Response(
        jsonEncode({'id': id, 'title': 'demo', 'status': 'open', 'updated': 1, 'messages': []}),
        200,
      );
    });
    final client = FeedbackClient(client: mock, directory: dir);
    final report = await client.send({'action': 'submit', 'title': 'demo', 'text': 'body'});
    await expectLater(
      client.send({'action': 'reply', 'text': 'more'}, id: report['id']),
      throwsA(isA<http.ClientException>()),
    );
    await client.send({'action': 'reply', 'text': 'more'}, id: report['id']);
    await client.send({'action': 'reply', 'text': 'another'}, id: report['id']);
    expect(nonces[0], isNotNull);
    expect(nonces[1], nonces[0]);
    expect(nonces[2], isNot(nonces[0]));
  });
  test('remove credentials, user folders and public IDs from diagnostics', () {
    final text = redactFeedback(
      'Authorization: Bearer abcdef\npassword=guess\n/Users/alice/foo 123456789 192.168.0.1',
    );
    for (final word in [
      'abcdef',
      'guess',
      'alice',
      '123456789',
      '192.168.0.1',
    ]) {
      expect(text, isNot(contains(word)));
    }
  });
  testWidgets('feedback form works without core at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final direct = NoReports();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(child: FeedbackView(direct: direct)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('预览并提交'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));
    await tester.enterText(find.byType(TextField).at(0), '无法连接');
    await tester.enterText(find.byType(TextField).at(1), '启动后无法连接核心');
    await tester.ensureVisible(find.text('预览并提交'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览并提交'));
    await tester.pumpAndSettle();
    expect(find.textContaining('收件人是 Dice!Next 开发团队'), findsWidgets);
    expect(direct.sent, isEmpty);
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(direct.sent.single['text'], '启动后无法连接核心');
    expect(direct.sent.single['attachments'], isEmpty);
    expect(find.text('已送达'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('private inbox opens details on demand', (tester) async {
    final client = CoreApiClient(
      baseUrl: 'https://example.invalid',
      cookieJar: PersistentCookieJar(),
      httpClient: MockClient((req) async {
        expect(req.url.path, '/api/feedback');
        final d = {
          'id': 'M10000000',
          'name': 'Alice',
          'uid': '123',
          'title': 'Report',
          'status': 'open',
          'updated': 1,
          'unread': true,
        };
        final action = jsonDecode(req.body)['action'];
        final data = action == 'list'
            ? {
                'items': [d],
                'enabled': true,
              }
            : {
                ...d,
                'messages': [
                  {'role': 'user', 'text': 'Private detail', 'time': 1},
                ],
              };
        return http.Response(
          jsonEncode({'code': 0, 'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedbackView(api: client, direct: NoReports()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Private detail'), findsNothing);
    await tester.tap(find.text('Report'));
    await tester.pumpAndSettle();
    expect(find.text('Private detail'), findsOneWidget);
    expect(find.text('转交开发团队'), findsOneWidget);
  });

  testWidgets('a connected core sends the report with its own diagnostics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Map<String, dynamic>>[];
    final direct = NoReports();
    final client = CoreApiClient(
      baseUrl: 'https://example.invalid',
      cookieJar: PersistentCookieJar(),
      httpClient: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        requests.add(body);
        final data = switch (body['action']) {
          'list' => {
            'items': [],
            'enabled': true,
            'bots': [
              {'id': '1', 'account': '90001', 'platform': 'onebot_v11', 'trusted': true},
              {'id': '2', 'account': '90002', 'platform': 'onebot_v11', 'trusted': false},
            ],
          },
          'preview' => {
            'environment': {'cpu': 'Ryzen 7'},
            'logs': '[ERROR] boom',
          },
          _ => {'id': 'D1', 'sync': 'queued'},
        };
        return http.Response(
          jsonEncode({'code': 0, 'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedbackView(api: client, direct: direct),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('给开发团队反馈'));
    await tester.pumpAndSettle();
    expect(find.text('经由骰娘'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '无法连接');
    await tester.enterText(find.byType(TextField).at(1), '启动后无法连接');
    await tester.tap(find.text('预览并提交'));
    await tester.pumpAndSettle();
    expect(find.text('经由骰娘 90001 · 可信'), findsOneWidget);
    expect(find.text('Ryzen 7'), findsOneWidget);
    expect(find.text('[ERROR] boom'), findsOneWidget);
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    final sent = requests.singleWhere((r) => r['action'] == 'submit');
    expect(sent['bot'], '1');
    expect(sent['diagnostics'], isTrue);
    expect(sent['environment'], isTrue);
    expect(sent['app'], isNotEmpty);
    expect(direct.sent, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
