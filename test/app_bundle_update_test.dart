import 'dart:io';

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/update/app_updater.dart';
import 'package:dice_next_app/update/release_feed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Feed extends ReleaseFeed {
  _Feed(this.version, this.build, {this.includeAssets = true});

  final String version;
  final int? build;
  final bool includeAssets;
  ReleaseSource? requested;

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
