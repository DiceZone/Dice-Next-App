// Several local cores: closing one, keeping it from starting with the App,
// and adding, renaming and deleting cores with data of their own.
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/auth/auth_gate.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/bot_basic_settings_view.dart';
import 'package:dice_next_app/pages/settings_page.dart';
import 'package:dice_next_app/platform/android_bridge.dart';
import 'package:dice_next_app/platform/bundled_core_host.dart';
import 'package:dice_next_app/platform/local_core_store.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/ws/ws_client.dart';

/// Core processes that behave like the real ones: a started core takes its
/// saved port, or the first free one, and publishes it.
class FakeCores extends CoreDriver {
  FakeCores(this.main);

  final String main;
  final running = <String, int>{};
  final calls = <String>[];
  final signedIn = <String>{};
  bool refuseStop = false;

  File _config(String root) => File('$root/config/server.json');

  @override
  Future<BundledCoreStatus?> status(String id, String? root) async {
    final dir = root ?? main;
    final port = running[id];
    return BundledCoreStatus(
      bundled: true,
      running: port != null,
      panelUrl: port == null ? null : 'http://127.0.0.1:$port/',
      stateDir: dir,
    );
  }

  Future<bool> _inUse(int port) async {
    if (running.containsValue(port)) return true;
    try {
      await (await ServerSocket.bind('127.0.0.1', port)).close();
      return false;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> start(String id, String root) async {
    calls.add('start $id');
    final config = _config(root);
    var port = config.existsSync()
        ? (jsonDecode(config.readAsStringSync()) as Map)['port'] as int
        : firstPort;
    while (await _inUse(port)) {
      port++;
    }
    config.parent.createSync(recursive: true);
    config.writeAsStringSync(jsonEncode({'port': port}));
    running[id] = port;
    return true;
  }

  @override
  Future<bool> stop(String id, String root) async {
    calls.add('stop $id');
    if (refuseStop) return false;
    running.remove(id);
    return true;
  }

  @override
  Future<bool> restart(String id, String root) async {
    calls.add('restart $id');
    running.remove(id);
    return start(id, root);
  }

  static const firstPort = 43188;
}

http.Response _ok(Object? data) => http.Response(
      jsonEncode({'code': 0, 'message': 'ok', 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  late Directory temp;
  late String mainRoot;
  late FakeCores cores;
  final host = BundledCoreHost.instance;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'dicenext_core_url': 'http://127.0.0.1:${FakeCores.firstPort}'});
    temp = Directory.systemTemp.createTempSync('local-cores-');
    mainRoot = '${temp.path}${Platform.pathSeparator}core';
    Directory(mainRoot).createSync();
    cores = FakeCores(mainRoot);
    host.debugDriver = cores;
  });

  tearDown(() {
    host.resetForTesting();
    temp.deleteSync(recursive: true);
  });

  /// What the platform does before Flutter runs.
  void mainStartsWithApp({int port = FakeCores.firstPort}) {
    File('$mainRoot/config/server.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'port': port}));
    cores.running[mainCoreId] = port;
  }

  AppState newState({List<int>? asked}) {
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          asked?.add(request.url.port);
          if (!cores.running.containsValue(request.url.port)) {
            throw const CoreUnreachableException('Connection refused');
          }
          // Like a real core that has no password yet.
          final id = cores.running.entries
              .firstWhere((e) => e.value == request.url.port)
              .key;
          if (id != mainCoreId && !cores.signedIn.contains(id)) {
            return request.url.path == '/api/auth/status'
                ? _ok({'required': false, 'authed': false, 'need_setup': true})
                : http.Response(
                    jsonEncode({'code': 401, 'message': 'need_setup'}),
                    401,
                    headers: {'content-type': 'application/json; charset=utf-8'},
                  );
          }
          return switch (request.url.path) {
            '/api/auth/status' =>
              _ok({'required': false, 'authed': true, 'passwordless': true}),
            '/api/system/status' => _ok({'version': '3.2.4', 'buildNumber': '0'}),
            '/api/system/tray' => _ok({'text': '', 'port': 1, 'supported': true, 'tooltip': ''}),
            _ => _ok({}),
          };
        }),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    return state;
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  String url(int port) => 'http://127.0.0.1:$port';

