import 'dart:ui' show Display;

import '../api/api_models.dart';
import 'performance_format.dart';

typedef HardwareSection = (String, Map<String, Object?>);

HardwareSection _section(String title, Map<String, Object?> fields) {
  fields.removeWhere((_, field) {
    final value = field?.toString().trim();
    return value == null || value.isEmpty || value.toLowerCase() == 'unknown';
  });
  return (title, fields);
}

/// Fields only the App reads from the device; the rest use the shared copy.
const _appOnlyHardware = {
  'device',
  'manufacturer',
  'board',
  'platform',
  'soc',
  'abi',
  'abis',
  'gpu',
  'gles',
  'interfaces',
  'l2',
  'l3',
  'available',
  'storage',
  'display',
  'resolution',
  'refresh',
};

String _hardwareKey(String key) => _appOnlyHardware.contains(key)
    ? 'app_native.hardware.$key'
    : 'hardware.$key';

List<HardwareSection> hostHardware(
  SystemInfo info,
  String Function(String) tr, {
  bool forExport = false,
}) {
  String label(String key) => tr(_hardwareKey(key));
  final p = info.performance;
  final speed = info.memSpeedMhz;
  String? capacity(num? mb) =>
      mb != null && mb >= 0 ? formatPerformanceValue(mb.toDouble()) : null;
  return [
    _section(tr('performance.system'), {
      label('os'): info.os,
      label('cpu'): info.cpuModel,
      if (info.cpuPhysical > 0) label('physical'): info.cpuPhysical,
      if (info.cpuCores > 0) label('logical'): info.cpuCores,
      if (info.cpuMhz > 0) label('frequency'): '${info.cpuMhz.round()} MHz',
    }),
    _section(tr('dashboard.memory'), {
      if (info.memTotalMb > 0) label('ram'): capacity(info.memTotalMb),
      if (info.memTotalMb > 0) label('used'): capacity(info.memUsedMb),
      if (speed != null && speed > 0) label('speed'): '$speed MHz',
      label('swap'): capacity(p?.swapTotalMb),
      label('swapUsed'): capacity(p?.swapUsedMb),
    }),
    for (final disk in info.disks)
      _section(tr('dashboard.disk'), {
        label('model'): disk.model,
        if (!forExport) label('volume'): disk.label,
        if (!forExport) label('mount'): disk.mount,
        label('fs'): disk.fs,
        label('total'): capacity(p?.diskTotalMb ?? disk.totalGb * 1024),
        label('used'): capacity(p?.diskUsedMb ?? disk.usedGb * 1024),
        label('free'): capacity(
          (p?.diskTotalMb ?? disk.totalGb * 1024) -
              (p?.diskUsedMb ?? disk.usedGb * 1024),
        ),
      }),
    if (info.disks.isEmpty && p?.diskTotalMb != null)
      _section(tr('dashboard.disk'), {
        label('total'): capacity(p?.diskTotalMb),
        label('used'): capacity(p?.diskUsedMb),
      }),
  ];
}

List<HardwareSection> localHardware(
  Map<String, Object?> fields,
  Display display,
  String Function(String) tr,
) {
  String label(String key) => tr(_hardwareKey(key));
  return [
    _section(label('device'), {
      for (final key in const [
        'manufacturer',
        'model',
        'board',
        'platform',
        'soc',
        'os',
        'abi',
        'abis',
        'cpu',
        'physical',
        'logical',
        'gpu',
        'gles',
        'interfaces',
      ])
        label(key): fields[key],
      for (final key in const [
        'l2',
        'l3',
        'ram',
        'available',
        'storage',
        'free',
      ])
        if (fields['${key}Bytes'] case final num bytes when bytes >= 0)
          label(key): formatPerformanceValue(bytes / (1024 * 1024)),
    }),
    _section(label('display'), {
      label('resolution'):
          '${display.size.width.round()} × ${display.size.height.round()} px',
      label('scale'): '${display.devicePixelRatio.toStringAsFixed(2)}×',
      if (display.refreshRate > 0)
        label('refresh'): '${display.refreshRate.toStringAsFixed(1)} Hz',
    }),
  ];
}
