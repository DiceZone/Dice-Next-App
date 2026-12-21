import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../platform/desktop_windows.dart';
import '../state/app_state.dart';
import '../update/app_updater.dart' show appVersion;
import '../utils/client_error_logs.dart';
import '../utils/local_file_io.dart';
import '../widgets/v2_ui.dart';

class ClientErrorLogsView extends StatefulWidget {
  const ClientErrorLogsView({super.key, required this.logs});

  final ClientErrorLogs logs;

  @override
  State<ClientErrorLogsView> createState() => _ClientErrorLogsViewState();
}

class _ClientErrorLogsViewState extends State<ClientErrorLogsView> {
  late Future<List<ClientErrorLogFile>> _files = widget.logs.list();
  bool _busy = false;

  // Diagnostics bundle: built by the core from its logs plus what the App
  // sends (its own error logs, versions, recent requests).
  late final Future<bool> _diagnosticsSupported;
  int _diagnosticsHours = 24;
  bool _diagnosticsMask = true;

  @override
  void initState() {
    super.initState();
    _diagnosticsSupported = _probeDiagnostics(context.read<AppState?>()?.api);
  }

  Future<bool> _probeDiagnostics(CoreApiClient? api) async {
    if (api == null) return false;
    try {
      // An older core answers "no such API", which also raises the global
      // update-the-core notice.
      return await api.getJsonIfPresent('/api/system/diagnostics') != null;
    } catch (_) {
      // Unreachable now: let the user try, and say so if it still fails.
      return true;
    }
  }

  void _refresh() => setState(() => _files = widget.logs.list());

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save(String filename, Uint8List bytes, String savedKey) async {
    if (AndroidBridge.isAndroid) {
      final saved = await AndroidBridge.saveDocument(filename, bytes);
      if (mounted && saved) _notice(context.tr(savedKey));
      return;
    }
    final macWindows = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
        ? context.read<DesktopWindows?>()
        : null;
    final viewId = View.of(context).viewId;
    await saveDownloadedBytes(
      context,
      filename: filename,
      bytes: bytes,
      choosePath: macWindows == null
          ? null
          : (name) => macWindows.chooseSavePath(name, viewId),
    );
  }

  Future<void> _exportDiagnostics() async {
    final app = context.read<AppState>();
    final view = View.of(context);
    final size = view.physicalSize / view.devicePixelRatio;
    setState(() => _busy = true);
    try {
      final since = DateTime.now().subtract(Duration(hours: _diagnosticsHours));
      final clientLogs = <Map<String, String>>[];
      var budget = 4 * 1024 * 1024;
      for (final file in await widget.logs.list()) {
        if (file.modified.isBefore(since) || file.size > budget) continue;
        final bytes = await widget.logs.read(file.name);
        budget -= bytes.length;
        clientLogs.add({'name': file.name, 'content': utf8.decode(bytes, allowMalformed: true)});
      }
      final bytes = await app.api.postJsonForBytes(
        '/api/system/diagnostics',
        timeout: const Duration(minutes: 2),
        body: {
          'hours': _diagnosticsHours,
          'mask': _diagnosticsMask,
          'client': {
            'appVersion': appVersion,
            'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
            if (!kIsWeb) 'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
            'locale': app.languageCode,
            'screen': '${size.width.round()}x${size.height.round()}',
            'connection': app.isConnectedToBundledCore ? 'bundled' : 'remote',
            'coreVersion': app.coreVersion?.formatted(),
            'requests': app.api.recentRequests(),
          },
          'clientLogs': clientLogs,
        },
      );
      if (!mounted) return;
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
      await _save('dicenext-diag-v$appVersion-$stamp.zip', bytes, 'app_native.error_logs.diag_saved');
    } on CoreUnreachableException {
      if (mounted) _notice(context.tr('app_native.error_logs.diag_unreachable'));
    } catch (e) {
      if (mounted) _notice(context.tr('app_native.error_logs.diag_failed', {'reason': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _diagnosticsSection(BuildContext context) {
    return FutureBuilder<bool>(
      future: _diagnosticsSupported,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final supported = snapshot.data ?? false;
        final ready = done && supported && !_busy;
        return StudioGroupedSection(
          children: [
            StudioGroupedRow(
              leading: const Icon(LucideIcons.packageOpen, size: 19),
              title: context.tr('app_native.error_logs.diag_title'),
              subtitle: done && !supported
                  ? context.tr('app_native.compat.feature_needs_newer_core')
                  : context.tr('app_native.error_logs.diag_description'),
              trailing: V2Button(
                key: const ValueKey('diagnostics-export'),
                variant: V2ButtonVariant.outline,
                size: V2ButtonSize.sm,
                label: context.tr('app_native.error_logs.diag_export'),
                onPressed: ready ? _exportDiagnostics : null,
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.error_logs.diag_hours'),
              trailing: V2Select<int>(
                value: _diagnosticsHours,
                width: 148,
                enabled: supported,
                options: [
                  for (final hours in const [1, 24, 72])
                    V2SelectOption(value: hours, label: context.tr('app_native.error_logs.diag_hours_$hours')),
                ],
                onChanged: (v) => setState(() => _diagnosticsHours = v),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('app_native.error_logs.diag_mask'),
              subtitle: context.tr(_diagnosticsMask
                  ? 'app_native.error_logs.diag_mask_on'
                  : 'app_native.error_logs.diag_mask_off'),
              trailing: V2Switch(
                key: const ValueKey('diagnostics-mask'),
                value: _diagnosticsMask,
                onChanged: supported ? (v) => setState(() => _diagnosticsMask = v) : null,
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _download(ClientErrorLogFile file) async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.logs.read(file.name);
      if (!mounted) return;
      await _save(file.name, bytes, 'app_native.error_logs.saved');
    } catch (_) {
      if (mounted) _notice(context.tr('app_native.error_logs.download_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(ClientErrorLogFile file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('app_native.error_logs.delete_title')),
        content: Text(file.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr('common.delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.logs.delete(file.name);
      if (mounted) _refresh();
    } catch (_) {
      if (mounted) _notice(context.tr('app_native.error_logs.delete_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    final downloadLabel = context.tr('common.download');
    final deleteLabel = context.tr('common.delete');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _diagnosticsSection(context),
        const SizedBox(height: 20),
        Text(context.tr('app_native.error_logs.description')),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: V2Button(
            variant: V2ButtonVariant.outline,
            size: V2ButtonSize.sm,
            icon: LucideIcons.refreshCw,
            label: context.tr('common.refresh'),
            onPressed: _busy ? null : _refresh,
          ),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<ClientErrorLogFile>>(
          future: _files,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final files = snapshot.data;
            if (files == null || files.isEmpty) {
              return V2EmptyState(
                icon: LucideIcons.fileWarning,
                title: context.tr(
                  files == null
                      ? 'app_native.error_logs.load_failed'
                      : 'app_native.error_logs.empty',
                ),
              );
            }
            return StudioGroupedSection(
              children: [
                for (final file in files)
                  StudioGroupedRow(
                    title: file.name,
                    subtitle:
                        '${material.formatMediumDate(file.modified)} '
                        '${material.formatTimeOfDay(TimeOfDay.fromDateTime(file.modified))}'
                        ' · ${formatByteSize(file.size)}',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          icon: LucideIcons.download,
                          tooltip: downloadLabel,
                          onPressed: _busy ? null : () => _download(file),
                        ),
                        V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          icon: LucideIcons.trash2,
                          tooltip: deleteLabel,
                          destructiveText: true,
                          onPressed: _busy ? null : () => _delete(file),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