  test('a closed core stays closed, keeps the page and can be started again', () async {
    mainStartsWithApp();
    final state = newState();
    await state.initialize();
    expect(state.authPhase, AuthGatePhase.authenticated);

    expect((await state.stopLocalCore(mainCoreId)).ok, isTrue);
    final core = state.localCore(mainCoreId)!;
    expect(core.running, isFalse);
    expect(core.closed, isTrue);
    expect(state.coreDisconnected, isTrue);
    expect(state.authPhase, AuthGatePhase.authenticated);
    await state.refreshBundledCoreStatus();
    await state.probeCore();
    expect(core.closed, isTrue);
    expect(cores.calls, ['stop main']);

    expect((await state.startLocalCore(mainCoreId)).ok, isTrue);
    expect(core.closed, isFalse);
    expect(state.coreDisconnected, isFalse);
    expect(state.authPhase, AuthGatePhase.authenticated);
    expect(cores.calls, ['stop main', 'start main']);
  });

  test('a core that exits by itself is not reported as closed', () async {
    mainStartsWithApp();
    final state = newState();
    await state.initialize();
    cores.running.clear();
    await state.refreshBundledCoreStatus();
    expect(state.localCore(mainCoreId)!.running, isFalse);
    expect(state.localCore(mainCoreId)!.closed, isFalse);
  });

  test('a core that does not start with the App is not waited for', () async {
    await host.setAutostart(mainCoreId, false);
    expect(File('$mainRoot/${LocalCoreStore.noAutostartFile}').existsSync(), isTrue);
    final asked = <int>[];
    final state = newState(asked: asked);
    final clock = Stopwatch()..start();
    await state.initialize();
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    expect(state.authPhase, AuthGatePhase.unreachable);
    expect(state.connectionError, isNull);
    expect(state.localCore(mainCoreId)!.closed, isTrue);
    // Another program may listen on the core's port by now.
    expect(asked, isEmpty);
    expect(cores.calls, isEmpty);

    await state.setLocalCoreAutostart(mainCoreId, true);
    expect(File('$mainRoot/${LocalCoreStore.noAutostartFile}').existsSync(), isFalse);
  });

  test('a new core gets its own folder and a port no other core uses', () async {
    mainStartsWithApp();
    final state = newState();
    await state.initialize();
    // The main core is closed: its port is free, but must stay its own.
    await state.stopLocalCore(mainCoreId);

    final id = await state.createLocalCore('  希亞  ');
    expect(id, '2');
    expect(state.localCore('2')!.running, isFalse);
    expect((await state.startLocalCore('2')).ok, isTrue);
    expect(cores.running, {'2': FakeCores.firstPort + 1});

    final core = state.localCore('2')!;
    expect(core.dataDir, isNot(mainRoot));
    expect(state.localCoreName(core), '希亞');
    expect(state.connections.map((c) => c.url),
        [url(FakeCores.firstPort), url(FakeCores.firstPort + 1)]);
    // The App stays where it was.
    expect(state.coreUrl, url(FakeCores.firstPort));

    expect((await state.startLocalCore(mainCoreId)).ok, isTrue);
    expect(cores.running[mainCoreId], FakeCores.firstPort);
  });

  test('cores started one after another do not take the reserved port', () async {
    mainStartsWithApp();
    final state = newState();
    await state.initialize();
    await state.stopLocalCore(mainCoreId);
    await state.createLocalCore('希亞');
    // Starting the main core while the new one still looks for a port.
    final results = await Future.wait([
      state.startLocalCore('2'),
      state.startLocalCore(mainCoreId),
    ]);
    expect(results.every((r) => r.ok), isTrue);
    expect(cores.running,
        {'2': FakeCores.firstPort + 1, mainCoreId: FakeCores.firstPort});
  });

