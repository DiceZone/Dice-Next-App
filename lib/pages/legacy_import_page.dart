import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/core_api_client.dart';
import '../l10n/app_localizations.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/core_time.dart';
import '../utils/local_file_io.dart';
import '../widgets/adapter_sub_page.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/v2_ui.dart';

typedef MigrationDetail = ({
  String stage,
  String name,
  String status,
  String reason,
});

typedef SessionConfirmation = ({
  String key,
  String file,
  String name,
  List<({String id, String label})> candidates,
});

const _importTypes = {'onebot_v11', 'milky'};
const _reviewStatuses = {'preserved', 'skipped', 'disabled', 'conflict'};

Map<dynamic, dynamic> _map(dynamic value) => value is Map ? value : const {};
String _text(dynamic value) => value is String ? value : '';
int _count(dynamic value) => value is num && value > 0 ? value.floor() : 0;

/// What an import did. A request that succeeded is not yet a complete import:
/// the report says which parts failed, were kept, or need a decision.
class LegacyMigration {
  LegacyMigration.read(this.report) {
    void add(dynamic list, [String stage = '']) {
      if (list is! List) return;
      for (final raw in list) {
        final item = _map(raw);
        final own = _text(item['stage']).isNotEmpty
            ? _text(item['stage'])
            : _text(item['source']);
        final reasons = item['reasons'];
        details.add((
          stage: own.isEmpty ? stage : own,
          name: _text(item['name']),
          status: _text(item['status']).isEmpty
              ? 'preserved'
              : _text(item['status']),
          reason: _text(item['reason']).isNotEmpty || reasons is! List
              ? _text(item['reason'])
              : reasons.whereType<String>().join('; '),
        ));
      }
    }

    if (report['diagnostics'] is List) {
      add(report['diagnostics']);
    } else {
      for (final key in const ['decks', 'mods', 'plugins']) {
        add(_map(report[key])['details'], key);
      }
    }
    final assets = _map(report['assets']);
    add(assets['preservedOnly'], 'resources');
    add(assets['unsupported'], 'resources');
    final errors = report['errors'] is List ? report['errors'] as List : const [];
    void fail(String stage, String reason) => details.add(
          (stage: stage, name: '', status: 'failed', reason: reason),
        );
    for (final raw in errors) {
      final reason = _text(_map(raw)['reason']);
      if (!details.any((d) => d.status == 'failed' && d.reason == reason)) {
        fail(_text(_map(raw)['stage']), reason);
      }
    }
    if (_text(report['error']).isNotEmpty) fail('', _text(report['error']));

    if (report['sessionConfirmations'] is List) {
      for (final raw in report['sessionConfirmations'] as List) {
        final item = _map(raw);
        final key = _text(item['key']);
        if (!RegExp(r'^[0-9a-fA-F]{16}$').hasMatch(key) ||
            item['candidates'] is! List) {
          continue;
        }
        final candidates = [
          for (final c in item['candidates'] as List)
            if (_text(_map(c)['id']).startsWith('legacy-') &&
                _text(_map(c)['id']).length <= 256)
              (
                id: _text(_map(c)['id']),
                label: '${_text(_map(c)['name'])} · ${_text(_map(c)['code'])}',
              ),
        ];
        if (candidates.isEmpty) continue;
        confirmations.add((
          key: key,
          file: _text(item['file']),
          name: _text(item['name']),
          candidates: candidates,
        ));
      }
    }

    final failed = report['ok'] == false ||
        errors.isNotEmpty ||
        details.any((d) => d.status == 'failed');
    final review = confirmations.isNotEmpty ||
        details.any(
          (d) => _reviewStatuses
              .contains(d.status),
        );
    status = failed
        ? 'failed'
        : report['complete'] == true && !review
            ? 'complete'
            : 'partial';
    const order = [
      'failed', 'conflict', 'disabled', 'preserved', 'skipped', 'warning', //
      'success', 'ignored',
    ];
    final sorted = [
      for (final s in {...order, for (final d in details) d.status})
        ...details.where((d) => d.status == s),
    ];
    details
      ..clear()
      ..addAll(sorted);
  }

  final Map<String, dynamic> report;

