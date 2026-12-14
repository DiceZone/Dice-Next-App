import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/core_api_client.dart';
import '../api/generated/core_wire.g.dart';
import '../l10n/app_localizations.dart';
import '../platform/performance_sampler.dart';
import '../theme/app_tokens.dart';
import '../utils/performance_format.dart';
import '../widgets/v2_ui.dart';
import 'hardware_view.dart';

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
  bool _help = false;
  int _minutes = 60;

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
      final data = await widget.api.fetchPerformance(since: _core.cursor);
      if (!mounted) return;
      _core.update(data);
      _failed = false;
    } catch (_) {
      _failed = true;
    } finally {
      _loading = false;
      if (mounted) setState(() {});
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
    Widget group(List<Widget> children) => Container(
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

    Widget heading(String text, int? time, int window) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      children: [
        Text(text, style: muted),
        if (time != null)
          Text('${_clock(time - window)} – ${_clock(time)}', style: muted),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label('subtitle'), style: muted)),
            V2Button(
              icon: LucideIcons.circleHelp,
              size: V2ButtonSize.icon,
              variant: _help
                  ? V2ButtonVariant.secondary
                  : V2ButtonVariant.ghost,
              tooltip: context.tr('common.feature_help', {
                'title': label('title'),
              }),
              onPressed: () => setState(() => _help = !_help),
            ),
          ],
        ),
        if (_help) ...[
          Text(label('scope'), style: muted),
          const SizedBox(height: 4),
          Text(label('help'), style: muted),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 5,
          runSpacing: 6,
          children: [
            for (final m in const [10, 30, 60])
              Semantics(
                selected: m == _minutes,
                child: V2Button(
                  label: '$m ${context.tr('performance.min')}',
                  size: V2ButtonSize.sm,
                  variant: m == _minutes
                      ? V2ButtonVariant.primary
                      : V2ButtonVariant.outline,
                  onPressed: () => setState(() => _minutes = m),
                ),
              ),
            V2Button(
              icon: LucideIcons.refreshCw,
              size: V2ButtonSize.sm,
              variant: V2ButtonVariant.ghost,
              label: context.tr('common.refresh'),
              onPressed: _fetch,
            ),
            if (nav != null)
              V2Button(
                icon: LucideIcons.circuitBoard,
                size: V2ButtonSize.sm,
                variant: V2ButtonVariant.outline,
                label: context.tr('app_native.hardware.title'),
                trailingIcon: LucideIcons.chevronRight,
                onPressed: () => nav.pushPage(
                  title: context.tr('app_native.hardware.title'),
                  builder: (_) => HardwareView(
                    key: ValueKey(widget.api.baseUrl),
                    api: widget.api,
                    bundled: widget.bundled,
                  ),
                ),
              ),
          ],
        ),
        if (_failed || _core.legacy)
          Padding(
            padding: const EdgeInsets.only(top: 10),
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
        const SizedBox(height: 12),
        if (info != null) ...[
          heading(
            [
              label('system'),
              if (!widget.bundled && host.isNotEmpty) host,
              if ((info.os ?? '').isNotEmpty) info.os,
            ].join(' · '),
            stamp,
            span,
          ),
          group([
            _MetricRow(
              icon: LucideIcons.gauge,
              title: label('load'),
              rows: lines,
              span: span,
              metrics: [
                _Metric('1 ${label('min')}', (p) => p.load1, unit: _Unit.load),
                _Metric('5 ${label('min')}', (p) => p.load5, unit: _Unit.load),
                _Metric(
                  '15 ${label('min')}',
                  (p) => p.load15,
                  unit: _Unit.load,
                ),
              ],
            ),
          ]),
          group([
            _MetricRow(
              icon: LucideIcons.cpu,
              rows: lines,
              span: span,
              metrics: [
                _Metric(label('cpu'), (p) => p.cpuLoad, unit: _Unit.percent),
              ],
            ),
          ]),
          group([
            _MetricRow(
              icon: LucideIcons.memoryStick,
              rows: lines,
              span: span,
              metrics: [
                _Metric(
                  label('ram'),
                  (p) => p.memUsedMb,
                  total: info.memTotalMb,
                ),
                _Metric(
                  label('swap'),
                  (p) => p.swapUsedMb,
                  total: info.swapTotalMb,
                ),
              ],
            ),
          ]),
          group([
            _MetricRow(
              icon: LucideIcons.hardDrive,
              rows: lines,
              span: span,
              metrics: [
                _Metric(label('disk'), (p) => p.diskUsedMb, total: disk),
              ],
            ),
            _MetricRow(
              icon: LucideIcons.arrowLeftRight,
              title: label('io'),
              rows: lines,
              span: span,
              metrics: [
                _Metric(label('read'), (p) => p.diskReadBps, unit: _Unit.rate),
                _Metric(
                  label('write'),
                  (p) => p.diskWriteBps,
                  unit: _Unit.rate,
                ),
              ],
            ),
          ]),
          group([
            _MetricRow(
              icon: LucideIcons.network,
              title: label('network'),
              rows: lines,
              span: span,
              metrics: [
                _Metric(label('rx'), (p) => p.netRxBps, unit: _Unit.rate),
                _Metric(label('tx'), (p) => p.netTxBps, unit: _Unit.rate),
              ],
            ),
          ]),
          const SizedBox(height: 16),
          heading(source, stamp, span),
          group([
            _MetricRow(
              icon: LucideIcons.box,
              rows: lines,
              span: span,
              metrics: [
                _Metric(label('core_rss'), (p) => p.procRssMb),
                _Metric(label('core_swap'), (p) => p.procSwapMb),
                if (info.osId == 'macos')
                  _Metric(label('core_compressed'), (p) => p.procCompressedMb),
              ],
            ),
          ]),
        ] else if (!_failed)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          ),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: _app,
          builder: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(
                context.tr('app_native.performance.client'),
                _app.history.latest?.t,
                _app.history.chartSpan(_minutes),
              ),
              group([
                _MetricRow(
                  icon: LucideIcons.monitor,
                  rows: _app.history.visible(_minutes * 60),
                  span: _app.history.chartSpan(_minutes),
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
              ]),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text('${label('isolate')} ${label('note')}', style: muted),
      ],
    );
  }
}