  test('added cores start with the App unless they are set not to', () async {
    mainStartsWithApp();
    for (final name in ['A', 'B', 'C']) {
      final id = await host.create(name);
      await host.start(id);
      await until(() => cores.running.containsKey(id));
    }
    await host.setAutostart('3', false);
    cores.running.removeWhere((id, _) => id != mainCoreId);
    cores.calls.clear();

    final state = newState();
    await state.initialize();
    await until(() => state.localCore('4')?.running == true);
    expect(cores.calls, ['start 2', 'start 4']);
    expect(state.localCore('3')!.closed, isTrue);
    expect(state.localCores.map((c) => c.id), [mainCoreId, '2', '3', '4']);
  });

  test('the App returns to the added core it was connected to', () async {
    mainStartsWithApp();
    var state = newState();
    await state.initialize();
    final id = await state.createLocalCore('希亞');
    await state.startLocalCore(id);
    final profile =
        state.connections.firstWhere((c) => state.localCoreOf(c)?.id == id);
    await state.selectConnection(profile.id);
    expect(state.activeLocalCore?.id, id);
    expect(state.bundledCoreUrl, url(FakeCores.firstPort));

    cores.running.remove(id);
    state = newState();
    await state.initialize();
    expect(state.activeLocalCore?.id, id);
    expect(state.coreUrl, url(FakeCores.firstPort + 1));
    expect(state.authPhase, AuthGatePhase.setup);
  });

  test('switching to a closed core offers to start it instead of failing', () async {
    mainStartsWithApp();
    final asked = <int>[];
    final state = newState(asked: asked);
    await state.initialize();
    final id = await state.createLocalCore('希亞');
    await state.startLocalCore(id);
    await state.stopLocalCore(id);
    expect(state.authPhase, AuthGatePhase.authenticated);
    expect(state.coreDisconnected, isFalse);

    asked.clear();
    final profile =
        state.connections.firstWhere((c) => state.localCoreOf(c)?.id == id);
    await state.selectConnection(profile.id);
    expect(state.authPhase, AuthGatePhase.unreachable);
    expect(state.activeLocalCore?.closed, isTrue);
    expect(asked, isEmpty);
    expect((await state.startLocalCore(id)).ok, isTrue);
    expect(state.authPhase, AuthGatePhase.setup);
  });

  test('deleting a core removes its folder only', () async {
    mainStartsWithApp();
    final state = newState();
    await state.initialize();
    for (final name in ['A', 'B']) {
      await state.startLocalCore(await state.createLocalCore(name));
    }
    final folder = state.localCore('2')!.dataDir!;
    final other = state.localCore('3')!.dataDir!;
    final profile =
        state.connections.firstWhere((c) => state.localCoreOf(c)?.id == '2');
    await state.selectConnection(profile.id);

    cores.refuseStop = true;
    await expectLater(state.deleteLocalCore('2'), throwsA(isA<FileSystemException>()));
    expect(Directory(folder).existsSync(), isTrue);
    expect(state.localCore('2')!.busy, isFalse);
    cores.refuseStop = false;

    await state.deleteLocalCore('2');
    expect(Directory(folder).existsSync(), isFalse);
    expect(Directory(other).existsSync(), isTrue);
    expect(File('$mainRoot/config/server.json').existsSync(), isTrue);
    expect(Directory(temp.path).listSync(recursive: true).map((e) => e.path),
        isNot(contains(contains('.removed-'))));
    expect(state.localCores.map((c) => c.id), [mainCoreId, '3']);
    expect(state.connections, hasLength(2));
    expect(state.activeLocalCore?.id, mainCoreId);
    expect(state.authPhase, AuthGatePhase.authenticated);

    await state.deleteLocalCore(mainCoreId);
    expect(Directory(mainRoot).existsSync(), isTrue);
    await expectLater(host.delete(mainCoreId), throwsArgumentError);
  });

