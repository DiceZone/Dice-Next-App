import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/device_hardware.dart';
import '../theme/app_tokens.dart';
import '../utils/hardware_fields.dart';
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

  Widget _section(String title, Map<String, Object?> fields) {
    final colors = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: StudioGroupedSection(
        title: title,
        children: [
          for (final entry in fields.entries)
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

  Widget _sections(List<HardwareSection> sections) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (title, fields) in sections)
        if (fields.isNotEmpty) _section(title, fields),
    ],
  );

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
        Text(
          [source, if (!widget.bundled && host.isNotEmpty) host].join(' · '),
          style: TextStyle(fontSize: 13, color: colors.mutedForeground),
        ),
        const SizedBox(height: 12),
        FutureBuilder<SystemInfo>(
          future: _server,
          builder: (_, state) => state.hasError
              ? error()
              : state.data != null
              ? _sections(hostHardware(state.data!, context.tr))
              : const LinearProgressIndicator(),
        ),
        FutureBuilder<Map<String, Object?>>(
          future: _device,
          builder: (_, state) => state.hasError
              ? error()
              : state.data != null
              ? _sections(
                  localHardware(
                    state.data!,
                    View.of(context).display,
                    context.tr,
                  ),
                )
              : const LinearProgressIndicator(),
        ),
        StudioGroupedSection(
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
              onTap: _refresh,
            ),
          ],
        ),
      ],
    );
  }
}