  /// `complete`, `partial` or `failed`.
  late final String status;
  final List<MigrationDetail> details = [];
  final List<SessionConfirmation> confirmations = [];
  int get sessions => _count(report['sessions']);
  int get logs => _count(report['logs']);
  int get messages => _count(report['logMessages']);
  String get backupPath => _text(report['backupPath']);
  String get reportPath => _text(report['reportPath']);
  bool get reloadRequired => report['reloadRequired'] == true;
}

typedef LegacyTextDetail = ({
  String source,
  String target,
  String status,
  List<String> issues,
  String locale,
  int personaId,
});

/// How each text of an old installation was taken over. Rows the App cannot
/// read are left out rather than shown as converted.
class LegacyTextReport {
  LegacyTextReport._(this.raw, this.items, this.appliedAt);

  static LegacyTextReport? read(dynamic value) {
    final rows = value is Map ? value['items'] : value;
    if (rows is! List) return null;
    final items = <LegacyTextDetail>[
      for (final row in rows)
        if (row is Map &&
            row['source'] is String &&
            row['target'] is String &&
            statuses.contains(row['status']))
          (
            source: row['source'] as String,
            target: row['target'] as String,
            status: row['status'] as String,
            issues: [
              if (row['issues'] is List)
                ...(row['issues'] as List).whereType<String>(),
            ],
            locale: _text(row['locale']),
            personaId: _count(row['personaId']),
          ),
    ];
    return items.isEmpty
        ? null
        : LegacyTextReport._(
            value,
            items,
            value is Map ? _text(value['appliedAt']) : '',
          );
  }

  static const statuses = ['active', 'partial', 'preserved', 'conflict'];

  final dynamic raw;
  final List<LegacyTextDetail> items;
  final String appliedAt;

  /// The core explains issues in English; these are the ones it can report.
  static String issue(BuildContext context, String text) {
    const prefixes = {
      'unavailable condition field: ': 'condition',
      'unavailable variable: ': 'variable',
      'unverified text reference: ': 'reference',
      'unsupported macro: ': 'unsupported',
      'cyclic text reference: ': 'cycle',
    };
    var key = 'other';
    var detail = text;
    for (final MapEntry(key: prefix, value: name) in prefixes.entries) {
      if (text.startsWith(prefix)) {
        key = name;
        detail = text.substring(prefix.length);
      }
    }
    if (text.startsWith('invalid ')) {
      key = 'invalid';
      detail = text.substring(8).replaceFirst(RegExp(r' macro$'), '');
    }
    key = switch (text) {
      'template nesting/node limit' => 'limit',
      'unclosed template brace' => 'unclosed',
      'no audited mapping' => 'mapping',
      _ => key,
    };
    return context.tr('legacy_text.issues.$key', {'detail': detail});
  }
}

Widget _downloadJsonRow(
  BuildContext context,
  String label,
  String filename,
  dynamic data,
) {
  final tokens = AppTokens.of(context);
  return StudioGroupedRow(
    leading: Icon(LucideIcons.download, size: 18, color: tokens.primary),
    title: label,
    titleColor: tokens.primary,
    onTap: () => saveDownloadedBytes(
      context,
      filename: filename,
      bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
    ),
  );
}

class LegacyTextReportView extends StatelessWidget {
  const LegacyTextReportView({
    super.key,
    required this.report,
    required this.filename,
    this.title,
  });

  final LegacyTextReport report;
  final String filename;
  final String? title;

  @override
  Widget build(BuildContext context) => StudioGroupedSection(
        title: title,
        footer: [
          if (report.items.length > 100)
            context.tr(
              'legacy_text.remainder',
              {'count': '${report.items.length - 100}'},
            ),
          context.tr('legacy_text.report_hint'),
        ].join('\n'),
        children: [
          StudioGroupedRow(
            title: context.tr('legacy_text.summary', {
              for (final status in LegacyTextReport.statuses)
                status:
                    '${report.items.where((i) => i.status == status).length}',
            }),
            titleMaxLines: 3,
            subtitle: report.appliedAt.isEmpty
                ? null
                : context.tr(
                    'legacy_text.upgraded_at',
                    {'time': CoreTime.format(report.appliedAt)},
                  ),
          ),
          _downloadJsonRow(
            context,
            context.tr('legacy_text.download'),
            filename,
            report.raw,
          ),
          for (final item in report.items.take(100))
            StudioGroupedRow(
              title: item.target.isEmpty
                  ? item.source
                  : '${item.source} → ${item.target}',
              subtitle: [
                [
                  if (item.locale.isNotEmpty) item.locale,
                  if (item.personaId > 0)
                    context.tr(
                      'legacy_text.persona',
                      {'id': '${item.personaId}'},
                    ),
                ].join(' · '),
                for (final issue in item.issues)
                  LegacyTextReport.issue(context, issue),
              ].where((line) => line.isNotEmpty).join('\n'),
              badge: V2Badge(
                label: context.tr('legacy_text.statuses.${item.status}'),
                variant: item.status == 'active'
                    ? V2BadgeVariant.success
                    : V2BadgeVariant.warning,
              ),
            ),
        ],
      );
}

