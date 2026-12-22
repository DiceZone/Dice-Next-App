import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/load_failure_banner.dart';
import '../widgets/v2_ui.dart';

/// Links → text, and no bold or code marks.
String _plain(String text) => text
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m[1]!)
    .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m[1]!)
    .trim();

// ---------------------------------------------------------------------------
// Roadmap
// ---------------------------------------------------------------------------

class RoadmapSection {
  RoadmapSection(this.title);
  final String title;

  /// Checklist entries, with the sub-group label that precedes each (or null).
  final List<({bool done, String text, String? label})> items = [];
}

class RoadmapTable {
  RoadmapTable(this.title, this.headers, this.rows);
  final String title;
  final List<String> headers;
  final List<List<String>> rows;

  bool get completedSummary => title.contains('已完成功能摘要');
  bool get _tracked => completedSummary || title.contains('进行中与计划中');
}

/// The core's `roadmap.md`, read the way the WebUI reads it.
class Roadmap {
  Roadmap._(this.sections, this.tables);

  factory Roadmap.parse(String markdown) {
    final lines = const LineSplitter().convert(markdown);
    final sections = <RoadmapSection>[];
    final tables = <RoadmapTable>[];
    RoadmapSection? current;
    String? label;

    List<String>? row(String line) {
      final text = line.trim();
      if (text.length < 2 || !text.startsWith('|') || !text.endsWith('|')) {
        return null;
      }
      return [
        for (final cell in text.substring(1, text.length - 1).split('|'))
          _plain(cell),
      ];
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      if (line.startsWith('## ')) {
        current = RoadmapSection(
          _plain(line.substring(3).replaceFirst(RegExp('^[✅⬜]\\s*'), '')),
        );
        sections.add(current);
        label = null;
        continue;
      }
      if (current == null) continue;
      final headers = row(line);
      final divider = i + 1 < lines.length ? row(lines[i + 1]) : null;
      if (headers != null &&
          divider != null &&
          headers.length == divider.length &&
          divider.every(RegExp(r'^:?-{3,}:?$').hasMatch)) {
        final rows = <List<String>>[];
        for (i += 2; i < lines.length; i++) {
          final cells = row(lines[i]);
          if (cells == null || cells.length != headers.length) break;
          rows.add(cells);
        }
        i--;
        tables.add(RoadmapTable(current.title, headers, rows));
        continue;
      }
      final heading = line.startsWith('### ')
          ? line.substring(4)
          : RegExp(r'^\*\*(.+)\*\*$').firstMatch(line)?[1];
      if (heading != null) {
        label = _plain(heading);
        continue;
      }
      final item = RegExp(r'^- (\[[ xX]\] )?(.+)$').firstMatch(line);
      if (item != null) {
        current.items.add((
          // A plain bullet stands under a "completed" heading.
          done: item[1] == null || item[1]!.toLowerCase().contains('x'),
          text: _plain(item[2]!),
          label: label,
        ));
        label = null;
      }
    }
    return Roadmap._(
      sections.where((s) => s.items.isNotEmpty).toList(),
      tables,
    );
  }

  final List<RoadmapSection> sections;
  final List<RoadmapTable> tables;

  List<List<String>> get _trackedRows =>
      [for (final t in tables) if (t._tracked) ...t.rows];

  int get total => _trackedRows.isNotEmpty
      ? _trackedRows.length
      : sections.fold(0, (sum, s) => sum + s.items.length);

  int get done => _trackedRows.isNotEmpty
      ? _trackedRows.where((r) => r.first.contains('✅')).length
      : sections.fold(0, (n, s) => n + s.items.where((i) => i.done).length);
}

class RoadmapPage extends StatefulWidget {
  const RoadmapPage({super.key});

  @override
  State<RoadmapPage> createState() => _RoadmapPageState();
}

class _RoadmapPageState extends State<RoadmapPage> {
  late Future<Roadmap> _roadmap = _load();
  bool _completedOpen = false;

  Future<Roadmap> _load() async {
    final raw = await context.read<AppState>().api.getJson('/api/roadmap');
    return Roadmap.parse(raw is Map ? '${raw['content'] ?? ''}' : '');
  }

