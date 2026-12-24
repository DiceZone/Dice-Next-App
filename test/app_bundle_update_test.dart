import 'dart:io';

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/update/app_update_section.dart';
import 'package:dice_next_app/update/app_updater.dart';
import 'package:dice_next_app/update/release_feed.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Feed extends ReleaseFeed {
  _Feed(this.version, this.build, {this.includeAssets = true});

  final String version;
  final int? build;
  final bool includeAssets;
  ReleaseSource? requested;

  @override
  Future<void> download(
    ReleaseAsset asset,
    File target, {
    void Function(int, int)? onProgress,
    void Function(String)? onSource,
    bool Function()? cancelled,
    String sourceMode = 'auto',
    String customMirror = '',
  }) async {
    throw ReleaseFeedException(
      'HTTP 503',
      browserUrl: Uri.parse(
        'https://dl.dice.zone/https://github.com/DiceZone/Dice-Next-App/releases/download/v$version/${asset.name}',
      ),
    );
  }

  @override
  Future<ReleaseInfo> latest(
    ReleaseSource source, {
    String sourceMode = 'auto',
    String customMirror = '',
  }) async {
    requested = source;
    return ReleaseInfo(
      version: version,
      tag: 'v$version',
      build: build,
      pageUrl: '',
      assets: [
        if (includeAssets)
          for (final arch in ['arm64', 'amd64', 'armv7'])
            ReleaseAsset(
              os: Platform.operatingSystem,
              arch: arch,
              name: 'DiceNext-App-$version-$arch',
              size: 76532497,
              sha256: 'a' * 64,
              url: '',
            ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);
  const mac = AppInstallTarget(
    kind: AppInstallKind.macBundle,
    coreInside: true,
  );
  const android = AppInstallTarget(kind: AppInstallKind.androidWithCore);
  const standalone = AppInstallTarget(kind: AppInstallKind.androidApk);
  const local = VersionInfo(version: '3.0.5', build: 0);
  final updater = AppUpdater.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    updater.resetForTesting();
    updater.debugTarget = mac;
    updater.bundledCoreVersion = () => local;
  });
  tearDown(updater.resetForTesting);

  testWidgets(
    'Android bundle shows status on the core and only labels a matching APK as staged',
    (tester) async {
      final jar = PersistentCookieJar();
      final state = AppState(
        cookieJar: jar,
        api: CoreApiClient(baseUrl: 'http://127.0.0.1:18089', cookieJar: jar),
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      addTearDown(state.dispose);
      void setLocal(String version) => state.debugSetBundledCore(
        url: 'http://127.0.0.1:18089',
        version: VersionInfo(version: version, build: 0, prerelease: false),
        running: true,
      );
      setLocal('3.0.7');
      updater.debugTarget = android;
      updater.bundledCoreVersion = () => state.bundledCoreVersion;
      updater.debugFeed = _Feed('3.0.8', 0);
      await updater.check();
      updater.debugStagedAndroidPackage = const StagedAppPackage(
        name: 'previous.apk',
        path: 'previous.apk',
        size: 1024,
        tag: 'v3.0.7',
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: AppUpdateSection()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AppUpdateSection)),
      );
      Finder coreStatus(String key) => find.descendant(
        of: find.widgetWithText(
          StudioGroupedRow,
          l10n.t('app_native.app_update.bundled_core_version'),
        ),
        matching: find.text(l10n.t('app_native.app_update.$key')),
      );
      final pending = find.text(l10n.t('about.phase_staged'));
      expect(coreStatus('available'), findsOneWidget);
      expect(pending, findsNothing);
      expect(find.text('previous.apk'), findsNothing);
      final apk = updater.asset!;
      updater.debugStagedAndroidPackage = StagedAppPackage(
        name: apk.name,
        path: apk.name,
        size: apk.size,
        tag: 'v3.0.8',
      );
      await tester.pumpAndSettle();
      expect(pending, findsOneWidget);
      setLocal('3.0.8');
      await updater.check();
      await tester.pumpAndSettle();
      expect(coreStatus('up_to_date'), findsOneWidget);
      expect(pending, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'download failure opens the package in the external browser and clears on retry',
    (tester) async {
      updater.debugTarget = const AppInstallTarget(
        kind: AppInstallKind.windowsLauncher,
        path: 'fake.exe',
      );
      updater.debugFeed = _Feed('2.0.0', null);
      await updater.check();
      expect(updater.browserDownloadUrl, isNull);
      await updater.install();
      expect(updater.phase, AppUpdatePhase.error);
      final url = updater.browserDownloadUrl!;
      final calls = <MethodCall>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: BrowserDownloadRow(url: url)),
        ),
      );
      expect(calls, isEmpty);
      await tester.tap(find.text('在浏览器中下载'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments['url'], url.toString());
      expect(calls.single.arguments['useWebView'], isFalse);
      await updater.check();
      expect(updater.browserDownloadUrl, isNull);
    },
  );

  for (final target in [mac, android]) {
    test('${target.kind} offers 3.0.7(0) over 3.0.5(0)', () async {
      final feed = _Feed('3.0.7', 0);
      updater.debugTarget = target;
      updater.debugFeed = feed;
      await updater.check();
      expect(feed.requested, ReleaseSource.coreBundle);
      expect(updater.phase, AppUpdatePhase.available);
      expect(updater.asset?.size, 76532497);
    });
  }

  test('no downgrade even if an older release has a larger build', () async {
    updater.debugFeed = _Feed('3.0.4', 999);
    await updater.check();
    expect(updater.phase, AppUpdatePhase.upToDate);
    updater.debugFeed = _Feed('3.0.5', 0);
    await updater.check();
    expect(updater.phase, AppUpdatePhase.upToDate);
  });

  test('staged APK cleanup compares core versions before builds', () {
    const beta = VersionInfo(version: '3.0.0', build: 999);
    expect(android.comparePackage('3.0.1', 0, beta), greaterThan(0));
    expect(android.comparePackage('v3.0.5', 0, local), 0);
    expect(android.comparePackage('3.0.4', 999, local), lessThan(0));
    expect(android.comparePackage('3.0.5', 1, local), greaterThan(0));
    expect(android.comparePackage('3.0.0', 998, beta), lessThan(0));
    expect(
      android.comparePackage(
        '3.10.1',
        0,
        const VersionInfo(version: '3.9.9', build: 50),
      ),
      greaterThan(0),
    );
    expect(android.comparePackage('', 0, local), isNull);
    expect(android.comparePackage('3.0.5', null, local), isNull);
    expect(android.comparePackage('3.0.5', 0, null), isNull);
    expect(standalone.comparePackage(appVersion, null, local), 0);
  });

  test('refreshes missing local version, never assumes a remote one', () async {
    updater.debugFeed = _Feed('3.0.7', 0);
    updater.bundledCoreVersion = () => null;
    await updater.check();
    expect(updater.bundledCoreVersionMissing, isTrue);
    expect(updater.phase, AppUpdatePhase.idle);
    updater.refreshBundledCoreVersion = () async {
      updater.bundledCoreVersion = () => const VersionInfo(version: '3.0.6');
    };
    await updater.check();
    expect(updater.bundledCoreVersionMissing, isFalse);
    expect(updater.updateAvailable, isTrue);
  });

  test('missing asset does not claim the bundle is current', () async {
    updater.debugFeed = _Feed('3.0.8', 0, includeAssets: false);
    await updater.check();
    expect(updater.phase, AppUpdatePhase.error);
    expect(updater.updateAvailable, isFalse);
  });

  test(
    'standalone updates still use the client version and app feed',
    () async {
      final feed = _Feed('2.0.0', null);
      updater.debugTarget = standalone;
      updater.debugFeed = feed;
      await updater.check();
      expect(feed.requested, ReleaseSource.app);
      expect(updater.updateAvailable, isTrue);
    },
  );
}
