import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';

/// Local-only inventory. No serial numbers, network addresses or device IDs.
Future<Map<String, Object?>> readDeviceHardware() async {
  final fields = <String, Object?>{
    'os': '${Platform.operatingSystem} · ${Platform.operatingSystemVersion}',
    'abi': Abi.current().toString(),
    'logical': Platform.numberOfProcessors,
  };
  final channel = switch (Platform.operatingSystem) {
    'android' => 'zone.dice.dicenext/core',
    'macos' => 'zone.dice.dicenext/macos_windows',
    'windows' => 'dicenext/desktop',
    _ => null,
  };
  if (channel != null) {
    try {
      final info = await MethodChannel(channel)
          .invokeMapMethod<String, Object?>('hardwareInfo');
      if (info != null) fields.addAll(info);
    } on PlatformException {
      // Keep the values from Dart if the native query isn't supported.
    } on MissingPluginException {
      // Older runners don't have the optional hardware channel.
    }
  }
  if (Platform.isLinux) {
    Future<String> read(String path) async {
      try {
        return (await File(path).readAsString()).trim();
      } on FileSystemException {
        return '';
      } on FormatException {
        return '';
      }
    }

    for (final entry in const {
      'manufacturer': 'sys_vendor',
      'model': 'product_name',
      'board': 'board_name',
    }.entries) {
      fields[entry.key] = await read('/sys/class/dmi/id/${entry.value}');
    }
    final cpu = await read('/proc/cpuinfo');
    fields['cpu'] = RegExp(
      r'^(?:model name|Hardware)\s*:\s*(.+)$',
      multiLine: true,
    ).firstMatch(cpu)?.group(1);
    final memory = await read('/proc/meminfo');
    for (final (key, name) in [
      ('ramBytes', 'MemTotal'),
      ('availableBytes', 'MemAvailable'),
    ]) {
      final match = RegExp(
        '^$name: +([0-9]+) kB',
        multiLine: true,
      ).firstMatch(memory);
      if (match != null) fields[key] = int.parse(match[1]!) * 1024;
    }
  }
  try {
    final devices = await NetworkInterface.list(includeLinkLocal: true);
    fields['interfaces'] = devices.map((item) => item.name).toSet().join(', ');
  } on SocketException {
    // Some mobile platforms restrict interface enumeration.
  } on UnsupportedError {
    // The rest of the device inventory is still available.
  }
  return fields;
}