  test('a failed creation leaves nothing behind', () async {
    final store = LocalCoreStore(mainRoot: mainRoot, coresDir: '${temp.path}/cores');
    await expectLater(
      store.create('A', fill: (root) async {
        File('$root/partial').writeAsStringSync('x');
        throw const FileSystemException('disk full');
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(Directory('${temp.path}/cores').listSync(), isEmpty);
    // A folder that is not a finished core is neither listed nor overwritten.
    Directory('${temp.path}/cores/2').createSync();
    expect(store.addedIds(), isEmpty);
    expect(await store.create('A'), '3');
    expect(store.addedIds(), ['3']);
    await expectLater(store.create('B', maxCores: 3), throwsA(isA<FileSystemException>()));
    for (final id in ['1', '0', '../core', 'a', '']) {
      expect(() => store.rootOf(id), throwsArgumentError, reason: id);
    }
  });

  test('a Windows copy takes the program but none of the user\'s files', () async {
    void put(String path) => File('$mainRoot/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(path);
    const program = [
      'dice-next.exe', 'app/dice-next-core.exe', 'app/lib/curl/curl.dll',
      'web/dist/index.html', 'i18n/zh-Hans.json', 'update-mirrors.json',
      'data/helpdoc/COC/a.json',
    ];
    const own = [
      'config/server.json', 'data/dice.db', 'data/plugins/js/mine.js',
      'data/helpdoc/mine/a.json', 'data/decks/mine.json', 'updates/pending/x',
      '.panel-url', LocalCoreStore.noAutostartFile,
    ];
    [...program, ...own].forEach(put);
    final to = '${temp.path}/copy';
    await LocalCoreStore.copyProgramFiles(mainRoot, to);
    for (final path in program) {
      expect(File('$to/$path').existsSync(), isTrue, reason: path);
    }
    for (final path in own) {
      expect(File('$to/$path').existsSync(), isFalse, reason: path);
    }
  }, skip: !Platform.isWindows);

  test('connections saved by older versions keep working', () async {
    mainStartsWithApp(port: FakeCores.firstPort + 5);
    SharedPreferences.setMockInitialValues({
      'dicenext_core_url': url(FakeCores.firstPort),
      'dicenext_active_core_id': 'desktop-local',
      'dicenext_core_connections': jsonEncode([
        {
          'id': 'desktop-local',
          'name': '我的骰娘',
          'url': url(FakeCores.firstPort),
          'password': 'Secret-1',
        },
        {'id': 'conn-1', 'name': 'Remote', 'url': 'https://remote.example'},
      ]),
    });
    final state = newState();
    await state.initialize();
    expect(state.connections.map((c) => (c.id, c.name, c.url, c.password)), [
      ('desktop-local', '我的骰娘', url(FakeCores.firstPort + 5), 'Secret-1'),
      ('conn-1', 'Remote', 'https://remote.example', ''),
    ]);
    expect(state.activeLocalCore?.isMain, isTrue);
    expect(state.localCoreName(state.activeLocalCore!), '我的骰娘');
  });

  Widget page(AppState state, Widget home) =>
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
          home: Scaffold(body: home),
        ),
      );

  Future<void> settleReal(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the start page offers to start a closed core', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = newState();
    await tester.runAsync(() async {
      await host.setAutostart(mainCoreId, false);
      await state.initialize();
    });
    await tester.pumpWidget(page(state, const AuthGate(child: Text('panel'))));
    await settleReal(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(AuthGate)));
    expect(find.text(l10n.t('app_native.local_core.closed_title')), findsOneWidget);
    expect(find.text(l10n.t('common.retry')), findsNothing);
    await tester.tap(find.text(l10n.t('app_native.local_core.start')));
    await settleReal(tester);
    expect(cores.calls, ['start main']);
    expect(find.text('panel'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('permissions granted in the system settings show at once',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('zone.dice.dicenext/core');
    final messenger = tester.binding.defaultBinaryMessenger;
    var granted = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getCoreInfo') return null;
      return {
        'nativeAvailable': true,
        'coreRunning': true,
        'autostart': granted,
        'autostartDetectable': true,
      };
    });
    AndroidBridge.debugIsAndroid = true;
    addTearDown(() {
      AndroidBridge.debugIsAndroid = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    mainStartsWithApp();
    final state = newState();
    await tester.runAsync(state.initialize);
    await tester
        .pumpWidget(page(state, const SettingsPage(initialSection: 'android')));
    await settleReal(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    final on = find.text(l10n.t('app_native.ui.settings.s011'));
    expect(find.text(l10n.t('app_native.ui.settings.s012')), findsOneWidget);
    expect(on, findsNothing);

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    granted = true;
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settleReal(tester);
    expect(on, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a core of the App has no tray icon to name', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    mainStartsWithApp();
    final state = newState();
    await tester.runAsync(state.initialize);
    await tester.pumpWidget(page(
        state, const SingleChildScrollView(child: SystemBasicSettingsView())));
    await settleReal(tester);
    final l10n = AppLocalizations.of(
        tester.element(find.byType(SystemBasicSettingsView)));
    expect(find.text(l10n.t('settings.timezone_title')), findsOneWidget);
    expect(find.text(l10n.t('settings.tray_title')), findsNothing);
    // Only the App for Windows starts with the system.
    expect(find.text(l10n.t('settings.autostart')), findsNothing);

    // A core that runs by itself has both.
    cores.running['server'] = FakeCores.firstPort + 40;
    cores.signedIn.add('server');
    await tester.runAsync(
        () => state.setCoreUrl(url(FakeCores.firstPort + 40)));
    await settleReal(tester);
    expect(state.isConnectedToBundledCore, isFalse);
    expect(find.text(l10n.t('settings.tray_title')), findsOneWidget);
    expect(find.text(l10n.t('settings.autostart')), findsOneWidget);
  });

  testWidgets('the settings list, stop, rename and delete cores', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    mainStartsWithApp();
    final state = newState();
    await tester.runAsync(() async {
      await state.initialize();
      await state.startLocalCore(await state.createLocalCore('希亞'));
    });
    await tester.pumpWidget(
        page(state, const SettingsPage(initialSection: 'connection')));
    Future<void> settle() => settleReal(tester);

    await settle();
    final l10n = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
    final row = find.byKey(const Key('local-core-2'));
    expect(find.byKey(const Key('local-core-main')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('希亞')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text(l10n.t('core.status_running'))),
        findsOneWidget);

    // The version is left out where the name needs the room.
    final main = find.byKey(const Key('local-core-main'));
    final version = find.descendant(of: main, matching: find.textContaining('3.2.4'));
    expect(version, findsOneWidget);
    tester.view.physicalSize = const Size(400, 1400);
    await settle();
    expect(main, findsOneWidget);
    expect(version, findsNothing);
    tester.view.physicalSize = const Size(1200, 1400);
    await settle();

    // A running core is closed on its page.
    final start = find.byKey(const Key('local-core-start-2'));
    expect(start, findsNothing);
    await tester.tap(find.descendant(of: row, matching: find.text('希亞')));
    await settle();
    await tester.tap(find.text(l10n.t('app_native.local_core.stop')));
    await settle();
    expect(find.text(l10n.t('app_native.local_core.stop_title')), findsOneWidget);
    await tester.tap(find.text(l10n.t('app_native.local_core.stop')).last);
    await settle();
    expect(cores.running.keys, [mainCoreId]);
    expect(state.coreDisconnected, isFalse);
    expect(find.text(l10n.t('app_native.local_core.start')), findsOneWidget);
    expect(find.text(l10n.t('app_native.local_core.stop')), findsNothing);

    // The button in the row starts a closed one and does not also open the page.
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).last);
    await settle();
    expect(find.descendant(of: row, matching: find.text(l10n.t('core.status_stopped'))),
        findsOneWidget);
    await tester.tap(start);
    await settle();
    expect(cores.running.keys, containsAll([mainCoreId, '2']));
    expect(start, findsNothing);
    expect(find.byKey(const Key('local-core-autostart')), findsNothing);

    await tester.tap(find.descendant(of: row, matching: find.text('希亞')));
    await settle();
    await tester.tap(find.byKey(const Key('local-core-autostart')));
    await settle();
    expect(state.localCore('2')!.autostart, isFalse);

    await tester.tap(find.byKey(const Key('local-core-delete')));
    await settle();
    expect(find.textContaining(state.localCore('2')!.dataDir!), findsWidgets);
    await tester.tap(find.text(l10n.t('app_native.local_core.delete')).last);
    await settle();
    expect(state.localCore('2'), isNull);
    expect(row, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
