// Tests for the redesigned Software Updates screen (Client Update + Core Update
// entry) and CoreUpdatePage across bundled/inseparable, separable, and remote
// core scenarios.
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

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/about_page.dart';
import 'package:dice_next_app/pages/settings_page.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/update/app_updater.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(Object? data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _fail(String message) => http.Response(
      jsonEncode({'code': 1, 'message': message}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapTestApp(AppState state, Widget child) =>
    ChangeNotifierProvider<AppState>.value(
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
        home: Scaffold(
          body: SingleChildScrollView(child: child),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  tearDown(() {
    AppUpdater.instance.resetForTesting();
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

    await tester.pumpWidget(_wrapTestApp(state, const CoreUpdatePage()));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(CoreUpdatePage)));

    // The staged 999 package is already there: downloading again is off,
    // installing (which opens the system installer on Android) is on.
    await tester.tap(find.text(l10n.t('about.update_download')));
    await tester.tap(find.text(l10n.t('about.update_install_android')));
    await tester.pumpAndSettle();
    expect(posts, ['/api/system/update/install']);
    expect(find.text(l10n.t('about.phase_staged')), findsOneWidget);

    // Open the dedicated Core Update Settings subpage.
    expect(find.text(l10n.t('about.update_settings')), findsOneWidget);
    await tester.tap(find.text(l10n.t('about.update_settings')));
    await tester.pumpAndSettle();

    expect(find.text(l10n.t('about.action_download')), findsOneWidget);
    // Android cannot install by itself, so there is no scheduled install row.
    expect(find.text(l10n.t('about.update_scheduled_install')), findsNothing);
    final autoCheck = find.ancestor(
      of: find.text(l10n.t('about.update_auto_check')),
      matching: find.byType(StudioGroupedRow),
    );
    await tester.tap(
      find.descendant(of: autoCheck, matching: find.byType(V2Switch)),
    );
    await tester.pumpAndSettle();
    expect(puts, [
      {'autoCheck': false},
    ]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
      'inseparable macOS bundle connected locally lists both versions and disables Core Update',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.macBundle,
      path: '/Applications/Dice!Next.app',
      coreInside: true,
    );
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((_) async => _ok({})),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    state.debugSetBundledCore(
      url: 'http://127.0.0.1:18088',
      version: const VersionInfo(version: '3.0.0', build: 1005),
      running: true,
    );

    await tester.pumpWidget(_wrapTestApp(state, const UpdateSettingsView()));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(UpdateSettingsView)));

    // Both client version and bundled core version are shown separately.
    expect(find.text(l10n.t('app_native.app_update.current')), findsOneWidget);
    expect(
      find.text(l10n.t('app_native.app_update.bundled_core_version')),
      findsOneWidget,
    );
    expect(find.text('beta-3.0.0(1005)'), findsOneWidget);
    expect(find.descendant(
      of: find.widgetWithText(StudioGroupedRow, l10n.t('app_native.app_update.current')),
      matching: find.byType(V2Badge),
    ), findsNothing);
    expect(find.descendant(
      of: find.widgetWithText(StudioGroupedRow, l10n.t('app_native.app_update.bundled_core_version')),
      matching: find.byType(V2Badge),
    ), findsOneWidget);

    // Core Update entry is disabled with the bundled hint.
    expect(
      find.text(l10n.t('app_native.app_update.core_follows_client')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.t('app_native.app_update.core_in_app')),
      findsOneWidget,
    );

    // Tapping disabled Core Update does not open CoreUpdatePage.
    await tester.tap(find.text(l10n.t('about.core_update_section')).last);
    await tester.pumpAndSettle();
    expect(find.byType(CoreUpdatePage), findsNothing);
  });

  testWidgets(
      'inseparable Android bundle connected to remote core enables Core Update subpage',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.androidWithCore,
      coreInside: true,
    );
    final jar = PersistentCookieJar();
    final remoteUrl = 'https://remote.dice.example:18088';
    final api = CoreApiClient(
      baseUrl: remoteUrl,
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (request.url.path == '/api/system/status') {
          return _ok({'version': '3.0.0', 'buildNumber': '1020'});
        }
        if (request.url.path == '/api/system/update') {
          return _ok({
            'current': {
              'version': '3.0.0',
              'build': 1020,
              'tag': 'v3.0.0-beta.1020',
            },
            'latest': {
              'version': '3.0.0',
              'build': 1025,
              'tag': 'v3.0.0-beta.1025',
            },
            'platform': {'os': 'linux', 'arch': 'amd64'},
            'updateAvailable': true,
            'phase': 'error',
            'error': 'github timeout',
            'installSupported': false,
            'downloadSupported': false,
            'selfUpdateBlockedReason': 'container',
          });
        }
        if (request.url.path == '/api/system/update/check') {
          return _fail('another update operation is already running');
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
    state.debugSetBundledCore(
      url: 'http://127.0.0.1:18088',
      version: const VersionInfo(version: '3.0.0', build: 1001),
      running: true,
    );
    await state.setCoreUrl(remoteUrl, reconnect: false);

    await tester.binding.setSurfaceSize(const Size(500, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_wrapTestApp(state, const UpdateSettingsView()));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(UpdateSettingsView)));

    // Android bundled package still shows client check + local bundled version!
    expect(find.text(l10n.t('app_native.app_update.check')), findsOneWidget);
    expect(find.text('beta-3.0.0(1001)'), findsOneWidget);

    // Core Update entry targets remote core and opens CoreUpdatePage.
    expect(find.textContaining(remoteUrl), findsOneWidget);
    await tester.tap(find.text(l10n.t('about.core_update_section')).last);
    await tester.pumpAndSettle();
    expect(find.byType(CoreUpdatePage), findsOneWidget);

    // Error details and container hint render visibly.
    expect(find.text('github timeout'), findsOneWidget);
    expect(find.text(l10n.t('about.update_container_hint', {'type': 'container'})), findsOneWidget);

    // Clicking Check when core reports "already running" refreshes cleanly
    // instead of popping an error SnackBar.
    await tester.tap(find.text(l10n.t('about.update_check')));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('separable Windows client hides bundled core row in Client Update',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.windowsLauncher,
      path: r'C:\DiceNext\DiceNext-App.exe',
      coreInside: false,
    );
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((_) async => _ok({})),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    state.debugSetBundledCore(
      url: 'http://127.0.0.1:18088',
      version: const VersionInfo(version: '3.0.0', build: 1005),
      running: true,
    );

    await tester.pumpWidget(_wrapTestApp(state, const UpdateSettingsView()));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(UpdateSettingsView)));

    expect(
      find.text(l10n.t('app_native.app_update.bundled_core_version')),
      findsNothing,
    );
    expect(
      find.text(l10n.t('app_native.app_update.core_separable_entry_hint')),
      findsOneWidget,
    );
    expect(find.descendant(
      of: find.widgetWithText(StudioGroupedRow, l10n.t('app_native.app_update.current')),
      matching: find.byType(V2Badge),
    ), findsOneWidget);
  });

  testWidgets(
      'mobile SettingsPage drill-down saves interval, auto-action, and download source cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.androidWithCore,
      coreInside: true,
    );
    final settings = <String, Object>{
      'autoCheck': true,
      'intervalHours': 6,
      'autoAction': 'notify',
      'scheduledInstall': false,
      'installTime': '04:00',
      'source': 'auto',
      'customMirror': '',
    };
    final puts = <Map<String, dynamic>>[];
    var updateGets = 0;
    final jar = PersistentCookieJar();
    const remoteUrl = 'https://remote.dice.example:18088';
    final api = CoreApiClient(
      baseUrl: remoteUrl,
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (path == '/api/system/status') {
          return _ok({'version': '3.0.1', 'buildNumber': '1001'});
        }
        if (path == '/api/system/update') {
          if (request.method == 'PUT') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            puts.add(body);
            settings.addAll(body.cast<String, Object>());
          } else {
            updateGets++;
          }
          return _ok({
            'current': {'version': '3.0.1', 'build': 1001, 'tag': 'v3.0.1-beta.1001'},
            'latest': {'version': '3.0.3', 'build': 1003, 'tag': 'v3.0.3-beta.1003'},
            'platform': {'os': 'android', 'arch': 'arm64'},
            'updateAvailable': true,
            'phase': 'available',
            'error': '',
            'installSupported': true,
            'downloadSupported': true,
            'scheduledInstallSupported': false,
            'pending': false,
            'settings': settings,
          });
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
    state.debugSetBundledCore(
      url: 'http://127.0.0.1:18088',
      version: const VersionInfo(version: '3.0.1', build: 1001),
      running: true,
    );
    await state.setCoreUrl(remoteUrl, reconnect: false);

    // Narrow phone layout (< 860px) exercises _SettingsSubRouteStack.
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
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
            body: SettingsPage(initialSection: 'updates'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)));

    // Level 1 -> Level 2: Core Update
    await tester.tap(find.text(l10n.t('about.core_update_section')).last);
    await tester.pumpAndSettle();
    expect(find.byType(CoreUpdatePage), findsOneWidget);

    // Level 2 -> Level 3: Core Update Settings subpage
    await tester.tap(find.text(l10n.t('about.update_settings')));
    await tester.pumpAndSettle();

    // Level 3 -> Level 4: Change check interval to 1 hour.
    await tester.tap(find.text(l10n.t('about.update_interval')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.update_hours', {'count': '1'})));
    await tester.pumpAndSettle();

    // Level 3 -> Level 4: Change auto-action to auto-download.
    await tester.tap(find.text(l10n.t('about.update_auto_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.action_download')));
    await tester.pumpAndSettle();

    // Level 3 -> Level 4: Change download source to mirror.
    await tester.tap(find.text(l10n.t('about.update_source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.source_mirror')));
    await tester.pumpAndSettle();

    expect(puts, [
      {'intervalHours': 1},
      {'autoAction': 'download'},
      {'source': 'mirror'},
    ]);
    // CoreUpdatePage stayed mounted across all subpage pushes/pops (no remount refetch).
    expect(updateGets, 1);
    expect(find.text(l10n.t('about.update_hours', {'count': '1'})), findsOneWidget);
    expect(find.text(l10n.t('about.action_download')), findsOneWidget);
    expect(find.text(l10n.t('about.source_mirror')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
      'outdated staged package disables Install and package detail page can view full name and delete',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var pending = true;
    var pendingTag = 'v3.0.1-beta.1001';
    var pendingAssetName = 'DiceNext-v3.0.1-beta.1001-android-arm64-v8a-full.apk';
    var pendingAssetSize = 52428800;
    final posts = <String>[];
    var deleteCalls = 0;

    Map<String, Object?> status() => {
          'current': {'version': '3.0.0', 'build': 1000, 'tag': 'v3.0.0-beta.1000'},
          'latest': {
            'version': '3.0.3',
            'build': 1003,
            'tag': 'v3.0.3-beta.1003',
            'asset': {
              'name': 'DiceNext-v3.0.3-beta.1003-android-arm64-v8a-full.apk',
              'size': 53000000,
              'sha256': 'deadbeef12345678',
            },
          },
          'platform': {'os': 'android', 'arch': 'arm64'},
          'updateAvailable': true,
          'phase': 'available',
          'error': '',
          'installSupported': true,
          'downloadSupported': true,
          'scheduledInstallSupported': false,
          'pending': pending,
          'pendingTag': pending ? pendingTag : '',
          'pendingAssetName': pending ? pendingAssetName : '',
          'pendingAssetSize': pending ? pendingAssetSize : 0,
          'pendingMatchesLatest': false,
          'settings': {
            'autoCheck': true,
            'intervalHours': 6,
            'autoAction': 'download',
            'scheduledInstall': false,
            'installTime': '04:00',
            'source': 'auto',
            'customMirror': '',
          },
        };

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/system/status') {
          return _ok({'version': '3.0.0', 'buildNumber': '1000'});
        }
        if (path == '/api/system/update') {
          return _ok(status());
        }
        if (path == '/api/system/update/pending' && request.method == 'DELETE') {
          deleteCalls++;
          pending = false;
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

    await tester.pumpWidget(_wrapTestApp(state, const CoreUpdatePage()));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(CoreUpdatePage)));

    // Outdated staged package (3.0.1 while 3.0.3 is available) must NOT be installable!
    expect(
      find.text(l10n.t('about.package_outdated_hint', {
        'staged': pendingTag,
        'latest': 'v3.0.3-beta.1003',
      })),
      findsOneWidget,
    );
    await tester.tap(find.text(l10n.t('about.update_install_android')));
    await tester.pumpAndSettle();
    expect(posts, isEmpty);

    // Clicking the Update Package row opens the package detail page with full filename.
    await tester.tap(find.text(l10n.t('about.update_asset')));
    await tester.pumpAndSettle();
    expect(find.text(pendingAssetName), findsOneWidget);
    expect(find.text(l10n.t('about.package_delete_action')), findsOneWidget);

    // Deleting asks for confirmation, sends DELETE /api/system/update/pending, and updates status.
    await tester.tap(find.text(l10n.t('about.package_delete_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.package_delete_action')).last);
    await tester.pumpAndSettle();
    expect(deleteCalls, 1);
    expect(find.text(l10n.t('about.package_none_staged')), findsOneWidget);
  });

  testWidgets('already-installed staged package is never installable even on older cores',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final posts = <String>[];
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/system/status') {
          return _ok({'version': '3.0.1', 'buildNumber': '1001'});
        }
        if (path == '/api/system/update') {
          return _ok({
            'current': {'version': '3.0.1', 'build': 1001, 'tag': 'v3.0.1-beta.1001'},
            'latest': null,
            'platform': {'os': 'android', 'arch': 'arm64'},
            'updateAvailable': false,
            'phase': 'staged',
            'error': '',
            'installSupported': true,
            'downloadSupported': true,
            'pending': true,
            'pendingTag': 'v3.0.1-beta.1001',
            // Intentionally omit pendingMatchesLatest to simulate older core.
          });
        }
        if (path.startsWith('/api/system/update/')) {
          posts.add(path);
          return _ok({});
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

    await tester.pumpWidget(_wrapTestApp(state, const CoreUpdatePage()));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(CoreUpdatePage)));

    await tester.tap(find.text(l10n.t('about.update_install_android')));
    await tester.pumpAndSettle();
    expect(posts, isEmpty);
  });

  testWidgets(
      'dev/manual build with coreInside still locks Core Update when connected locally',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.manual,
      coreInside: true,
    );
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((_) async => _ok({})),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    state.debugSetBundledCore(
      url: 'http://127.0.0.1:18088',
      version: const VersionInfo(version: '3.0.1', build: 1009),
      running: true,
    );

    await tester.pumpWidget(_wrapTestApp(state, const UpdateSettingsView()));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(UpdateSettingsView)));

    expect(find.text('beta-3.0.1(1009)'), findsOneWidget);
    expect(find.text(l10n.t('app_native.app_update.core_follows_client')), findsOneWidget);
    expect(find.text(l10n.t('app_native.app_update.core_in_app')), findsOneWidget);
    // "Open release page" entry has been removed even on manual/dev targets.
    expect(find.text(l10n.t('app_native.app_update.open_page')), findsNothing);
    await tester.tap(find.text(l10n.t('about.core_update_section')).last);
    await tester.pumpAndSettle();
    expect(find.byType(CoreUpdatePage), findsNothing);
  });

  testWidgets(
      'client update settings open in a dedicated subpage and save independently of core',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppUpdater.instance.debugTarget = const AppInstallTarget(
      kind: AppInstallKind.manual,
      coreInside: true,
    );
    var coreRequests = 0;
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/system/update') coreRequests++;
        return _ok({});
      }),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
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
            body: SettingsPage(initialSection: 'updates'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)));

    // Open Client Update Settings subpage.
    expect(find.text(l10n.t('app_native.app_update.open_page')), findsNothing);
    await tester.tap(find.text(l10n.t('app_native.app_update.settings_entry')));
    await tester.pumpAndSettle();

    // Change interval -> 3h, autoAction -> download, source -> mirror.
    await tester.tap(find.text(l10n.t('about.update_interval')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.update_hours', {'count': '3'})));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.t('about.update_auto_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.action_download')));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.t('about.update_source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.t('about.source_mirror')));
    await tester.pumpAndSettle();

    expect(AppUpdater.instance.settings.intervalHours, 3);
    expect(AppUpdater.instance.settings.autoAction, 'download');
    expect(AppUpdater.instance.settings.source, 'mirror');
    expect(coreRequests, 0);
  });
}
