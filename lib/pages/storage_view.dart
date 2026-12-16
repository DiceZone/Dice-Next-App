import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../api/generated/core_wire.g.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/local_file_io.dart';
import '../widgets/v2_ui.dart';

class StorageView extends StatefulWidget {
  const StorageView({super.key, required this.api, this.compact = false});

  final CoreApiClient api;
  final bool compact;

  @override
  State<StorageView> createState() => _StorageViewState();
}

class _StorageViewState extends State<StorageView> {
  final _selected = <String>{};
  static const _allowed = {'transfers', 'exports', 'logs', 'updates'};
  late final String _target = widget.api.baseUrl;
  StorageUsageWire? _report;
  bool _busy = true;
  bool _failed = false;
  String? _notice;

  String _t(String key, [Map<String, String>? params]) =>
      context.tr('app_native.storage.$key', params);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({StorageUsageWire? clean}) async {
    if (widget.api.baseUrl != _target) return;
    if (!_busy) setState(() => _busy = true);
    try {
      final report = clean == null
          ? await widget.api.scanStorage()
          : await widget.api.cleanStorage(clean.scanId!, _selected.toList());
      if (!mounted || widget.api.baseUrl != _target) return;
      _report = report;
      _failed = false;
      _notice = null;
      if (clean != null && report != null) {
        _notice = report.stale == true
            ? _t('stale')
            : _t('result', {
                'count': '${report.removed ?? 0}',
                'size': formatByteSize(report.releasedBytes),
              });
        if ((report.failed ?? 0) > 0) {
          _notice =
              '$_notice  ${_t('failedCount', {'count': '${report.failed}'})}';
        }
      }
    } catch (_) {
      _failed = true;
      _report = null;
    } finally {
      if (mounted) {
        setState(() {
          _selected.clear();
          _busy = false;
        });
      }
    }
  }

  Future<void> _confirm(StorageUsageWire report, String total) async {
    if (_busy || _selected.isEmpty || widget.api.baseUrl != _target) return;
    final names = _selected.map((id) => _t(id)).join('\n');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(_t('confirmTitle')),
        content: Text(
          '$_target\n\n$names\n\n${_t('confirm', {'size': total})}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.tr('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              _t('clean'),
              style: TextStyle(color: AppTokens.of(ctx).destructive),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && identical(report, _report)) {
      await _load(clean: report);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final colors = AppTokens.of(context);
    final readOnly = context.watch<AppState?>()?.authStatus?.role == 'admin';
    final all = report?.categories ?? const <StorageCategoryWire>[];
    bool eligible(StorageCategoryWire item) =>
        item.cleanable == true && _allowed.contains(item.id);
    final garbage = all.where(eligible).toList();
    final protected = all.where(
      (item) => !eligible(item) && (item.count ?? 0) > 0,
    );
    String total(Iterable<StorageCategoryWire> items) =>
        formatByteSize(items.fold<int>(0, (n, item) => n + (item.bytes ?? 0)));
    final selectedSize = total(
      garbage.where((item) => _selected.contains(item.id)),
    );
    final nav = StudioSettingsNavScope.maybeOf(context);
    final api = widget.api;
    final target = _target;
    Widget rescan() => StudioGroupedRow(
      title: _t('scan'),
      leading: const Icon(LucideIcons.refreshCw, size: 19),
      tintColor: _busy ? colors.mutedForeground : colors.primary,
      onTap: _busy ? null : () => _load(),
    );
    if (report == null) {
      if (_busy) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(_t('scanning')),
            ],
          ),
        );
      }
      if (widget.compact && !_failed) return const SizedBox.shrink();
      return StudioGroupedSection(
        title: _t('title'),
        children: [
          StudioGroupedRow(
            title: _t(_failed ? 'failed' : 'upgrade'),
            subtitle: target,
          ),
          rescan(),
        ],
      );
    }

    Widget category(StorageCategoryWire item) {
      final id = item.id ?? 'other';
      final selectable = eligible(item) && !readOnly;
      final enabled = !_busy && selectable && (item.count ?? 0) > 0;
      void toggle() => setState(() {
        if (!_selected.remove(id)) _selected.add(id);
      });
      return StudioGroupedRow(
        key: ValueKey('storage-$id'),
        title: _t(
          eligible(item) ||
                  const {'images', 'backups', 'databases'}.contains(id)
              ? id
              : 'other',
        ),
        subtitle:
            '${_t('files', {'count': '${item.count ?? 0}'})} · ${formatByteSize(item.bytes)}',
        trailing: selectable
            ? Checkbox(
                value: _selected.contains(id),
                onChanged: enabled ? (_) => toggle() : null,
              )
            : null,
        onTap: enabled ? toggle : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: widget.compact ? _t('usage') : target,
          footer: report.incomplete == true
              ? _t('incomplete')
              : (widget.compact ? null : _t('scope')),
          children: [
            StudioGroupedRow(
              title: _t('core'),
              value: report.coreBytes == null
                  ? '—'
                  : formatByteSize(report.coreBytes),
            ),
            StudioGroupedRow(
              title: _t('data'),
              value: formatByteSize(report.dataBytes),
            ),
            if (widget.compact && nav != null)
              StudioGroupedRow(
                title: _t('title'),
                showChevron: true,
                onTap: () => nav.pushPage(
                  title: _t('title'),
                  builder: (_) => StorageView(key: ValueKey(target), api: api),
                ),
              ),
          ],
        ),
        if (!widget.compact) ...[
          if (_busy) const LinearProgressIndicator(),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_notice!, style: TextStyle(color: colors.foreground)),
            ),
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: _t('available', {'size': total(garbage)}),
            footer: _t(readOnly ? 'readOnly' : 'safe'),
            children: [
              for (final item in garbage) category(item),
              if (garbage.every((item) => (item.count ?? 0) == 0))
                StudioGroupedRow(
                  title: _t('empty'),
                  leading: Icon(LucideIcons.check, color: colors.primary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          StudioGroupedSection(
            children: [
              rescan(),
              if (!readOnly)
                StudioGroupedRow(
                  key: const ValueKey('storage-clean'),
                  title: _t('clean'),
                  value: selectedSize,
                  leading: const Icon(LucideIcons.trash2, size: 19),
                  tintColor: _selected.isEmpty || _busy
                      ? colors.mutedForeground
                      : colors.destructive,
                  onTap: _selected.isEmpty || _busy
                      ? null
                      : () => _confirm(report, selectedSize),
                ),
            ],
          ),
          if (protected.isNotEmpty) ...[
            const SizedBox(height: 16),
            StudioGroupedSection(
              title: _t('protected'),
              children: [for (final item in protected) category(item)],
            ),
          ],
        ],
      ],
    );
  }
}
