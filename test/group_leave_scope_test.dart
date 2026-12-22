import 'dart:convert';

import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/data/groups_players_pages.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(dynamic data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _account(String adapterId, {bool left = false}) => {
      'adapterId': adapterId,
      'adapterName': adapterId,
      'platform': 'onebot_v11',
      'endpointId': 'native-$adapterId',
      'connected': true,
      'canLeaveGroup': true,
      'left': left,
    };

// The core's group list: bot accounts live under `accounts`, never at the top.
List<Map<String, dynamic>> _groups() => [
      {
        'platform': 'onebot_v11',
        'groupId': '1001',
        'name': '单骰娘群',
        'enabled': true,
        'left': false,
        'accounts': [_account('opq-1')],
      },
      {
        'platform': 'onebot_v11',
        'groupId': '1002',
        'name': '双骰娘群',
        'enabled': true,
        'left': false,
        'accounts': [_account('opq-1'), _account('napcat-2')],
      },
    ];

MockClient _client(List<Map<String, dynamic>> actions) => MockClient((req) async {
      final p = req.url.path;
      if (p == '/api/auth/status') {
        return _ok({'required': false, 'authed': true, 'role': 'full', 'passwordless': true});
      }
      if (p == '/api/system/status') {
        return _ok({'status': 'ok', 'version': '3.0.0', 'api_level': 1, 'min_client_api_level': 1});
      }
      if (p == '/api/groups') return _ok(_groups());
      if (p == '/api/adapters') return _ok(const []);
      if (p.endsWith('/action') && req.method == 'POST') {
        actions.add({'path': p, ...jsonDecode(req.body) as Map<String, dynamic>});
        return _ok({'accepted': true});
      }
      return _ok(const {});
    });

Future<AppState> _boot(MockClient client) async {
  SharedPreferences.setMockInitialValues({});
  final jar = PersistentCookieJar();
  final state = AppState(
    cookieJar: jar,
    api: CoreApiClient(baseUrl: 'http://127.0.0.1:18088', cookieJar: jar, httpClient: client),
    ws: CoreWsClient(cookieJar: jar),
    enableWs: false,
  );
  await state.initialize(autoProbe: true, discoverLocalCore: false);
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('batch leave names the one joined account and refuses to guess between two', (tester) async {
    await tester.runAsync(AppLocalizations.preloadAll);
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final actions = <Map<String, dynamic>>[];
    final state = await _boot(_client(actions));
    addTearDown(state.dispose);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: state.locale,
        supportedLocales: [for (final lang in supportedAppLanguages) lang.locale],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: GroupsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    final boxes = find.byType(StudioCheckbox);
    expect(boxes, findsNWidgets(2));
    await tester.tap(boxes.at(0));
    await tester.tap(boxes.at(1));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.byType(GroupsPage)));
    await tester.tap(find.text(l10n.t('group_management.batch')).first);
    await tester.pumpAndSettle();

    // Nothing is sent before the accounts have been reviewed.
    expect(actions, isEmpty);
    expect(find.textContaining('单骰娘群 (1001)\nopq-1'), findsOneWidget);
    await tester.tap(find.text(l10n.t('group_management.submit')));
    await tester.pumpAndSettle();

    // Only the single-bot group is submitted, with its account and endpoint.
    expect(actions, hasLength(1));
    expect(actions.single['path'], '/api/groups/onebot_v11/1001/action');
    expect(actions.single['action'], 'leave');
    expect(actions.single['adapterId'], 'opq-1');
    expect(actions.single['endpointId'], 'native-opq-1');
    // The two-bot group is reported instead of silently skipped.
    expect(
      find.textContaining(l10n.t('app_native.ui.groups_players.leave_ambiguous')),
      findsOneWidget,
    );
  });
}