/// What became of `{…}` references inside imported replies.
class _ReplyReferences extends StatelessWidget {
  const _ReplyReferences(this.report);
  final Map<dynamic, dynamic> report;

  @override
  Widget build(BuildContext context) {
    final review = _count(report['ambiguous']) + _count(report['unresolved']);
    final details = report['details'] is List
        ? (report['details'] as List).whereType<Map>().toList()
        : const <Map>[];
    return StudioGroupedSection(
      key: const ValueKey('legacy-references'),
      title: context.tr('backup.reply_reference_details'),
      footer: [
        if (review > 0) context.tr('backup.reply_reference_warning'),
        if (details.length > 100)
          context.tr(
            'legacy_import.more',
            {'count': '${details.length - 100}'},
          ),
      ].join('\n'),
      children: [
        StudioGroupedRow(
          title: context.tr('backup.reply_reference_summary', {
            for (final key in const ['converted', 'ambiguous', 'unresolved'])
              key: '${_count(report[key])}',
          }),
          titleMaxLines: 3,
        ),
        _downloadJsonRow(
          context,
          context.tr('backup.reply_reference_download'),
          'reply-reference-migration.json',
          report,
        ),
        for (final item in details.take(100))
          StudioGroupedRow(
            title: _text(item['target']).isEmpty
                ? _text(item['reference'])
                : '${_text(item['reference'])} → ${_text(item['target'])}',
            subtitle: [
              '${_text(item['rule'])} · ${_text(item['field'])}',
              if (item['status'] != 'converted')
                context.tr('backup.reply_reference_reason_${item['reason']}'),
            ].join('\n'),
            badge: V2Badge(
              label: context.tr('backup.reply_reference_${item['status']}'),
              variant: item['status'] == 'converted'
                  ? V2BadgeVariant.success
                  : V2BadgeVariant.warning,
            ),
          ),
      ],
    );
  }
}

/// Imports an original Dice! data folder or SealDice data and shows what became
/// of it. The core tells the two apart.
class LegacyImportPage extends StatefulWidget {
  const LegacyImportPage({super.key, required this.onImported});
  final Future<void> Function() onImported;

  @override
  State<LegacyImportPage> createState() => _LegacyImportPageState();
}

typedef _ArchiveSource = ({String kind, XFile file});

Future<String> uploadLegacyArchive(
  CoreApiClient api,
  XFile file,
  int size,
  void Function(int) progress,
) async {
  const chunkSize = 4 * 1024 * 1024;
  final origin = api.baseUrl;
  String? id;
  for (var offset = 0; offset < size; offset += chunkSize) {
    final end = (offset + chunkSize).clamp(0, size);
    final chunk = BytesBuilder(copy: false);
    await for (final bytes in file.openRead(offset, end)) {
      chunk.add(bytes);
    }
    if (chunk.length != end - offset) throw StateError('Incomplete ZIP');
    if (api.baseUrl != origin) throw StateError('Core changed during upload');
    final response = await api.postBytes(
      '/api/legacy/archive?size=$size&offset=$offset',
      chunk.takeBytes(),
      contentType: 'application/octet-stream',
      headers: {'X-Upload-Id': ?id},
      timeout: const Duration(minutes: 3),
    );
    final next = _text(_map(response)['upload_id']);
    if (next.isEmpty || (id != null && next != id)) {
      throw StateError('Invalid upload ID');
    }
    id = next;
    progress(end * 100 ~/ size);
  }
  if (api.baseUrl != origin || id == null) throw StateError('Incomplete ZIP upload');
  return id;
}

