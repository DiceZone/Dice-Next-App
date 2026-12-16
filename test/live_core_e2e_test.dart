import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';

/// Live integration test against a real running Dice!Next C++ core.
///
/// Opt-in via:
///   flutter test --dart-define=LIVE_CORE_URL=http://127.0.0.1:18088 test/live_core_e2e_test.dart
void main() {
  const liveUrl = String.fromEnvironment('LIVE_CORE_URL');
  const testPassword = String.fromEnvironment(
    'LIVE_CORE_PASSWORD',
    defaultValue: 'Dice!Next2026',
  );

  test(
    'Live Dice!Next Core E2E: auth -> cookie persistence -> .r 1d6 -> P0 APIs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final jar = PersistentCookieJar(prefs: prefs);
      final api = CoreApiClient(baseUrl: liveUrl, cookieJar: jar);
      addTearDown(api.dispose);

      // 1. Auth status
      final status = await api.fetchAuthStatus();
      if (status.needSetup) {
        final setup = await api.setupPassword(
          password: testPassword,
          trustDevice: true,
        );
        expect(setup.ok, isTrue, reason: 'setup failed: ${setup.errorMessage}');
      } else if (status.required && !status.authed) {
        final login = await api.login(
          password: testPassword,
          trustDevice: true,
        );
        expect(login.ok, isTrue, reason: 'login failed: ${login.errorMessage}');
      }

      // 2. Verify session cookie persists across a brand-new CookieJar + CoreApiClient
      final jar2 = PersistentCookieJar();
      await jar2.load(prefs);
      final api2 = CoreApiClient(baseUrl: liveUrl, cookieJar: jar2);
      addTearDown(api2.dispose);

      final verifiedStatus = await api2.fetchAuthStatus();
      expect(verifiedStatus.authed, isTrue);

      // 3. Send real dice roll `.r 1d6` to Playground (/api/test/message)
      final roll = await api2.sendPlaygroundMessage(
        text: '.r 1d6',
        platform: 'onebot_v11',
        messageType: 'group',
        nickname: 'FlutterE2E',
        locale: 'zh-Hans',
      );
      expect(roll.error, isNull);
      expect(roll.matched, isTrue);
      expect(roll.reply, isNotEmpty);

      // 4. Verify Dashboard, SysInfo, Adapters, ServerConfig, Status
      final stats = await api2.fetchDashboardStats();
      expect(stats.uptimeSeconds, greaterThanOrEqualTo(0));

      final sys = await api2.fetchSystemInfo();
      expect(sys.os, isNotEmpty);

      final adapters = await api2.fetchAdapters();
      expect(adapters, isA<List>());

      final cfg = await api2.fetchServerConfig();
      expect(cfg.port, inInclusiveRange(1, 65535));

      final ver = await api2.fetchSystemStatus();
      expect(ver.version, isNotEmpty);
      if ((ver.apiLevel ?? 0) >= 5) {
        final storage = await api2.scanStorage();
        expect(storage, isNotNull);
        expect(storage!.scanId, isNotEmpty);
        expect(storage.categories, isNotEmpty);
        expect(
          storage.categories!.fold<int>(0, (sum, item) => sum + item.bytes!),
          storage.dataBytes,
        );
      }
      if ((ver.apiLevel ?? 0) >= 3) {
        final overview = await api2.fetchSystemInfo(includeResources: true);
        expect(overview.performance?.procRssMb, greaterThan(0));
        expect(overview.history?.samples, isNotEmpty);
        final performance = await api2.fetchPerformance();
        expect(performance.osId, isNotEmpty);
        final points = performance.history!.resources!;
        expect(points, isNotEmpty);
        expect(points.length, lessThanOrEqualTo(720));
        expect(points.first.t, performance.history!.firstTs);
        final cursor = points.last.t!;
        final delta = await api2.fetchPerformance(since: cursor);
        expect(delta.history!.resources!.every((p) => p.t! > cursor), isTrue);
      }
    },
    skip: liveUrl.isEmpty
        ? 'Set --dart-define=LIVE_CORE_URL=http://127.0.0.1:18088 to run live core E2E'
        : false,
  );
}
