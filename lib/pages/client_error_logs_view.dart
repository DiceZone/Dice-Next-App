import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../platform/android_bridge.dart';
import '../platform/desktop_windows.dart';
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

  void _refresh() => setState(() => _files = widget.logs.list());

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _download(ClientErrorLogFile file) async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.logs.read(file.name);
      if (!mounted) return;
      if (AndroidBridge.isAndroid) {
        final saved = await AndroidBridge.saveErrorLog(file.name, bytes);
        if (mounted && saved) {
          _notice(context.tr('app_native.error_logs.saved'));
        }
      } else {
        final macWindows =
            !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
            ? context.read<DesktopWindows?>()
            : null;
        final viewId = View.of(context).viewId;
        await saveDownloadedBytes(
          context,
          filename: file.name,
          bytes: bytes,
          choosePath: macWindows == null
              ? null
              : (filename) => macWindows.chooseSavePath(filename, viewId),
        );
      }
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
