// The login page with third-party accounts, up to the exchanged session.
import 'dart:convert';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(
  WidgetTester tester, {
  required String baseUrl,
  required bool ssoApp,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final jar = PersistentCookieJar(prefs: prefs);
  final state = AppState(
    api: CoreApiClient(
      baseUrl: baseUrl,
      cookieJar: jar,
      httpClient: MockClient((req) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'required': true,
                'authed': false,
                'has_password': true,
                'role': 'none',
                'nonstandard_password': 'no',
                'sso': [
                  {'id': 'bdc', 'kind': 'bdc', 'name': '骰子之间', 'logo': ''},
                  {'id': 'github', 'kind': 'oidc', 'name': 'GitHub', 'logo': ''},
                ],
                'sso_app': ssoApp,
              },
            })),
            200,
          )),
    ),
    ws: CoreWsClient(cookieJar: jar),
    cookieJar: jar,
    enableWs: false,
  );
  addTearDown(state.dispose);
  await state.probeCore();
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
          DefaultMaterialLocalizations.delegate,
        ],
        home: const AuthGate(child: SizedBox()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  VoidCallback? button(WidgetTester tester, String id) =>
      tester.widget<V2Button>(find.byKey(ValueKey('sso-login-$id'))).onPressed;

  testWidgets('offers every provider the core lists', (tester) async {
    await _open(tester, baseUrl: 'https://panel.example.com', ssoApp: true);
    expect(button(tester, 'bdc'), isNotNull);
    expect(button(tester, 'github'), isNotNull);
  });

  testWidgets('explains why it is unavailable instead of failing',
      (tester) async {
    await _open(tester, baseUrl: 'http://192.0.2.1:18088', ssoApp: true);
    expect(button(tester, 'bdc'), isNull);
    expect(find.text(appTr('sso.https_required')), findsOneWidget);

    await _open(tester, baseUrl: 'https://panel.example.com', ssoApp: false);
    expect(button(tester, 'bdc'), isNull);
    expect(
      find.text(appTr('app_native.compat.feature_needs_newer_core')),
      findsOneWidget,
    );
  });
}
