import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../api/generated/core_wire.g.dart';
import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../platform/desktop_windows.dart';
import '../platform/device_hardware.dart';
import '../platform/performance_sampler.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/core_time.dart';
import '../update/app_updater.dart' show appVersion;
import '../utils/hardware_fields.dart';
import '../utils/local_file_io.dart';
import '../utils/performance_format.dart';
import '../utils/performance_report.dart';
import '../widgets/v2_ui.dart';
import 'hardware_view.dart';
import 'storage_view.dart';

export '../utils/performance_format.dart' show formatPerformanceValue;

class PerformanceView extends StatefulWidget {
  const PerformanceView({super.key, required this.api, required this.bundled});

  final CoreApiClient api;
  final bool bundled;

  @override
  State<PerformanceView> createState() => _PerformanceViewState();
}

class _PerformanceViewState extends State<PerformanceView> {
  final _core = PerformanceHistory();
  final _app = AppMemorySampler.instance;
  late final Timer _timer;
  bool _loading = false;
  bool _failed = false;
  bool _saving = false;
  int _storageRefresh = 0;
  SystemInfo? _hardware;
  static const _minutes = 60;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(performanceInterval, (_) => _fetch());
    unawaited(_fetch());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (_loading) return;
    _loading = true;
    try {
      final data = await widget.api.fetchPerformanceWithHardware(
        since: _core.cursor,
      );
      if (!mounted) return;
      _hardware = data.hardware;
      _core.update(data.snapshot);
      _failed = false;
    } catch (_) {
      _failed = true;
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _saveReport() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final device = await readDeviceHardware();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final view = View.of(context);
      final generated = DateTime.now().toUtc();
      final report = buildPerformanceReport(
        tr: l10n.t,
        language: l10n.languageCode,
        created: generated,
        appVersion: appVersion,
        coreVersion: context.read<AppState?>()?.coreVersion?.formatted(),
        bundled: widget.bundled,
        offline: _failed,
        core: _core.visible(_minutes * 60),
        app: _app.history.visible(_minutes * 60),
        hardware: [
          if (_hardware case final host?)
            ...hostHardware(host, l10n.t, forExport: true),
          ...localHardware(device, view.display, l10n.t),
        ],
      );
      final stamp = generated
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(':', '-');
      final name = 'DiceNext-performance-${stamp}Z.html';
      final bytes = utf8.encode(report);
      if (AndroidBridge.isAndroid) {
        final saved = await AndroidBridge.saveDocument(name, bytes);
        if (saved && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.t('app_native.report.saved'))),
          );
        }
      } else {
        final windows = Platform.isMacOS
            ? context.read<DesktopWindows?>()
            : null;
        await saveDownloadedBytes(
          context,
          filename: name,
          bytes: bytes,
          choosePath: windows == null
              ? null
              : (name) => windows.chooseSavePath(name, view.viewId),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('app_native.report.failed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTokens.of(context);
    final info = _core.snapshot;
    final host = Uri.tryParse(widget.api.baseUrl)?.host ?? '';
    final source = context.tr(
      widget.bundled
          ? 'app_native.performance.local'
          : 'app_native.performance.remote',
    );
    final muted = TextStyle(
      color: colors.mutedForeground,
      fontSize: 12,
      height: 1.5,
    );

    final span = _core.chartSpan(_minutes);
    String label(String key) => context.tr('performance.$key');
    final lines = _core.visible(span);
    final stamp = _core.latest?.t;
    final disk = info?.diskTotalMb;
    final nav = StudioSettingsNavScope.maybeOf(context);
    var hidden = false;
    Widget? row({
      required IconData icon,
      required List<_Metric> metrics,
      String? title,
      bool local = false,
    }) {
      final rows = local ? _app.history.visible(_minutes * 60) : lines;
      final android = local ? Platform.isAndroid : info?.osId == 'android';
      // Keep the chart through gaps as long as the selected range has data.
      final visible = android
          ? metrics
                .where((m) => rows.any((p) => hasReading(m.read(p))))
                .toList()
          : metrics;
      // A rate needs two samples, even when the counters are readable.
      final warmingUp = rows.length < 2 && metrics.first.unit == _Unit.rate;
      if (android &&
          !local &&
          !warmingUp &&
          rows.isNotEmpty &&
          visible.length < metrics.length) {
        hidden = true;
      }
      if (visible.isEmpty) return null;
      return _MetricRow(
        key: ValueKey((icon, visible.map((m) => m.label).join('|'))),
        icon: icon,
        title: title,
        metrics: visible,
        rows: rows,
        span: local ? _app.history.chartSpan(_minutes) : span,
      );
    }

    Widget? group(List<Widget?> rows) {
      final children = rows.nonNulls.toList();
      if (children.isEmpty) return null;
      return Container(
        margin: const EdgeInsets.only(top: 10),
        decoration: BoxDecoration(
          color: colors.cardGrouped,
          borderRadius: BorderRadius.circular(colors.r(12)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }

    Widget heading(String text, int? time, int window) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      children: [
        Text(text, style: muted),
        if (time != null)
          Text('${_clock(time - window)} – ${_clock(time)}', style: muted),
      ],
    );

    final system = [
      if (info != null) ...[
        ?group([
          row(
            icon: LucideIcons.gauge,
            title: label('load'),
            metrics: [
              _Metric('1 ${label('min')}', (p) => p.load1, unit: _Unit.load),
              _Metric('5 ${label('min')}', (p) => p.load5, unit: _Unit.load),
              _Metric('15 ${label('min')}', (p) => p.load15, unit: _Unit.load),
            ],
          ),
        ]),
        ?group([
          row(
            icon: LucideIcons.cpu,
            metrics: [
              _Metric(label('cpu'), (p) => p.cpuLoad, unit: _Unit.percent),
            ],
          ),
        ]),
        ?group([
          row(
            icon: LucideIcons.memoryStick,
            metrics: [
              _Metric(label('ram'), (p) => p.memUsedMb, total: info.memTotalMb),
              _Metric(
                label('swap'),
                (p) => p.swapUsedMb,
                total: info.swapTotalMb,
              ),
            ],
          ),
        ]),
        ?group([
          row(
            icon: LucideIcons.hardDrive,
            metrics: [_Metric(label('disk'), (p) => p.diskUsedMb, total: disk)],
          ),
          row(
            icon: LucideIcons.arrowLeftRight,
            title: label('io'),
            metrics: [
              _Metric(label('read'), (p) => p.diskReadBps, unit: _Unit.rate),
              _Metric(label('write'), (p) => p.diskWriteBps, unit: _Unit.rate),
            ],
          ),
        ]),
        ?group([
          row(
            icon: LucideIcons.network,
            title: label('network'),
            metrics: [
              _Metric(label('rx'), (p) => p.netRxBps, unit: _Unit.rate),
              _Metric(label('tx'), (p) => p.netTxBps, unit: _Unit.rate),
            ],
          ),
        ]),
      ],
    ];
    final core = info == null
        ? null
        : group([
            row(
              icon: LucideIcons.box,
              metrics: [
                _Metric(label('core_rss'), (p) => p.procRssMb),
                _Metric(label('core_swap'), (p) => p.procSwapMb),
                if (info.osId == 'macos')
                  _Metric(label('core_compressed'), (p) => p.procCompressedMb),
              ],
            ),
          ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_failed || _core.legacy)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              context.tr(
                _failed
                    ? 'app_native.performance.offline'
                    : 'performance.legacy',
              ),
              style: _failed
                  ? muted.copyWith(color: colors.destructive)
                  : muted,
            ),
          ),
        if (info != null) ...[
          if (hidden)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(label('android_unavailable'), style: muted),
            ),
          if (system.isNotEmpty)
            heading(
              [
                label('system'),
                if (!widget.bundled && host.isNotEmpty) host,
                if ((info.os ?? '').isNotEmpty) info.os,
              ].join(' · '),
              stamp,
              span,
            ),
          ...system,
          if (core != null) ...[
            const SizedBox(height: 16),
            heading(source, stamp, span),
            core,
          ],
        ] else if (!_failed)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: StudioProgressBar(),
          ),
        ListenableBuilder(
          listenable: _app,
          builder: (_, _) {
            final app = group([
              row(
                icon: LucideIcons.monitor,
                local: true,
                metrics: [
                  _Metric(
                    context.tr('app_native.performance.rss'),
                    (p) => p.procRssMb,
                  ),
                  _Metric(
                    context.tr('app_native.performance.swap'),
                    (p) => p.procSwapMb,
                  ),
                  if (Platform.isMacOS)
                    _Metric(
                      context.tr('app_native.performance.compressed'),
                      (p) => p.procCompressedMb,
                    ),
                ],
              ),
            ]);
            if (app == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                heading(
                  context.tr('app_native.performance.client'),
                  _app.history.latest?.t,
                  _app.history.chartSpan(_minutes),
                ),
                app,
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        StorageView(
          key: ValueKey((widget.api.baseUrl, _storageRefresh)),
          api: widget.api,
          compact: true,
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: label('subtitle'),
          children: [
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.refreshCw,
                size: 19,
                color: colors.primary,
              ),
              title: context.tr('common.refresh'),
              titleColor: colors.primary,
              showChevron: true,
              onTap: () {
                setState(() => _storageRefresh++);
                unawaited(_fetch());
              },
            ),
            if (nav != null)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.pcCase,
                  size: 19,
                  color: colors.foreground,
                ),
                title: context.tr('hardware.title'),
                showChevron: true,
                onTap: () => nav.pushPage(
                  title: context.tr('hardware.title'),
                  builder: (_) => HardwareView(
                    key: ValueKey(widget.api.baseUrl),
                    api: widget.api,
                    bundled: widget.bundled,
                  ),
                ),
              ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.download,
                size: 19,
                color: colors.primary,
              ),
              title: context.tr('app_native.report.download'),
              titleColor: colors.primary,
              showChevron: !_saving,
              onTap: _saving || (info == null && !_failed) ? null : _saveReport,
            ),
          ],
        ),
      ],
    );
  }
}

