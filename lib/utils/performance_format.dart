import 'dart:math' as math;

bool hasReading(double? value) => value != null && value.isFinite && value >= 0;

String formatPerformanceValue(double? value, {bool cpu = false}) {
  if (value == null || !hasReading(value)) return '—';
  if (cpu) return '${value.toStringAsFixed(1)}%';
  if (value > 0 && value < 1) {
    return '${math.max(1, (value * 1024).round())} KiB';
  }
  if (value >= 1024) return '${(value / 1024).toStringAsFixed(2)} GiB';
  return '${value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} MiB';
}

String formatTransferRate(double? value) {
  if (value == null || !hasReading(value)) return '—';
  const units = ['B/s', 'KiB/s', 'MiB/s', 'GiB/s'];
  var scaled = value;
  int i = 0;
  while (scaled >= 1024 && i < units.length - 1) {
    scaled /= 1024;
    i++;
  }
  final number = scaled
      .toStringAsFixed(i == 0 ? 1 : 2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '$number ${units[i]}';
}
