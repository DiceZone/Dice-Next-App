// Panel passwords set by old versions may contain characters the login field
// refuses. Those owners change the password instead of logging in with it.
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/secret_text_field.dart';
import 'package:dice_next_app/ws/ws_client.dart';

const _new = 'Dice@2026!';

http.Response _json(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// A core whose password is [password]; [state] is what it reports about it.
class _Core {
  _Core(this.password, this.state);
  String password;
  final String? state;
  bool authed = false;
  final List<Map<String, dynamic>> logins = [];

  Future<http.Response> handle(http.Request req) async {
    switch (req.url.path) {
      case '/api/auth/status':
        return _json({
          'code': 0,
          'data': {
            'required': true,
            'authed': authed,
            'has_password': true,
            'role': authed ? 'full' : 'none',
            'nonstandard_password': ?state,
          },
        });
      case '/api/auth/login':
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        logins.add(body);
        if (body['password'] != password) {
          return _json({'code': 401, 'message': '密码错误'}, 401);
        }
        final next = body['new_password'] as String?;
        // Cores without the field ignore new_password for acceptable passwords.
        if (next != null && (state != null || !isStrongPanelPassword(password))) {
          password = next;
        }
        authed = true;
        return _json({'code': 0, 'data': {'authed': true}});
      case '/api/system/webui-auth':
        password = (jsonDecode(req.body) as Map)['password'] as String;
        authed = false;
        return _json({'code': 0, 'data': {'enabled': true}});
    }
    return _json({'code': 0, 'data': {}});
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  Future<AppState> open(WidgetTester tester, _Core core) async {
    SharedPreferences.setMockInitialValues({});
    final jar = PersistentCookieJar();
    final app = AppState(
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:8080',
        cookieJar: jar,
        httpClient: MockClient(core.handle),
      ),
      cookieJar: jar,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(app.dispose);
    await app.probeCore();
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        supportedLocales: [for (final l in supportedAppLanguages) l.locale],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const AuthGate(child: Text('panel')),
      ),
    ));
    await tester.pumpAndSettle();
    return app;
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
  }

  Future<void> change(WidgetTester tester, String old) async {
    final fields = find.byType(SecretTextField);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(0), old);
    await tester.enterText(fields.at(1), _new);
    await tester.enterText(fields.at(2), _new);
    await tap(tester, find.text('更新密码并登录'));
    await tester.pumpAndSettle();
  }

  testWidgets('the change page replaces the login page', (tester) async {
    final core = _Core('旧密码1', 'yes');
    await open(tester, core);
    expect(find.text('返回'), findsNothing);
    await change(tester, '写错了');
    expect(find.text('密码错误'), findsOneWidget);
    await change(tester, '旧密码1');
    expect(find.text('panel'), findsOneWidget);
    expect(core.password, _new);
  });

  testWidgets('the login page leads there when the core cannot tell', (tester) async {
    final core = _Core('旧密码1', 'unknown');
    await open(tester, core);
    expect(find.byType(SecretTextField), findsOneWidget);
    await tap(tester, find.text('旧密码含有中文等字符，更换密码'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(SecretTextField), findsOneWidget);
    await tap(tester, find.text('旧密码含有中文等字符，更换密码'));
    await tester.pumpAndSettle();
    await change(tester, '旧密码1');
    expect(core.password, _new);
  });

  testWidgets('a rejected saved password explains why login is needed', (tester) async {
    final core = _Core('Current@2026', 'no');
    final app = await open(tester, core);
    await app.addConnection(
      name: 'Remote',
      url: 'https://other.test',
      password: 'Outdated@2026',
      activate: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('已保存的管理密码错误，请重新输入。'), findsOneWidget);
    expect(find.textContaining('Outdated@2026'), findsNothing);
    await tester.enterText(find.byType(SecretTextField), 'Current@2026');
    await tester.pump();
    expect(app.loginNotice, isNull);
    expect(core.logins, hasLength(1));
  });

  testWidgets('a standard password shows the plain login page', (tester) async {
    await open(tester, _Core('Old@2026!!', 'no'));
    expect(find.byType(SecretTextField), findsOneWidget);
    expect(find.text('旧密码含有中文等字符，更换密码'), findsNothing);
  });

  testWidgets('older cores get the new password even if the old one was fine', (tester) async {
    final core = _Core('Old@2026!!', null);
    await open(tester, core);
    await tap(tester, find.text('旧密码含有中文等字符，更换密码'));
    await tester.pumpAndSettle();
    await change(tester, 'Old@2026!!');
    expect(core.password, _new);
    expect(core.logins.last['password'], _new);
    expect(find.text('panel'), findsOneWidget);
  });
}