String _clock(int t) => CoreTime.format(t, CoreTimeStyle.clock);

enum _Unit { memory, percent, rate, load }

class _Metric {
  const _Metric(this.label, this.read, {this.unit = _Unit.memory, this.total});
  final String label;
  final double? Function(PerformancePointWire) read;
  final _Unit unit;
  final double? total;

  String format(double? value) {
    if (value == null || !hasReading(value)) return '—';
    if (unit == _Unit.load) return value.toStringAsFixed(2);
    if (unit == _Unit.rate) return formatTransferRate(value);
    return formatPerformanceValue(value, cpu: unit == _Unit.percent);
  }

  double? ratio(double? value) {
    if (value == null || !hasReading(value)) return null;
    final capacity = unit == _Unit.percent ? 100.0 : total;
    if (capacity == null || capacity <= 0) return null;
    return (value / capacity).clamp(0.0, 1.0);
  }
}

class _MetricRow extends StatefulWidget {
  const _MetricRow({
    super.key,
    required this.icon,
    this.title,
    required this.rows,
    required this.span,
    required this.metrics,
  });
  final IconData icon;
  final String? title;
  final List<PerformancePointWire> rows;
  final int span;
  final List<_Metric> metrics;

  @override
  State<_MetricRow> createState() => _MetricRowState();
}

