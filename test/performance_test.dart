import 'dart:convert';

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/api/generated/core_wire.g.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/performance_view.dart';
import 'package:dice_next_app/platform/performance_sampler.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> data(int first, List<int> timestamps) => {
  'os_id': 'linux',
  'os': 'Linux',
  'mem_total_mb': 4096,
  'swap_total_mb': 2048,
  'disk_total_mb': 8192,
  'history': {
    'first_ts': first,
    'resources': [
      for (final t in timestamps)
        {
          't': t,
          'proc_rss_mb': t == 100 ? 500 : 22,
          'proc_swap_mb': 0,
          'mem_used_mb': 1024,
          'swap_used_mb': 256,
          'net_rx_bps': 8192,
          'net_tx_bps': 0,
          'disk_used_mb': 6000,
          'disk_read_bps': 1572864,
          'disk_write_bps': 4096,
          'load_1': 1.9,
          'load_5': 1.2,
          'load_15': 1.05,
          'cpu_load': 18,
        },
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);

  test('process swap distinguishes missing, zero and fractional MiB', () {
    expect(readVmSwapMiB('Name:\tFlutter\nVmSwap:\t512 kB\nThreads:\t6\n'), .5);
    expect(readVmSwapMiB('VmSwap: 0 kB\n'), 0);
    expect(readVmSwapMiB('VmSwap: 123 MB\n'), isNull);
    expect(readVmSwapMiB('VmRSS: 123 kB\n'), isNull);
    expect(formatPerformanceValue(.5), '512 KiB');
    expect(formatPerformanceValue(0), '0 MiB');
    expect(formatPerformanceValue(null), '—');
    expect(formatPerformanceValue(-1, cpu: true), '—');
  });

  test('overview joins Swap by sample time and uses each capacity', () {
    final history = SystemHistory.fromJson({
      'samples': [
        [10, 1, 2],
        [15, 1, 2],
        [20, 1, 2],
        [25, 1, 2],
      ],
      'resources': [
        {'t': 15, 'swap_used_mb': 64, 'swap_total_mb': 256},
        {'t': 10, 'swap_used_mb': 64, 'swap_total_mb': 128},
        {'t': 20, 'swap_used_mb': 0, 'swap_total_mb': 0},
      ],
    });
    expect(history.samples.map((sample) => sample.swapLoad), [
      50,
      25,
      null,
      null,
    ]);
  });

  test('a remote clock, empty deltas, restarts and the retention window', () {
    final history = PerformanceHistory();
    void push(int first, List<int> times) =>
        history.update(PerformanceSnapshotWire.fromJson(data(first, times)));
    push(100, [100, 105, 110]);
    expect(history.chartSpan(60), 60);
    push(105, [110, 115]);
    expect(history.points.map((p) => p.t), [105, 110, 115]);
    push(105, []);
    expect(history.cursor, 115);
    push(118, [118]);
    expect(history.points.single.t, 118);
    push(10, [10, 15]);
    expect(history.cursor, 15);
    push(10, [3615]);
    expect(history.points.single.t, 3615);
    push(1, List.generate(800, (i) => i + 1));
    expect(history.points.length, 720);
    expect(history.chartSpan(60), 720);
    expect(history.chartSpan(10), 600);
    history.update(
      PerformanceSnapshotWire.fromJson({'os_id': 'macos', 'proc_mem_mb': 100}),
    );
    expect(history.legacy, isTrue);
    expect(history.cursor, 0);
    expect(history.points.single.procRssMb, isNull);
  });

  testWidgets('Android hides missing series and restores readings on polling', (
    tester,
  ) async {
    var count = 0;
    final api = CoreApiClient(
      baseUrl: 'https://remote.test',
      cookieJar: PersistentCookieJar(),
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/system/storage') return http.Response('', 404);
        count++;
        final timestamp = 95 + count * 5;
        final restart = count == 4;
        final snapshot = data(restart ? timestamp : 100, [timestamp])
          ..['os'] = 'Android 14'
          ..['os_id'] = 'android';
        if (count < 3 || restart) {
          final point =
              snapshot['history']['resources'].single as Map<String, num>;
          point.removeWhere(
            (key, _) =>
                (!restart && key.startsWith('load_')) || key.endsWith('_bps'),
          );
          point['disk_read_bps'] = -1;
          if (count == 2) point['net_tx_bps'] = 0;
        }
        return http.Response(
          jsonEncode({'code': 0, 'data': snapshot}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PerformanceView(api: api, bundled: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final notice = find.textContaining('此 Android 设备');
    expect(notice, findsOneWidget);
    expect(find.text('平均负载'), findsNothing);
    expect(find.text('硬盘 I/O'), findsNothing);
    expect(find.text('网络流量'), findsNothing);
    expect(find.text('硬盘占用'), findsOneWidget);
    expect(find.text('核心交换空间'), findsOneWidget);
    await tester.pump(performanceInterval);
    await tester.pumpAndSettle();
    expect(find.text('网络流量'), findsOneWidget);
    expect(find.text('0 B/s'), findsOneWidget);
    expect(find.text('接收'), findsNothing);
    expect(find.text('发送'), findsOneWidget);
    await tester.pump(performanceInterval);
    await tester.pumpAndSettle();
    expect(find.text('平均负载'), findsOneWidget);
    expect(find.text('硬盘 I/O'), findsOneWidget);
    expect(find.text('接收'), findsOneWidget);
    expect(notice, findsNothing);
    // After a restart, the first sample alone cannot establish rates.
    await tester.pump(performanceInterval);
    await tester.pumpAndSettle();
    expect(find.text('硬盘 I/O'), findsNothing);
    expect(find.text('网络流量'), findsNothing);
    expect(find.text('平均负载'), findsOneWidget);
    expect(notice, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'narrow screen keeps the full hour, local readings and remote retries separate',
    (tester) async {
      final requests = <Uri>[];
      final storageRequests = <Uri>[];
      final api = CoreApiClient(
        baseUrl: 'https://remote.test',
        cookieJar: PersistentCookieJar(),
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/system/storage') {
            storageRequests.add(request.url);
            return http.Response(jsonEncode({
              'code': 0,
              'data': {'scan_id': 'test', 'core_bytes': 2048, 'data_bytes': 4096, 'categories': []},
            }), 200);
          }
          requests.add(request.url);
          if (requests.length == 2) return http.Response('offline', 503);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': requests.length == 1
                  ? data(100, [100, 1000])
                  : data(1010, [1010]),
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      AppMemorySampler.instance.history.add(
        PerformancePointWire.fromJson({'t': 3000, 'proc_rss_mb': 76}),
      );
      Future<void> showPage() => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 300,
                child: PerformanceView(
                  key: ValueKey(api.baseUrl),
                  api: api,
                  bundled: false,
                ),
              ),
            ),
          ),
        ),
      );
      await showPage();
      await tester.pumpAndSettle();
      expect(requests.single.queryParameters, {
        'performance': '1',
        'since': '0',
      });
      expect(find.text('本机 App'), findsOneWidget);
      expect(find.text('核心程序'), findsOneWidget);
      expect(find.text('数据文件'), findsOneWidget);
      expect(find.text('2.0 KB'), findsOneWidget);
      expect(find.text('4.0 KB'), findsOneWidget);
      expect(find.text('核心常驻内存'), findsOneWidget);
      expect(find.text('核心交换空间'), findsOneWidget);
      expect(find.text('硬盘占用'), findsOneWidget);
      expect(find.text('硬盘 I/O'), findsOneWidget);
      expect(find.text('1.5 MiB/s'), findsOneWidget);
      expect(find.text('网络流量'), findsOneWidget);
      expect(find.text('8 KiB/s'), findsOneWidget);
      expect(find.text('0 B/s'), findsOneWidget);
      expect(find.text('平均负载'), findsOneWidget);
      expect(find.text('1.05'), findsOneWidget);
      final order = [
        for (final label in [
          '平均负载',
          'CPU 使用率',
          '系统物理内存',
          '系统交换空间',
          '硬盘占用',
          '硬盘 I/O',
          '网络流量',
          '核心常驻内存',
          'App 常驻内存',
        ])
          tester.getTopLeft(find.text(label)).dy,
      ];
      expect(order, orderedEquals([...order]..sort()));
      final swap = find.text('系统交换空间');
      final ramOpacity = find
          .ancestor(of: find.text('系统物理内存'), matching: find.byType(Opacity))
          .first;
      await tester.ensureVisible(swap);
      await tester.pumpAndSettle();
      await tester.tap(swap);
      await tester.pumpAndSettle();
      expect(tester.widget<Opacity>(ramOpacity).opacity, .5);
      expect(tester.takeException(), isNull);
      await tester.tap(swap);
      await tester.pumpAndSettle();
      expect(tester.widget<Opacity>(ramOpacity).opacity, 1.0);
      expect(find.textContaining('remote.test'), findsOneWidget);
      expect(find.text('76 MiB', findRichText: true), findsOneWidget);
      expect(find.text('峰值 500 MiB'), findsOneWidget);
      for (final minutes in [10, 30, 60]) {
        expect(find.text('$minutes 分钟'), findsNothing);
      }
      await tester.ensureVisible(find.text('刷新'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['since'], '1000');
      expect(find.textContaining('自动重试'), findsOneWidget);
      expect(find.text('76 MiB', findRichText: true), findsOneWidget);
      expect(find.text('峰值 500 MiB'), findsOneWidget);
      await tester.pump(performanceInterval);
      await tester.pumpAndSettle();
      expect(find.textContaining('自动重试'), findsNothing);
      api.setBaseUrl('https://another.test');
      await showPage();
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['since'], '0');
      expect(find.textContaining('remote.test'), findsNothing);
      expect(find.textContaining('another.test'), findsOneWidget);
      expect(find.text('76 MiB', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(performanceInterval);
      expect(requests.length, 4);
      // Initial load, explicit refresh, then the new host. Timer ticks never rescan.
      expect(storageRequests.map((u) => u.host), ['remote.test', 'remote.test', 'another.test']);
    },
  );
}
