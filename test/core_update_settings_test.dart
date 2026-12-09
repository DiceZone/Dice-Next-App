// The core update panel reads `pending` (not a phase name) to enable
// installation, and writes automatic-update settings back with PUT.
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
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/about_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(Object? data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  testWidgets('a staged Android update can be installed and settings are saved',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = <String, Object>{
      'autoCheck': true,
      'intervalHours': 6,
      'autoAction': 'download',
      'scheduledInstall': false,
      'installTime': '04:00',
      'source': 'auto',
      'customMirror': '',
    };
    final posts = <String>[];
    final puts = <Map<String, dynamic>>[];
    Map<String, Object?> status() => {
          'current': {'version': '3.0.0', 'build': 997, 'tag': 'v3.0.0-beta.997'},
          'latest': {'version': '3.0.0', 'build': 999, 'tag': 'v3.0.0-beta.999'},
          'platform': {'os': 'android', 'arch': 'arm64'},
          'updateAvailable': true,
          // After a download the core reports `staged`; after a restart it
          // reports `idle`. Either way `pending` says a package is waiting.
          'phase': 'idle',
          'error': '',
          'installSupported': true,
          'downloadSupported': true,
          'scheduledInstallSupported': false,
          'pending': true,
          'pendingTag': 'v3.0.0-beta.999',
          'settings': settings,
        };
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/system/status') {
          return _ok({'version': '3.0.0', 'buildNumber': '997'});
        }
        if (path == '/api/system/update') {
          if (request.method == 'PUT') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            puts.add(body);
            settings.addAll(body.cast<String, Object>());
          }
          return _ok(status());
        }
        if (path.startsWith('/api/system/update/')) {
          posts.add(path);
          return _ok(status());
        }
        return http.Response('{}', 404);
      }),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await tester.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: state,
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
        home: const Scaffold(
          body: SingleChildScrollView(child: UpdateSettingsView()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(UpdateSettingsView)));

    // The staged 999 package is already there: downloading again is off,
    // installing (which opens the system installer on Android) is on.
    await tester.tap(find.text(l10n.t('about.download_update')));
    await tester.tap(find.text(l10n.t('about.update_install_android')));
    await tester.pumpAndSettle();
    expect(posts, ['/api/system/update/install']);
    expect(find.text(l10n.t('about.phase_staged')), findsOneWidget);

    // Automatic update settings are shown and save silently.
    expect(find.text(l10n.t('about.update_settings')), findsOneWidget);
    expect(find.text(l10n.t('about.action_download')), findsOneWidget);
    // Android cannot install by itself, so there is no scheduled install row.
    expect(find.text(l10n.t('about.update_scheduled_install')), findsNothing);
    final autoCheck = find.ancestor(
      of: find.text(l10n.t('about.update_auto_check')),
      matching: find.byType(StudioGroupedRow),
    );
    await tester.tap(find.descendant(of: autoCheck, matching: find.byType(V2Switch)));
    await tester.pumpAndSettle();
    expect(puts, [
      {'autoCheck': false},
    ]);
    expect(find.byType(SnackBar), findsNothing);
  });
}