class _MetricRowState extends State<_MetricRow> {
  int? _solo;
  int? _time;

  @override
  Widget build(BuildContext context) {
    final colors = AppTokens.of(context);
    final muted = TextStyle(color: colors.mutedForeground, fontSize: 11);
    final normal = TextStyle(
      color: colors.foreground,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    final series = widget.metrics;
    final rows = widget.rows;
    final end = rows.lastOrNull?.t ?? 0;
    final start = end - widget.span;
    final latest = rows.lastOrNull;
    final palette = [
      colors.skinColor('chart1', colors.success),
      colors.skinColor('chart2', colors.info),
      colors.skinColor('chart3', colors.warning),
    ];
    final peaks = [
      for (final metric in series)
        rows
            .map(metric.read)
            .whereType<double>()
            .where(hasReading)
            .fold(-1.0, math.max),
    ];
    final single = series.length == 1;
    final ratio = single && latest != null
        ? series.first.ratio(series.first.read(latest))
        : null;
    if (ratio != null) {
      palette[0] = ratio >= .90
          ? colors.skinColor('loadHigh', colors.destructive)
          : ratio >= .70
              ? colors.skinColor('loadMedium', colors.warning)
              : colors.skinColor('loadLow', colors.success);
    }
    final solo = _solo != null && _solo! < series.length && peaks[_solo!] >= 0
        ? _solo
        : null;
    final visible = [
      for (var i = 0; i < series.length; i++)
        if (peaks[i] >= 0 && (solo == null || solo == i)) i,
    ];
    final ceiling = series.first.unit == _Unit.percent
        ? 100.0
        : single && (series.first.total ?? 0) > 0
        ? series.first.total!
        : visible.fold(.001, (max, i) => math.max(max, peaks[i] * 1.08));
    final active = rows.where((p) => p.t == _time).firstOrNull;

    Widget legend(int i) {
      final metric = series[i];
      final value = latest == null ? null : metric.read(latest);
      final fraction = metric.ratio(value);
      final selectable = !single && peaks[i] >= 0;
      final selected = solo == null || solo == i;
      return Semantics(
        selected: selectable ? selected : null,
        button: selectable,
        child: InkWell(
          onTap: !selectable
              ? null
              : () => setState(() {
                  _solo = solo == i ? null : i;
                  _time = null;
                }),
          child: Opacity(
            opacity: selected ? 1 : .5,
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!single) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: peaks[i] < 0
                              ? colors.mutedForeground
                              : palette[i],
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(child: Text(metric.label, style: normal)),
                  ],
                ),
                Text(
                  metric.format(value),
                  style: normal.copyWith(fontWeight: FontWeight.w600),
                ),
                if (metric.total != null && metric.total! >= 0)
                  Text('/ ${metric.format(metric.total)}', style: muted),
                if (fraction != null && metric.total != null)
                  Text('${(100 * fraction).toStringAsFixed(1)}%', style: muted),
                if (peaks[i] >= 0)
                  Text(
                    '${context.tr('performance.peak')} ${metric.format(peaks[i])}',
                    style: muted,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 7),
                child: Icon(
                  widget.icon,
                  size: 15,
                  color: colors.mutedForeground,
                ),
              ),
              Expanded(
                child: Wrap(
                  spacing: 14,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.title != null)
                      Text(widget.title!, style: normal),
                    for (int i = 0; i < series.length; i++) legend(i),
                  ],
                ),
              ),
            ],
          ),
          if (ratio != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(colors.r(3)),
                child: StudioProgressBar(
                  minHeight: 4,
                  value: ratio,
                  color: palette.first,
                  backgroundColor: colors.muted,
                ),
              ),
            ),
          if (visible.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: LayoutBuilder(
                builder: (_, box) {
                  void inspect(PointerEvent event) {
                    final target =
                        start +
                        event.localPosition.dx / box.maxWidth * widget.span;
                    int? time;
                    double distance = math.max(5.0, widget.span * .02);
                    for (final p in rows) {
                      final diff = (p.t! - target).abs();
                      if (diff <= distance &&
                          visible.any((i) => hasReading(series[i].read(p)))) {
                        time = p.t;
                        distance = diff;
                      }
                    }
                    if (time != _time) setState(() => _time = time);
                  }

                  return MouseRegion(
                    onHover: inspect,
                    onExit: (_) => setState(() => _time = null),
                    child: Listener(
                      onPointerDown: inspect,
                      onPointerMove: inspect,
                      behavior: HitTestBehavior.opaque,
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: Size(box.maxWidth, 44),
                            painter: _TrendPainter(
                              rows,
                              start,
                              widget.span,
                              ceiling,
                              [
                                for (final i in visible)
                                  (series[i], palette[i]),
                              ],
                              active?.t,
                            ),
                          ),
                          if (active != null)
                            IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.card.withValues(alpha: .95),
                                  borderRadius: BorderRadius.circular(colors.r(4)),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                    horizontal: 5,
                                  ),
                                  child: Text(
                                    [
                                      _clock(active.t!),
                                      for (final i in visible)
                                        '${series[i].label} ${series[i].format(series[i].read(active))}',
                                    ].join(' · '),
                                    style: muted.copyWith(
                                      color: colors.foreground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(
    this.rows,
    this.start,
    this.span,
    this.top,
    this.lines,
    this.selected,
  );
  final List<PerformancePointWire> rows;
  final int start, span;
  final int? selected;
  final double top;
  final List<(_Metric, Color)> lines;

  @override
  void paint(Canvas canvas, Size size) {
    final base = size.height - 2;
    double x(int time) => 2 + (size.width - 4) * (time - start) / span;
    for (final (metric, color) in lines) {
      final stroke = Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      final fill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .17), color.withValues(alpha: .09)],
        ).createShader(Offset.zero & size);
      final dot = Paint()..color = color;
      final path = Path();
      int? previous;
      double firstX = 0;
      Offset last = Offset.zero;
      void finish() {
        if (previous == null) return;
        if (firstX == last.dx) {
          canvas.drawCircle(last, 2, dot);
        } else {
          canvas.drawPath(path, stroke);
          path
            ..lineTo(last.dx, size.height)
            ..lineTo(firstX, size.height)
            ..close();
          canvas.drawPath(path, fill);
        }
        path.reset();
        previous = null;
      }

      for (final point in rows) {
        final value = metric.read(point);
        if (value == null || !hasReading(value)) {
          finish();
          continue;
        }
        final t = point.t!;
        if (previous != null && t - previous! > 12) finish();
        last = Offset(x(t), base - (base - 2) * math.min(1.0, value / top));
        if (previous == null) {
          firstX = last.dx;
          path.moveTo(firstX, last.dy);
        } else {
          path.lineTo(last.dx, last.dy);
        }
        previous = t;
        if (t == selected) {
          canvas.drawLine(
            Offset(last.dx, 0),
            Offset(last.dx, base),
            Paint()..color = color.withValues(alpha: .4),
          );
          canvas.drawCircle(last, 2.8, dot);
        }
      }
      finish();
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.rows != rows ||
      old.lines != lines ||
      old.selected != selected ||
      old.start != start ||
      old.span != span ||
      old.top != top;
}