class _LegacyImportPageState extends State<LegacyImportPage> {
  final _dir = TextEditingController();
  List<({String id, String label})> _adapters = const [];
  String _target = '';
  bool _files = false;
  bool _data = false;
  bool _busy = false;
  String? _error;
  LegacyMigration? _result;
  _ArchiveSource? _sessionArchive;
  String? _archiveError;
  int? _progress;

  /// Session key → the chosen candidate id, or `__new__`.
  final Map<String, String> _sessions = {};

  @override
  void initState() {
    super.initState();
    _loadAdapters();
  }

  @override
  void dispose() {
    _dir.dispose();
    super.dispose();
  }

  Future<void> _loadAdapters() async {
    try {
      final list = await context.read<AppState>().api.fetchAdapters();
      if (!mounted) return;
      setState(() {
        _adapters = [
          for (final a in list)
            if (_importTypes.contains(a.type))
              (id: a.id, label: '${a.name} · ${a.type}'),
        ];
      });
    } catch (_) {
      // The shared target stays available.
    }
  }

  void _clearSource() {
    _sessions.clear();
    _sessionArchive = null;
    _archiveError = null;
    _result = null;
    _error = null;
  }

  Future<void> _pickArchive(String kind) async {
    final title = context.tr('legacy_import.archive_$kind');
    try {
      final file = await pickLocalSourceFile(
        context, title: title, extensions: const ['zip'],
      );
      if (file == null || !mounted) return;
      final confirmed = await showConfirmDialog(
        context,
        title: title,
        message: context.tr('legacy_import.archive_confirm', {'name': file.name}),
        confirmLabel: context.tr('backup.legacy_import'),
        cancelLabel: context.tr('common.cancel'),
      );
      if (!confirmed || !mounted) return;
      await _import(archive: (kind: kind, file: file));
    } catch (e) {
      if (mounted) setState(() => _archiveError = '$e');
    }
  }

