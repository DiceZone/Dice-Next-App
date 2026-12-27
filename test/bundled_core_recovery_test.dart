// Tests for bundled core process status, crash recovery without killing the UI,
// and graceful manual core restart with spinner & auto-reconnect.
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
import 'package:dice_next_app/layout/app_shell.dart';
import 'package:dice_next_app/main.dart' show DiceNextApp;
import 'package:dice_next_app/platform/bundled_core_host.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/theme/dice_logo.dart';
import 'package:dice_next_app/ws/ws_client.dart';

http.Response _ok(Object? data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Widget _wrapApp(AppState state, Widget home) =>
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
        home: home,
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  tearDown(() {
    BundledCoreHost.instance.resetForTesting();
  });

  AppState startupState(MockClient client) {
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: client,
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    return state;
  }

  testWidgets('cold start stays on the spinner until the current local port is ready', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var address = 'http://127.0.0.1:18089';
    var ready = false;
    final probes = <int>[];
    BundledCoreHost.instance.debugStatusReader = () async => BundledCoreStatus(
      bundled: true, running: true, panelUrl: address,
    );
    final state = startupState(MockClient((request) async {
      if (request.url.path != '/api/auth/status') return _ok({});
      probes.add(request.url.port);
      if (!ready) throw const CoreUnreachableException('Connection refused');
      return _ok({'required': true, 'authed': false, 'need_setup': true});
    }));
    final phases = <AuthGatePhase>[];
    state.addListener(() => phases.add(state.authPhase));
    final init = state.initialize();
    await tester.pumpWidget(_wrapApp(state, const AuthGate(child: SizedBox())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(DiceNextLogo), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('等待内置核心'), findsOneWidget);
    expect(probes, [18089, 18089]);
    address = 'http://127.0.0.1:19222';
    ready = true;
    await tester.pump(const Duration(milliseconds: 350));
    await init;
    expect(probes.last, 19222);
    expect(state.authPhase, AuthGatePhase.setup);
    expect(state.activeConnection?.url, address);
    expect(state.startingBundledCore, isFalse);
    expect(phases, isNot(contains(AuthGatePhase.unreachable)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a live WebView on the stale port cannot win bundled startup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var ready = false;
    final probes = <int>[];
    BundledCoreHost.instance.debugStatusReader = () async => BundledCoreStatus(
      bundled: true,
      running: ready,
      panelUrl: ready ? 'http://127.0.0.1:18089' : 'http://127.0.0.1:18088',
    );
    final state = startupState(MockClient((request) async {
      probes.add(request.url.port);
      return _ok({'required': true, 'authed': false});
    }));
    final init = state.initialize();
    await tester.pump();
    expect(probes, isEmpty);
    ready = true;
    await tester.pump(const Duration(milliseconds: 350));
    await init;
    expect(probes, [18089]);
    expect(state.isConnectedToBundledCore, isTrue);
    expect(state.activeConnection?.url, state.bundledCoreUrl);
    expect(state.api.baseUrl, 'http://127.0.0.1:18089');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dicenext_core_url'), state.bundledCoreUrl);
    expect(prefs.getString('dicenext_core_connections'), contains('18089'));
  });

  testWidgets('Android resume follows a moved bundled core without duplicating saved entries', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var port = 18088;
    BundledCoreHost.instance.debugStatusReader = () async => BundledCoreStatus(
      bundled: true, running: true, panelUrl: 'http://127.0.0.1:$port',
    );
    final probes = <int>[];
    final state = startupState(MockClient((request) async {
      probes.add(request.url.port);
      return _ok({'required': true, 'authed': false});
    }));
    await state.initialize();
    await tester.pumpWidget(DiceNextApp(appState: state));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    port = 18089;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(state.api.baseUrl, 'http://127.0.0.1:18089');
    await state.refreshBundledCoreStatus();
    expect(probes, [18088, 18089]);
    expect(state.activeConnection?.url, state.bundledCoreUrl);
    expect(state.connections.where((c) => c.url == state.bundledCoreUrl), hasLength(1));
    expect(state.authPhase, AuthGatePhase.login);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('late local discovery adds a switchable entry without stealing a remote session', () async {
    SharedPreferences.setMockInitialValues({'dicenext_core_url': 'https://remote.example'});
    String? local;
    BundledCoreHost.instance.debugStatusReader = () async => BundledCoreStatus(
      bundled: true, running: local != null, panelUrl: local,
    );
    final state = startupState(MockClient((request) async {
      expect(request.url.host, 'remote.example');
      return _ok({'required': true, 'authed': false});
    }));
    await state.initialize();
    local = 'http://127.0.0.1:18089';
    await state.refreshBundledCoreStatus();
    expect(state.connections.map((c) => c.url), unorderedEquals([local, 'https://remote.example']));
    expect(state.activeConnection?.url, 'https://remote.example');
    expect(state.api.baseUrl, 'https://remote.example');
  });

  test('restart waits for a fresh address even if the old port responds', () async {
    SharedPreferences.setMockInitialValues({});
    var restarting = false;
    var reads = 0;
    final probes = <int>[];
    BundledCoreHost.instance
      ..debugRestarter = () async {
        restarting = true;
        return true;
      }
      ..debugStatusReader = () async {
        if (restarting && reads++ == 0) {
          return const BundledCoreStatus(bundled: true, running: false);
        }
        return BundledCoreStatus(
          bundled: true,
          running: true,
          panelUrl: restarting ? 'http://127.0.0.1:18089' : 'http://127.0.0.1:18088',
        );
      };
    final state = startupState(MockClient((request) async {
      probes.add(request.url.port);
      if (request.url.path == '/api/system/status') {
        return _ok({'version': '3.1.0', 'buildNumber': 0});
      }
      return _ok({'required': true, 'authed': false});
    }));
    await state.initialize(autoProbe: false);
    final result = await state.restartBundledCore(
      pollInterval: const Duration(milliseconds: 5),
      timeout: const Duration(seconds: 1),
    );
    expect(result.ok, isTrue);
    expect(probes, [18089, 18089]);
    expect(state.activeConnection?.url, 'http://127.0.0.1:18089');
    expect(state.api.baseUrl, state.bundledCoreUrl);
  });

  testWidgets('missing panel address times out and stops polling instead of using the default port', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var reads = 0;
    BundledCoreHost.instance.debugStatusReader = () async {
      reads++;
      return const BundledCoreStatus(bundled: true, running: false);
    };
    final state = startupState(MockClient((_) async => fail('No panel URL yet')));
    final init = state.initialize();
    await tester.pump();
    expect(state.startingBundledCore, isTrue);
    await tester.pump(const Duration(seconds: 25));
    await init;
    await tester.pump(const Duration(milliseconds: 400));
    final after = reads;
    expect(state.authPhase, AuthGatePhase.unreachable);
    expect(state.startingBundledCore, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(reads, after);
  });

  test('a saved remote profile skips bundled startup polling', () async {
    SharedPreferences.setMockInitialValues({'dicenext_core_url': 'https://remote.example'});
    BundledCoreHost.instance.debugStatusReader = () async => const BundledCoreStatus(
      bundled: true, running: false, panelUrl: 'http://127.0.0.1:18089',
    );
    final state = startupState(MockClient((request) async {
      expect(request.url.host, 'remote.example');
      return _ok({'required': true, 'authed': false});
    }));
    await state.initialize();
    expect(state.coreUrl, 'https://remote.example');
    expect(state.authPhase, AuthGatePhase.login);
    expect(state.startingBundledCore, isFalse);
  });

  testWidgets(
      'AuthGate shows human-readable stopped message and recovers bundled core on tap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var coreAlive = false;
    var restartCalls = 0;

    BundledCoreHost.instance
      ..debugStatusReader = (() async => BundledCoreStatus(
            bundled: true,
            running: coreAlive,
            panelUrl: 'http://127.0.0.1:18088',
          ))
      ..debugRestarter = (() async {
        restartCalls++;
        coreAlive = true;
        return true;
      });

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (!coreAlive) {
          throw const CoreUnreachableException('Connection refused');
        }
        if (request.url.path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (request.url.path == '/api/system/status') {
          return _ok({'version': '3.0.0', 'buildNumber': '1012'});
        }
        if (request.url.path == '/api/system/update') {
          return _ok({
            'current': {'version': '3.0.0', 'build': 1012},
            'phase': 'idle',
            'updateAvailable': false,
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
      running: false,
    );
    await state.probeCore();

    await tester.pumpWidget(
      _wrapApp(
        state,
        const AuthGate(
          child: Scaffold(body: Center(child: Text('Recovered UI'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(AuthGate)));

    expect(find.text(l10n.t('core.bundled_stopped_title')), findsOneWidget);
    expect(find.text(l10n.t('core.bundled_stopped_desc')), findsOneWidget);
    expect(find.text(l10n.t('core.bundled_restart_action')), findsOneWidget);

    // Tapping restart launches the core and restores the authenticated UI.
    await tester.tap(find.text(l10n.t('core.bundled_restart_action')));
    await tester.pumpAndSettle();

    expect(restartCalls, 1);
    expect(state.authPhase, AuthGatePhase.authenticated);
    expect(state.bundledCoreRunning, isTrue);
    expect(find.text('Recovered UI'), findsOneWidget);
  });

  testWidgets(
      'AppShell shows graceful restarting spinner during manual restart and recovery button on crash',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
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
      running: false,
    );

    await tester.pumpWidget(
      _wrapApp(
        state,
        const AppShell(
          currentPath: '/',
          child: Center(child: Text('Main Workspace')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)));

    // Crash state: human-readable strip + one-click bundled restart button.
    state.markCoreDisconnected();
    await tester.pump();
    expect(find.text(l10n.t('banner.bundled_core_stopped')), findsOneWidget);
    expect(find.text(l10n.t('core.bundled_restart_action')), findsOneWidget);

    // Manual restart state: calm spinner strip instead of crash warning.
    state.debugSetRestartingCore(true, targetUrl: 'http://127.0.0.1:18088');
    await tester.pump();
    expect(find.text(l10n.t('banner.restarting_core')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(l10n.t('banner.bundled_core_stopped')), findsNothing);
  });

  test('AppState.restartConnectedCore restarts remote core and waits until back online',
      () async {
    SharedPreferences.setMockInitialValues({});
    var restartPosted = false;
    var statusAttempts = 0;

    final jar = PersistentCookieJar();
    final remoteUrl = 'https://remote.dice.example:18088';
    final api = CoreApiClient(
      baseUrl: remoteUrl,
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (request.url.path == '/api/system/restart' &&
            request.method == 'POST') {
          restartPosted = true;
          return _ok({'message': 'restarting'});
        }
        if (request.url.path == '/api/system/status') {
          statusAttempts++;
          if (statusAttempts == 1) {
            throw const CoreUnreachableException('Restarting');
          }
          return _ok({'version': '3.0.0', 'buildNumber': '1020'});
        }
        if (request.url.path == '/api/system/update') {
          return _ok({
            'current': {'version': '3.0.0', 'build': 1020},
            'phase': 'idle',
            'updateAvailable': false,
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
    await state.setCoreUrl(remoteUrl, reconnect: false);

    final res = await state.restartConnectedCore(
      initialDelay: Duration.zero,
      pollInterval: const Duration(milliseconds: 5),
      timeout: const Duration(seconds: 2),
    );

    expect(restartPosted, isTrue);
    expect(res.ok, isTrue);
    expect(state.restartingCore, isFalse);
    expect(state.authPhase, AuthGatePhase.authenticated);
  });

  test('standalone client ignores leftover panelUrl when bundled is false', () async {
    SharedPreferences.setMockInitialValues({});
    var restartPosted = false;
    BundledCoreHost.instance
      ..debugStatusReader = (() async => const BundledCoreStatus(
            bundled: false,
            running: false,
            panelUrl: 'http://127.0.0.1:18088',
          ))
      ..debugRestarter = (() async => false);

    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (request.url.path == '/api/system/restart' &&
            request.method == 'POST') {
          restartPosted = true;
          return _ok({'message': 'restarting'});
        }
        if (request.url.path == '/api/system/status') {
          return _ok({'version': '3.0.0', 'buildNumber': '1020'});
        }
        if (request.url.path == '/api/system/update') {
          return _ok({
            'current': {'version': '3.0.0', 'build': 1020},
            'phase': 'idle',
            'updateAvailable': false,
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

    await state.initialize(autoProbe: false, discoverLocalCore: true);
    await state.refreshBundledCoreStatus();

    expect(state.hasBundledCore, isFalse);
    expect(state.isConnectedToBundledCore, isFalse);

    final res = await state.restartConnectedCore(
      initialDelay: Duration.zero,
      pollInterval: const Duration(milliseconds: 5),
      timeout: const Duration(seconds: 2),
    );
    expect(restartPosted, isTrue);
    expect(res.ok, isTrue);
  });

  testWidgets(
      'fresh standalone client shows friendly connect screen instead of raw unreachable error',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((request) async {
        if (request.url.host == 'remote.dice.example' &&
            request.url.path == '/api/auth/status') {
          return _ok({'required': false, 'authed': true, 'passwordless': true});
        }
        if (request.url.host == 'remote.dice.example' &&
            request.url.path == '/api/system/status') {
          return _ok({'version': '3.0.1', 'buildNumber': '1015'});
        }
        if (request.url.host == 'remote.dice.example' &&
            request.url.path == '/api/system/update') {
          return _ok({
            'current': {'version': '3.0.1', 'build': 1015},
            'phase': 'idle',
            'updateAvailable': false,
          });
        }
        throw const CoreUnreachableException(
          'ClientException with SocketException: Connection refused (errno = 61)',
        );
      }),
    );

    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);

    await state.initialize(discoverLocalCore: false);

    await tester.pumpWidget(
      _wrapApp(
        state,
        const AuthGate(
          child: Scaffold(body: Center(child: Text('Workspace ready'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.byType(AuthGate)));
    // Friendly welcome & connect form is shown directly (no scary error title or raw SocketException).
    expect(find.text(l10n.t('core.connect_title')), findsOneWidget);
    expect(find.text(l10n.t('core.unreachable_title')), findsNothing);
    expect(find.textContaining('SocketException'), findsNothing);

    // User can type host:port without http:// scheme and connect directly.
    await tester.enterText(find.byType(TextField), 'remote.dice.example:18088');
    await tester.tap(find.text(l10n.t('core.connect_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Workspace ready'), findsOneWidget);
    expect(state.coreUrl, 'http://remote.dice.example:18088');
    expect(state.hasConfiguredCore, isTrue);
  });
}