String _clock(int t) =>
    DateTime.fromMillisecondsSinceEpoch(t * 1000).toString().substring(11, 19);

bool _known(double? v) => v != null && v.isFinite && v >= 0;

enum _Unit { memory, percent, rate, load }

class _Metric {
  const _Metric(this.label, this.read, {this.unit = _Unit.memory, this.total});
  final String label;
  final double? Function(PerformancePointWire) read;
  final _Unit unit;
  final double? total;

  String format(double? value) {
    if (value == null || !_known(value)) return '—';
    if (unit == _Unit.load) return value.toStringAsFixed(2);
    if (unit == _Unit.rate) return formatTransferRate(value);
    return formatPerformanceValue(value, cpu: unit == _Unit.percent);
  }

  double? ratio(double? value) {
    if (value == null || !_known(value)) return null;
    final capacity = unit == _Unit.percent ? 100.0 : total;
    if (capacity == null || capacity <= 0) return null;
    return (value / capacity).clamp(0.0, 1.0);
  }
}

class _MetricRow extends StatefulWidget {
  const _MetricRow({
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
    final palette = [colors.success, colors.info, colors.warning];
    final peaks = [
      for (final metric in series)
        rows
            .map(metric.read)
            .whereType<double>()
            .where(_known)
            .fold(-1.0, math.max),
    ];
    final single = series.length == 1;
    final ratio = single && latest != null
        ? series.first.ratio(series.first.read(latest))
        : null;
    if (ratio != null && ratio >= .70) {
      palette[0] = ratio >= .90 ? colors.destructive : colors.warning;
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
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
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
                          visible.any((i) => _known(series[i].read(p)))) {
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
                                  borderRadius: BorderRadius.circular(4),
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
        if (value == null || !_known(value)) {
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