  Future<void> _import({_ArchiveSource? archive, bool applying = false}) async {
    if (_busy) return;
    final dir = _dir.text.trim();
    if (archive == null && dir.isEmpty) {
      setState(() => _error = context.tr('app_native.legacy_import.need_dir'));
      return;
    }
    if (_data &&
        !await showDestructiveConfirm(
          context,
          title: context.tr('legacy_import.confirm_title'),
          message: context.tr('legacy_import.confirm_desc'),
          confirmLabel: context.tr('common.ok'),
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      if (!applying) _clearSource();
      _error = null;
      _result = null;
    });
    try {
      final api = context.read<AppState>().api;
      final origin = api.baseUrl;
      String? uploadId;
      if (archive != null) {
        final size = await archive.file.length();
        if (!mounted) return;
        if (api.baseUrl != origin) return;
        if (size <= 0 || size > (1 << 31) || !archive.file.name.toLowerCase().endsWith('.zip')) {
          setState(() => _archiveError = context.tr('legacy_import.archive_invalid'));
          return;
        }
        setState(() => _progress = 0);
        uploadId = await uploadLegacyArchive(api, archive.file, size, (percent) {
          if (mounted) setState(() => _progress = percent);
        });
        if (!mounted || context.read<AppState>().api != api || api.baseUrl != origin) return;
        setState(() => _progress = null);
      }
      final raw = await api.postJson(
        '/api/legacy/import',
        timeout: const Duration(minutes: 15),
        body: {
          if (archive == null) 'dir': dir,
          if (archive != null) 'archive_type': archive.kind,
          'upload_id': ?uploadId,
          'overwrite': _files,
          'overwrite_data': _data,
          'target_adapter_id': _target,
          'session_mappings': _sessions,
        },
      );
      if (!mounted) return;
      setState(() {
        _sessionArchive = archive;
        _result = LegacyMigration.read(
          raw is Map ? Map<String, dynamic>.from(raw) : const {},
        );
      });
      await widget.onImported();
    } catch (e) {
      if (mounted) {
        final message = context.tr('app_native.legacy_import.fail', {'msg': '$e'});
        setState(() {
          if (archive == null) {
            _error = message;
          } else {
            _archiveError = message;
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _applySessions() async {
    if (await showConfirmDialog(
      context,
      title: context.tr('legacy_import.confirm_sessions'),
      message: context.tr('legacy_import.confirm_session_hint'),
      confirmLabel: context.tr('common.ok'),
      cancelLabel: context.tr('common.cancel'),
    )) {
      await _import(archive: _sessionArchive, applying: true);
    }
  }

  static int _imported(dynamic value) =>
      _count(value is Map ? value['success'] : value);

  List<Widget> _resultSections(BuildContext context, LegacyMigration view) {
    final tokens = AppTokens.of(context);
    final report = view.report;
    final color = switch (view.status) {
      'complete' => tokens.success,
      'failed' => tokens.destructive,
      _ => tokens.warning,
    };
    final shown = view.details.where((d) => d.status != 'ignored').toList();
    String statusLabel(String status) {
      final key =
          'legacy_import.${status == 'failed' ? 'failed_item' : status}';
      final text = context.tr(key);
      return text == key ? status : text;
    }

    return [
      const SizedBox(height: 16),
      StudioGroupedSection(
        key: const ValueKey('legacy-import-result'),
        children: [
          StudioGroupedRow(
            title: context.tr('legacy_import.${view.status}'),
            titleColor: color,
            subtitle: [
              context.tr('backup.legacy_result', {
                for (final (name, key) in const [
                  ('cards', 'cards'),
                  ('users', 'profiles'),
                  ('black', 'blacklist'),
                  ('replies', 'replies'),
                  ('help', 'help'),
                  ('msgs', 'msgs'),
                  ('masters', 'masters'),
                  ('censor', 'censorWords'),
                ])
                  name: '${_count(report[key])}',
              }),
              context.tr(
                report['source'] == 'seal'
                    ? 'backup.seal_result2'
                    : 'backup.legacy_result2',
                {
                  for (final key in const ['mods', 'plugins', 'images', 'rules', 'decks'])
                    key: '${_imported(report[key])}',
                  for (final key in const ['variables', 'shortcuts'])
                    key: '${_count(report[key])}',
                  'groups': '${_count(report['chatGroups'])}',
                  'settings': '${_count(report['chatSettings'])}',
                },
              ),
              context.tr('legacy_import.sessions', {
                'sessions': '${view.sessions}',
                'logs': '${view.logs}',
                'messages': '${view.messages}',
              }),
              if (view.backupPath.isNotEmpty)
                context.tr('legacy_import.backup', {'path': view.backupPath}),
              if (view.reportPath.isNotEmpty)
                context.tr('legacy_import.stored', {'path': view.reportPath}),
            ].join('\n'),
          ),
          if (view.reloadRequired)
            StudioGroupedRow(
              leading: SkinSign('alert', size: 18, child: Icon(LucideIcons.triangleAlert, size: 18, color: tokens.warning)),
              title: context.tr('legacy_import.reload'),
              titleMaxLines: 4,
            ),
          StudioGroupedRow(
            leading: Icon(LucideIcons.download, size: 18, color: tokens.primary),
            title: context.tr('legacy_import.download'),
            titleColor: tokens.primary,
            onTap: () => saveDownloadedBytes(
              context,
              filename: 'legacy-import-report.json',
              bytes: utf8.encode(
                const JsonEncoder.withIndent('  ').convert(report),
              ),
            ),
          ),
        ],
      ),
      if (view.confirmations.isNotEmpty) ...[
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('legacy_import.confirm_sessions'),
          footer: context.tr('legacy_import.confirm_session_hint'),
          children: [
            for (final item in view.confirmations)
              AdapterChoice<String>(
                title: '${item.name} · ${item.file}',
                value: _sessions[item.key] ?? '',
                options: [
                  V2SelectOption(
                    value: '',
                    label: context.tr('legacy_import.session_choice_skip'),
                  ),
                  for (final c in item.candidates)
                    V2SelectOption(value: c.id, label: c.label),
                  V2SelectOption(
                    value: '__new__',
                    label: context.tr('legacy_import.session_choice_new'),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                          if (v.isEmpty) {
                            _sessions.remove(item.key);
                          } else {
                            _sessions[item.key] = v;
                          }
                        }),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: V2Button(
                label: context.tr('legacy_import.apply_session_mappings'),
                variant: V2ButtonVariant.outline,
                onPressed: _busy ||
                        !view.confirmations
                            .any((c) => _sessions.containsKey(c.key))
                    ? null
                    : _applySessions,
              ),
            ),
          ],
        ),
      ],
      if (LegacyTextReport.read(report['customTextDetails'])
          case final texts?) ...[
        const SizedBox(height: 16),
        LegacyTextReportView(
          report: texts,
          title: context.tr('legacy_text.report_title'),
          filename: 'legacy-text-report.json',
        ),
      ],
      if (_map(report['replyReferences']) case final references
          when references.isNotEmpty) ...[
        const SizedBox(height: 16),
        _ReplyReferences(references),
      ],
      if (shown.isNotEmpty) ...[
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: '${context.tr('legacy_import.details')} (${shown.length})',
          footer: shown.length > 100
              ? context.tr(
                  'legacy_import.more',
                  {'count': '${shown.length - 100}'},
                )
              : null,
          children: [
            for (final d in shown.take(100))
              StudioGroupedRow(
                title: d.name.isNotEmpty
                    ? d.name
                    : d.stage.isNotEmpty
                        ? d.stage
                        : statusLabel(d.status),
                subtitle: d.reason.isEmpty ? null : d.reason,
                badge: V2Badge(
                  label: statusLabel(d.status),
                  variant: switch (d.status) {
                    'success' => V2BadgeVariant.success,
                    'failed' => V2BadgeVariant.danger,
                    'skipped' || 'preserved' => V2BadgeVariant.neutral,
                    _ => V2BadgeVariant.warning,
                  },
                ),
              ),
          ],
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final zipEnabled = context.select<AppState, bool>((app) => app.coreSupports(11));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          footer: [
            context.tr('backup.legacy_desc'),
            context.tr('backup.legacy_hint'),
            context.tr('legacy_import.target_hint'),
            if (!context.select<AppState, bool>((app) => app.coreSupports(10)))
              context.tr('app_native.legacy_import.seal_needs_newer_core'),
          ].join('\n'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                key: const ValueKey('legacy-import-dir'),
                controller: _dir,
                onChanged: (_) => setState(_clearSource),
                enabled: !_busy,
                style: const TextStyle(fontFamily: 'monospace'),
                decoration: InputDecoration(
                  labelText: context.tr('app_native.legacy_import.dir_label'),
                  hintText: r'C:\…\DiceData  /  C:\…\sealdice\data',
                  errorText: _error,
                  errorMaxLines: 6,
                ),
              ),
            ),
            AdapterChoice<String>(
              title: context.tr('legacy_import.target'),
              value: _target,
              options: [
                V2SelectOption(
                  value: '',
                  label: context.tr('legacy_import.shared'),
                ),
                for (final a in _adapters)
                  V2SelectOption(value: a.id, label: a.label),
              ],
              onChanged: _busy ? null : (v) => setState(() {
                _target = v;
                _clearSource();
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: context.tr('legacy_import.options_hint'),
          children: [
            StudioGroupedRow(
              title: context.tr('legacy_import.files'),
              trailing: V2Switch(
                value: _files,
                onChanged: _busy ? null : (v) => setState(() => _files = v),
              ),
            ),
            StudioGroupedRow(
              title: context.tr('legacy_import.data'),
              trailing: V2Switch(
                value: _data,
                onChanged: _busy ? null : (v) => setState(() => _data = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        V2Button(
          key: const ValueKey('legacy-import-start'),
          label: context.tr('backup.legacy_import'),
          loading: _busy,
          fullWidth: true,
          onPressed: _busy ? null : () => _import(),
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          footer: !zipEnabled
              ? context.tr('legacy_import.archive_update')
              : _progress == null
                  ? context.tr('legacy_import.archive_hint')
                  : context.tr('legacy_import.archive_progress', {'percent': '$_progress'}),
          children: [
            for (final kind in ['dice', 'seal'])
              StudioGroupedRow(
                key: ValueKey('legacy-import-zip-$kind'),
                leading: const Icon(LucideIcons.fileArchive, size: 19),
                title: context.tr('legacy_import.archive_$kind'),
                titleMaxLines: 2,
                showChevron: zipEnabled,
                onTap: _busy || !zipEnabled ? null : () => _pickArchive(kind),
              ),
          ],
        ),
        if (_archiveError case final error?)
          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (result != null) ..._resultSections(context, result),
      ],
    );
  }
}
