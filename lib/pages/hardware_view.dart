import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/device_hardware.dart';
import '../theme/app_tokens.dart';
import '../utils/performance_format.dart';
import '../widgets/v2_ui.dart';

class HardwareView extends StatefulWidget {
  const HardwareView({super.key, required this.api, required this.bundled});

  final CoreApiClient api;
  final bool bundled;

  @override
  State<HardwareView> createState() => _HardwareViewState();
}

class _HardwareViewState extends State<HardwareView> {
  late Future<SystemInfo> _server = widget.api.fetchSystemInfo();
  late Future<Map<String, Object?>> _device = readDeviceHardware();

  void _refresh() => setState(() {
    _server = widget.api.fetchSystemInfo();
    _device = readDeviceHardware();
  });

  String label(String key) => context.tr('app_native.hardware.$key');

  Widget _section(String title, Map<String, Object?> fields) {
    final colors = AppTokens.of(context);
    final entries = fields.entries.where((item) {
      final value = item.value?.toString().trim();
      return value != null &&
          value.isNotEmpty &&
          value.toLowerCase() != 'unknown';
    });
    if (entries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: StudioGroupedSection(
        title: title,
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      entry.key,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.mutedForeground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 7,
                    child: Text(
                      entry.value.toString().trim(),
                      textAlign: TextAlign.end,
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.foreground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _host(SystemInfo info) {
    final p = info.performance;
    final speed = info.memSpeedMhz;
    String? capacity(num? mb) =>
        mb != null && mb >= 0 ? formatPerformanceValue(mb.toDouble()) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section(context.tr('performance.system'), {
          label('os'): info.os,
          label('cpu'): info.cpuModel,
          if (info.cpuPhysical > 0) label('physical'): info.cpuPhysical,
          if (info.cpuCores > 0) label('logical'): info.cpuCores,
          if (info.cpuMhz > 0) label('frequency'): '${info.cpuMhz.round()} MHz',
        }),
        _section(context.tr('dashboard.memory'), {
          if (info.memTotalMb > 0) label('ram'): capacity(info.memTotalMb),
          if (info.memTotalMb > 0) label('used'): capacity(info.memUsedMb),
          if (speed != null && speed > 0) label('speed'): '$speed MHz',
          label('swap'): capacity(p?.swapTotalMb),
          label('swapUsed'): capacity(p?.swapUsedMb),
        }),
        for (final disk in info.disks)
          _section(context.tr('dashboard.disk'), {
            label('model'): disk.model,
            label('volume'): disk.label,
            label('mount'): disk.mount,
            label('fs'): disk.fs,
            label('total'): capacity(p?.diskTotalMb ?? disk.totalGb * 1024),
            label('used'): capacity(p?.diskUsedMb ?? disk.usedGb * 1024),
            label('free'): capacity(
              (p?.diskTotalMb ?? disk.totalGb * 1024) -
                  (p?.diskUsedMb ?? disk.usedGb * 1024),
            ),
          }),
        if (info.disks.isEmpty && p?.diskTotalMb != null)
          _section(context.tr('dashboard.disk'), {
            label('total'): capacity(p?.diskTotalMb),
            label('used'): capacity(p?.diskUsedMb),
          }),
      ],
    );
  }

  Widget _local(Map<String, Object?> fields) {
    final display = View.of(context).display;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          label(
            'resolution',
          ): '${display.size.width.round()} × ${display.size.height.round()} px',
          label('scale'): '${display.devicePixelRatio.toStringAsFixed(2)}×',
          if (display.refreshRate > 0)
            label('refresh'): '${display.refreshRate.toStringAsFixed(1)} Hz',
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTokens.of(context);
    final host = Uri.tryParse(widget.api.baseUrl)?.host ?? '';
    final source = context.tr(
      widget.bundled
          ? 'app_native.performance.local'
          : 'app_native.performance.remote',
    );
    Widget error() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        context.tr('common.load_fail'),
        style: TextStyle(color: colors.destructive),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  source,
                  if (!widget.bundled && host.isNotEmpty) host,
                ].join(' · '),
                style: TextStyle(fontSize: 13, color: colors.mutedForeground),
              ),
            ),
            V2Button(
              icon: LucideIcons.refreshCw,
              size: V2ButtonSize.sm,
              variant: V2ButtonVariant.ghost,
              label: context.tr('common.refresh'),
              onPressed: _refresh,
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<SystemInfo>(
          future: _server,
          builder: (_, state) => state.hasError
              ? error()
              : state.data != null
              ? _host(state.data!)
              : const LinearProgressIndicator(),
        ),
        FutureBuilder<Map<String, Object?>>(
          future: _device,
          builder: (_, state) => state.hasError
              ? error()
              : state.data != null
              ? _local(state.data!)
              : const LinearProgressIndicator(),
        ),
      ],
    );
  }
}