  Widget _table(RoadmapTable table) {
    // The status column is a mark; the next column names the feature.
    final status = RegExp(
      '状态|狀態|status',
      caseSensitive: false,
    ).hasMatch(table.headers.first);
    final name = status && table.headers.length > 1 ? 1 : 0;
    final open = !table.completedSummary || _completedOpen;
    return StudioGroupedSection(
      title: '${table.title} (${table.rows.length})',
      children: [
        if (table.completedSummary)
          StudioGroupedRow(
            title: context.tr(
              _completedOpen
                  ? 'roadmap.hide_completed'
                  : 'roadmap.show_completed',
            ),
            trailingIcon: _completedOpen
                ? LucideIcons.chevronUp
                : LucideIcons.chevronDown,
            onTap: () => setState(() => _completedOpen = !_completedOpen),
          ),
        if (open)
          for (final row in table.rows)
            StudioGroupedRow(
              title: [if (status) row.first, row[name]].join(' '),
              titleMaxLines: 4,
              subtitle: [
                for (var i = 0; i < row.length; i++)
                  if (i != name && !(status && i == 0) && row[i].isNotEmpty)
                    row[i],
              ].join('\n'),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return FutureBuilder<Roadmap>(
      future: _roadmap,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const StudioDelayedSpinner();
        }
        final data = snapshot.data;
        if (data == null) {
          return LoadFailureBanner(
            onRetry: () async => setState(() => _roadmap = _load()),
          );
        }
        final percent = data.total == 0 ? 0.0 : data.done / data.total;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioGroupedSection(
              footer: context.tr('roadmap.subtitle'),
              children: [
                StudioGroupedRow(
                  title: context.tr('roadmap.overall'),
                  value:
                      '${data.done} / ${data.total} · ${(percent * 100).round()}%',
                  valueMono: true,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: percent,
                      minHeight: 5,
                      backgroundColor: tokens.hairline,
                      valueColor: AlwaysStoppedAnimation(tokens.primary),
                    ),
                  ),
                ),
              ],
            ),
            for (final table in data.tables) ...[
              const SizedBox(height: 16),
              _table(table),
            ],
            for (final section in data.sections) ...[
              const SizedBox(height: 16),
              StudioGroupedSection(
                title:
                    '${section.title} (${section.items.where((i) => i.done).length}/${section.items.length})',
                children: [
                  for (final item in section.items) ...[
                    if (item.label != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(
                          item.label!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ),
                    StudioGroupedRow(
                      leading: Icon(
                        item.done
                            ? LucideIcons.circleCheck
                            : LucideIcons.circle,
                        size: 17,
                        color: item.done
                            ? tokens.success
                            : tokens.mutedForeground,
                      ),
                      title: item.text,
                      titleMaxLines: 8,
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Release notes
// ---------------------------------------------------------------------------

typedef ReleaseNote = ({String tag, String date, String notes});

const _releasesPage = 'https://github.com/DiceZone/Dice-Next/releases';
const _releaseFeeds = [
  'https://docs.dice.zone/releases.json',
  'https://api.github.com/repos/DiceZone/Dice-Next/releases?per_page=5',
];
const _releaseCacheKey = 'core_release_notes_v1';

/// The part written for users: no commit history, tags or Markdown marks.
String releaseNotePreview(String body) {
  var text = body.replaceAll('\r', '');
  for (final marker in const ['## 源码与完整比较', '## Source', '<details>']) {
    final at = text.indexOf(marker);
    if (at >= 0) text = text.substring(0, at);
  }
  text = text
      .replaceAll(RegExp(r'<[a-z/!][^>\n]*>'), '')
      .replaceAll(RegExp(r'^#+ ', multiLine: true), '');
  text = _plain(text);
  return text.length > 3200 ? '${text.substring(0, 3200)}\n…' : text;
}

/// Accepts the documentation site's feed and GitHub's own list.
List<ReleaseNote> parseReleaseNotes(dynamic payload, {int limit = 5}) {
  final list = payload is Map ? payload['releases'] : payload;
  if (list is! List) return const [];
  final tagPattern = RegExp(r'^v\d+\.\d+\.\d+(-beta\.\d+)?$');
  return [
    for (final item in list)
      if (item is Map &&
          item['draft'] != true &&
          tagPattern.hasMatch('${item['tag_name']}'))
        (
          tag: '${item['tag_name']}',
          date: RegExp(r'^\d{4}-\d{2}-\d{2}')
                  .stringMatch('${item['published_at'] ?? ''}') ??
              '',
          notes: releaseNotePreview('${item['body'] ?? ''}'),
        ),
  ].take(limit).toList();
}

class CoreChangelogPage extends StatefulWidget {
  const CoreChangelogPage({super.key, this.client});
  final http.Client? client;

  @override
  State<CoreChangelogPage> createState() => _CoreChangelogPageState();
}

class _CoreChangelogPageState extends State<CoreChangelogPage> {
  late Future<(List<ReleaseNote>, bool cached)> _notes = _load();

  Future<(List<ReleaseNote>, bool)> _load() async {
    final client = widget.client ?? http.Client();
    try {
      for (final url in _releaseFeeds) {
        try {
          final response = await client
              .get(Uri.parse(url), headers: const {'Accept': 'application/json'})
              .timeout(const Duration(seconds: 8));
          if (response.statusCode != 200) continue;
          final text = utf8.decode(response.bodyBytes);
          final notes = parseReleaseNotes(jsonDecode(text));
          if (notes.isEmpty) continue;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_releaseCacheKey, text);
          return (notes, false);
        } catch (_) {
          // Try the next source.
        }
      }
    } finally {
      if (widget.client == null) client.close();
    }
    final prefs = await SharedPreferences.getInstance();
    final notes =
        parseReleaseNotes(jsonDecode(prefs.getString(_releaseCacheKey) ?? ''));
    if (notes.isEmpty) throw StateError('no release notes');
    return (notes, true);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return FutureBuilder(
      future: _notes,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final data = snapshot.data;
        final hint = loading
            ? 'about.changelog_loading'
            : data == null
                ? 'about.changelog_unavailable'
                : data.$2
                    ? 'about.changelog_cached'
                    : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint != null) ...[
              StudioGroupedSection(
                children: [
                  StudioGroupedRow(title: context.tr(hint), titleMaxLines: 4),
                  if (!loading)
                    StudioGroupedRow(
                      title: context.tr('common.retry'),
                      titleColor: tokens.primary,
                      onTap: () => setState(() => _notes = _load()),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (!loading && data != null)
              for (final note in data.$1) ...[
                StudioGroupedSection(
                  title: [
                    note.tag,
                    if (note.date.isNotEmpty) note.date,
                  ].join(' · '),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        note.notes.isEmpty
                            ? context.tr('about.changelog_no_detail')
                            : note.notes,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.6,
                          color: tokens.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            StudioGroupedSection(
              children: [
                StudioGroupedRow(
                  title: context.tr('about.changelog_all'),
                  showChevron: true,
                  onTap: () => launchUrl(
                    Uri.parse(_releasesPage),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
