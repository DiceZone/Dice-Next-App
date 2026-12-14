import 'dart:ui' show Locale;

import 'package:dice_next_app/api/api_models.dart';
import 'package:dice_next_app/api/generated/core_wire.g.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/platform/performance_sampler.dart';
import 'package:dice_next_app/utils/hardware_fields.dart';
import 'package:dice_next_app/utils/performance_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);

  test('self-contained report uses separate clocks, omits missing columns and escapes hardware', () async {
    final l10n = await AppLocalizations.delegate.load(
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    );
    final host = SystemInfo.fromJson({
      'os': 'Android 14',
      'os_id': 'android',
      'cpu_model': '<script>alert(1)</script> & CPU',
      'cpu_cores': 8,
      'mem_total_mb': 8192,
      'mem_used_mb': 512,
      'disks': [
        {
          'mount': '/data/private/name',
          'label': 'personal',
          'fs': 'ext4',
          'total_gb': 64,
          'used_gb': 12,
        },
      ],
    });
    final report = buildPerformanceReport(
      tr: l10n.t,
      language: l10n.languageCode,
      created: DateTime.utc(2026, 12, 14),
      appVersion: '1.0.9',
      coreVersion: 'v3.0.7',
      bundled: false,
      offline: true,
      core: [
        for (final (time, cpu) in [(100, 0), (105, null), (110, 20)])
          PerformancePointWire.fromJson({
            't': time,
            'cpu_load': cpu,
            'disk_read_bps': -1,
            'net_tx_bps': 0,
          }),
      ],
      app: [
        PerformancePointWire.fromJson({'t': 5400, 'proc_rss_mb': 23}),
      ],
      hardware: hostHardware(host, l10n.t, forExport: true),
    );
    expect(report, contains('性能自检报告'));
    expect(report, contains('1970-01-01 00:01:40 – 1970-01-01 00:01:50 UTC'));
    expect(report, contains('1970-01-01 01:30:00'));
    expect(report, contains('<td>0</td><td>20</td><td>10</td><td>20</td>'));
    expect(report, contains('网络流量'));
    expect(report, contains('最后一次收到'));
    expect(report, contains('App 常驻内存'));
    expect(report, contains('&lt;script&gt;'));
    expect(report, contains('ext4'));
    expect(report, contains('<details>'));
    for (final absent in [
      '硬盘 I/O',
      '平均负载',
      'private/name',
      'personal',
      '<script>',
      'src=',
      'href=',
    ]) {
      expect(report, isNot(contains(absent)));
    }
  });

  test(
    'all 720 retained samples and their peaks are present in every language',
    () async {
      final history = PerformanceHistory();
      for (var i = 0; i <= 720; i++) {
        history.add(
          PerformancePointWire.fromJson({
            't': 100 + i * 5,
            'proc_rss_mb': i == 0 ? 99999 : i,
          }),
        );
      }
      for (final lang in supportedAppLanguages) {
        final l10n = await AppLocalizations.delegate.load(lang.locale);
        final report = buildPerformanceReport(
          tr: l10n.t,
          language: lang.code,
          created: DateTime.utc(2026),
          appVersion: '1.0.9',
          coreVersion: null,
          bundled: true,
          offline: false,
          core: history.visible(3600),
          app: const [],
          hardware: const [],
        );
        expect(report, isNot(contains('app_native.')));
        expect(report, isNot(contains('99999')));
        expect(
          report,
          contains('<td>1</td><td>720</td><td>360.5</td><td>720</td>'),
        );
        expect(RegExp('<tr><td>').allMatches(report), hasLength(720));
        expect(report, contains(l10n.t('app_native.report.empty')));
      }
    },
  );
}
