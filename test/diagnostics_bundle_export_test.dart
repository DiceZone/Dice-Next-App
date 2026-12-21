import 'dart:convert';
import 'dart:typed_data';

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
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/client_error_logs_view.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/utils/client_error_logs.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _Logs extends ClientErrorLogs {
  _Logs() : super(() => throw UnimplementedError());

  static const recent = 'flutter-windows-20261221-1.log';
  static const old = 'flutter-windows-20261101-1.log';

  @override
  Future<List<ClientErrorLogFile>> list() async => [
        (name: recent, size: 20, modified: DateTime.now().subtract(const Duration(hours: 2))),
        (name: old, size: 20, modified: DateTime.now().subtract(const Duration(days: 40))),
      ];

  @override
  Future<Uint8List> read(String name) async => Uint8List.fromList(utf8.encode('crash in $name'));
}

Future<AppState> _boot(MockClient client) async {
  SharedPreferences.setMockInitialValues({});
  final jar = PersistentCookieJar();
  final state = AppState(
    cookieJar: jar,
    api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar, httpClient: client),
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
  await state.initialize(autoProbe: false);
  return state;
}

Widget _page(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: Scaffold(body: SingleChildScrollView(child: ClientErrorLogsView(logs: _Logs()))),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);

  testWidgets('export sends the chosen range, masking and recent client logs to the core', (tester) async {
    Map<String, dynamic>? body;
    final state = await _boot(MockClient((req) async {
      if (req.url.path == '/api/system/diagnostics' && req.method == 'GET') return _ok({'maxHours': 168});
      if (req.url.path == '/api/system/diagnostics' && req.method == 'POST') {
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response.bytes([0x50, 0x4b, 5, 6], 200, headers: const {'content-type': 'application/zip'});
      }
      return _ok(const {});
    }));
    addTearDown(state.dispose);
    await tester.pumpWidget(_page(state));
    await tester.pumpAndSettle();

    final export = find.byKey(const ValueKey('diagnostics-export'));
    expect(tester.widget<V2Button>(export).onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('diagnostics-mask')));
    await tester.pumpAndSettle();
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(body, isNotNull);
    expect(body!['hours'], 24);
    expect(body!['mask'], isFalse);
    final client = body!['client'] as Map<String, dynamic>;
    expect(client['appVersion'], isNotEmpty);
    expect(client['requests'], isA<List>());
    final logs = (body!['clientLogs'] as List).cast<Map<String, dynamic>>();
    expect(logs.map((l) => l['name']), [_Logs.recent]);
    expect(logs.single['content'], 'crash in ${_Logs.recent}');
  });

  testWidgets('an older core shows the bundle disabled with the reason', (tester) async {
    final state = await _boot(MockClient((req) async {
      if (req.url.path == '/api/system/diagnostics') return http.Response('not found', 404);
      return _ok(const {});
    }));
    addTearDown(state.dispose);
    await tester.pumpWidget(_page(state));
    await tester.pumpAndSettle();

    expect(tester.widget<V2Button>(find.byKey(const ValueKey('diagnostics-export'))).onPressed, isNull);
    final l10n = AppLocalizations.of(tester.element(find.byType(ClientErrorLogsView)));
    expect(find.text(l10n.t('app_native.compat.feature_needs_newer_core')), findsOneWidget);
  });
}
