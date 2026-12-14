import 'dart:convert';
import 'dart:math' as math;

import '../api/generated/core_wire.g.dart';
import 'hardware_fields.dart';
import 'performance_format.dart';

typedef _Point = PerformancePointWire;
typedef _Read = double? Function(_Point);

String _escape(Object? value) => const HtmlEscape().convert(value.toString());
String _stamp(int seconds) => DateTime.fromMillisecondsSinceEpoch(
  seconds * 1000,
  isUtc: true,
).toIso8601String().substring(0, 19).replaceFirst('T', ' ');

String _number(double? value) {
  if (value == null || !hasReading(value)) return '—';
  if (value == 0) return '0';
  if (value < .001) return value.toStringAsPrecision(3);
  return value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

// Draw real sampling times. Never draw through an unavailable reading.
String _trend(List<_Point> rows, _Read read, double min, double max) {
  final start = rows.first.t!;
  final span = math.max(1, rows.last.t! - start);
  final path = StringBuffer();
  int? last;
  for (final row in rows) {
    final value = read(row);
    if (value == null || !hasReading(value)) {
      last = null;
      continue;
    }
    final t = row.t!;
    final x = 2 + (t - start) * 156 / span;
    final y = max == min ? 17.0 : 31 - (value - min) * 28 / (max - min);
    final move = last == null || t - last > 12;
    path.write(
      '${move ? 'M' : 'L'}${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)}',
    );
    if (move) path.write('h0');
    last = t;
  }
  return '<svg viewBox="0 0 160 34" aria-hidden="true"><path d="$path"/></svg>';
}

/// A single offline document. All text from the host or device is escaped.
String buildPerformanceReport({
  required String Function(String) tr,
  required String language,
  required DateTime created,
  required String appVersion,
  required String? coreVersion,
  required bool bundled,
  required bool offline,
  required List<PerformancePointWire> core,
  required List<PerformancePointWire> app,
  required List<HardwareSection> hardware,
}) {
  String label(String key) => _escape(tr('app_native.report.$key'));
  String metric(String key) => tr('performance.$key');
  final title = label('title');
  final out = StringBuffer('''<!doctype html>
<html lang="${_escape(language)}"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline'">
<title>Dice!Next · $title</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f3f5fa;color:#20273b;font:14px/1.55 system-ui,sans-serif}
main{max-width:1140px;margin:auto;padding:clamp(14px,4vw,40px)}header{border-top:4px solid #605bd8;padding:18px 0}
h1,h2,h3,p{margin:0 0 8px}h1{font-size:26px}h2{font-size:19px}h3{font-size:15px}p,dt{color:#57627a}
section,article{background:white;border:1px solid #dde2ee;border-radius:14px;padding:18px;margin-bottom:16px;min-width:0}
.scroll{overflow:auto}table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums;white-space:nowrap}
td,th{padding:7px 10px;text-align:right;border-bottom:1px solid #e9ecf5}
th{font-weight:600;color:#50597a}th:first-child,td:first-child{text-align:left}
svg{width:160px;height:34px;display:block}path{stroke:#5a56cf;stroke-width:2;stroke-linecap:round;fill:none}
summary{cursor:pointer;color:#4943b9;font-weight:600;padding-top:14px}details .scroll{max-height:60vh}
thead th{position:sticky;top:0;background:#f5f6fc}tbody tr:hover{background:#f6f7fc}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(290px,100%),1fr));gap:12px}
dl{display:grid;grid-template-columns:auto 1fr;gap:6px 14px}dd{text-align:right;margin:0;overflow-wrap:anywhere}
@media print{body{background:white}main{padding:0}details{display:none}article,tr{break-inside:avoid}svg{width:110px}table{font-size:10px}td,th{padding:4px}}
</style><main><header><h1>Dice!Next · $title</h1>
<p>${label('generated')} ${_stamp(created.millisecondsSinceEpoch ~/ 1000)} UTC · App v${_escape(appVersion)}${coreVersion == null ? '' : ' · ${_escape(tr('performance.core'))} ${_escape(coreVersion)}'}</p>
<p>${label('window')}</p></header>''');

  void writeSeries(String name, List<_Point> rows, Map<String, _Read> columns) {
    columns.removeWhere((_, read) => !rows.any((row) => hasReading(read(row))));
    out.write('<section><h2>${_escape(name)}</h2>');
    if (columns.isEmpty) {
      out.write('<p>${label('empty')}</p></section>');
      return;
    }
    out.write(
      '<p>${_stamp(rows.first.t!)} – ${_stamp(rows.last.t!)} UTC · ${label('samples')} ${rows.length}</p>',
    );
    out.write('<div class="scroll"><table><thead><tr>');
    for (final key in [
      'metric',
      'trend',
      'first',
      'last',
      'average',
      'peak',
      'peakTime',
    ]) {
      out.write('<th>${label(key)}</th>');
    }
    out.write('</tr></thead><tbody>');
    for (final entry in columns.entries) {
      final read = entry.value;
      final valid = rows.where((p) => hasReading(read(p))).toList();
      final peak = valid.reduce((a, b) => read(a)! >= read(b)! ? a : b);
      final values = valid.map((p) => read(p)!);
      final low = values.reduce(math.min);
      final average = values.reduce((a, b) => a + b) / valid.length;
      out.write(
        '<tr><th>${_escape(entry.key)}</th><td>${_trend(rows, read, low, read(peak)!)}</td>',
      );
      for (final value in [
        read(rows.first),
        read(rows.last),
        average,
        read(peak),
      ]) {
        out.write('<td>${_number(value)}</td>');
      }
      out.write('<td>${_stamp(peak.t!).substring(11)}</td></tr>');
    }
    out.write(
      '</tbody></table></div><details><summary>${label('details')}</summary>',
    );
    out.write('<div class="scroll"><table><thead><tr><th>UTC</th>');
    for (final key in columns.keys) {
      out.write('<th>${_escape(key)}</th>');
    }
    out.write('</tr></thead><tbody>');
    for (final row in rows) {
      out.write('<tr><td>${_stamp(row.t!)}</td>');
      for (final read in columns.values) {
        out.write('<td>${_number(read(row))}</td>');
      }
      out.write('</tr>');
    }
    out.write('</tbody></table></div></details></section>');
  }

  if (offline) out.write('<p>${label('cached')}</p>');
  writeSeries(
    tr(
      bundled
          ? 'app_native.performance.local'
          : 'app_native.performance.remote',
    ),
    core,
    {
      '${metric('load')} · 1 ${metric('min')}': (p) => p.load1,
      '${metric('load')} · 5 ${metric('min')}': (p) => p.load5,
      '${metric('load')} · 15 ${metric('min')}': (p) => p.load15,
      '${metric('cpu')} (%)': (p) => p.cpuLoad,
      '${metric('ram')} (MiB)': (p) => p.memUsedMb,
      '${metric('swap')} (MiB)': (p) => p.swapUsedMb,
      '${metric('disk')} (MiB)': (p) => p.diskUsedMb,
      '${metric('io')} · ${metric('read')} (B/s)': (p) => p.diskReadBps,
      '${metric('io')} · ${metric('write')} (B/s)': (p) => p.diskWriteBps,
      '${metric('network')} · ${metric('rx')} (B/s)': (p) => p.netRxBps,
      '${metric('network')} · ${metric('tx')} (B/s)': (p) => p.netTxBps,
      '${metric('core_rss')} (MiB)': (p) => p.procRssMb,
      '${metric('core_swap')} (MiB)': (p) => p.procSwapMb,
      '${metric('core_compressed')} (MiB)': (p) => p.procCompressedMb,
    },
  );
  writeSeries(tr('app_native.performance.client'), app, {
    '${tr('app_native.performance.rss')} (MiB)': (p) => p.procRssMb,
    '${tr('app_native.performance.swap')} (MiB)': (p) => p.procSwapMb,
    '${tr('app_native.performance.compressed')} (MiB)': (p) =>
        p.procCompressedMb,
  });
  out.write(
    '<h2>${_escape(tr('app_native.hardware.title'))}</h2><div class="grid">',
  );
  for (final (title, fields) in hardware) {
    if (fields.isEmpty) continue;
    out.write('<article><h3>${_escape(title)}</h3><dl>');
    for (final field in fields.entries) {
      out.write(
        '<dt>${_escape(field.key)}</dt><dd>${_escape(field.value)}</dd>',
      );
    }
    out.write('</dl></article>');
  }
  out.write('</div></main></html>');
  return out.toString();
}
