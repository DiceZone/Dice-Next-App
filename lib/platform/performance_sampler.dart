import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/generated/core_wire.g.dart';

const performanceInterval = Duration(seconds: 5);
int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Each process keeps its own clock. Never trim a remote series using local time.
class PerformanceHistory {
  final _points = ListQueue<PerformancePointWire>();
  Iterable<PerformancePointWire> get points => _points;
  PerformancePointWire? get latest => _points.lastOrNull;
  int chartSpan(int minutes) {
    final elapsed = _points.isEmpty ? 0 : _points.last.t! - _points.first.t!;
    return (elapsed ~/ 60 + 1).clamp(1, minutes) * 60;
  }

  List<PerformancePointWire> visible(int span) {
    final start = (latest?.t ?? 0) - span;
    return _points.where((p) => p.t! > start).toList(growable: false);
  }

  int get cursor => legacy ? 0 : (latest?.t ?? 0);
  PerformanceSnapshotWire? snapshot;
  bool legacy = false;

  void add(PerformancePointWire point) {
    final t = point.t;
    if (t == null || t <= 0) return;
    if (_points.isNotEmpty && t < _points.last.t!) _points.clear();
    if (_points.isNotEmpty && t == _points.last.t) _points.removeLast();
    _points.addLast(point);
    while (_points.length > 720 || _points.first.t! <= t - 3600) {
      _points.removeFirst();
    }
  }

  void update(PerformanceSnapshotWire data) {
    final history = data.history;
    final incoming = history?.resources;
    if (legacy != (incoming == null)) _points.clear();
    legacy = incoming == null;
    snapshot = data;
    if (incoming == null) {
      // Older cores only report footprint on macOS. It is not RSS.
      add(
        PerformancePointWire.fromJson({
          't': _now(),
          'cpu_load': data.cpuLoad,
          'mem_used_mb': (data.memTotalMb ?? 0) > 0 ? data.memUsedMb : null,
          'proc_rss_mb':
              data.procRssMb ?? (data.osId == 'macos' ? null : data.procMemMb),
          'swap_used_mb': data.swapUsedMb,
          'proc_swap_mb': data.procSwapMb,
          'proc_compressed_mb': data.procCompressedMb,
          'disk_used_mb': data.diskUsedMb,
          'disk_read_bps': data.diskReadBps,
          'disk_write_bps': data.diskWriteBps,
          'net_rx_bps': data.netRxBps,
          'net_tx_bps': data.netTxBps,
          'load_1': data.load1,
          'load_5': data.load5,
          'load_15': data.load15,
        }),
      );
      return;
    }
    final first = history?.firstTs ?? 0;
    while (_points.isNotEmpty && _points.first.t! < first) {
      _points.removeFirst();
    }
    for (final point in incoming) {
      if ((point.t ?? 0) >= first) add(point);
    }
  }
}

double? readVmSwapMiB(String status) {
  final match = RegExp(
    r'^VmSwap:[ \t]+(\d+)[ \t]+kB$',
    multiLine: true,
  ).firstMatch(status);
  final kb = match == null ? null : int.tryParse(match[1]!);
  return kb == null ? null : kb / 1024;
}

/// Shared by the main view and the native settings window. No network access.
class AppMemorySampler extends ChangeNotifier {
  static final instance = AppMemorySampler();
  static const _mac = MethodChannel('zone.dice.dicenext/macos_windows');
  static const _mib = 1024 * 1024;
  final history = PerformanceHistory();
  Timer? _timer;
  bool _reading = false;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(performanceInterval, (_) => sample());
    unawaited(sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> sample() async {
    if (_reading) return;
    _reading = true;
    double? rss, swap, compressed;
    try {
      if (Platform.isMacOS) {
        final bytes = await _mac.invokeMapMethod<String, num>('processMemory');
        rss = bytes?['rss']?.toDouble();
        compressed = bytes?['compressed']?.toDouble();
      } else if (Platform.isLinux || Platform.isAndroid) {
        swap = readVmSwapMiB(await File('/proc/self/status').readAsString());
      }
    } catch (_) {
      // Restricted procfs or a platform without the native handler.
    }
    try {
      rss ??= ProcessInfo.currentRss.toDouble();
    } catch (_) {
      // Keep other readings if this VM cannot report its working set.
    }
    _reading = false;
    if (_timer == null) return;
    history.add(
      PerformancePointWire.fromJson({
        't': _now(),
        'proc_rss_mb': rss == null || rss <= 0 ? null : rss / _mib,
        'proc_swap_mb': swap,
        'proc_compressed_mb': compressed == null ? null : compressed / _mib,
      }),
    );
    notifyListeners();
  }
}
