import 'dart:async';
import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../l10n/app_localizations.dart';
import '../../../log_render/log_message.dart';
import '../../../log_render/log_text.dart';
import '../../../log_render/log_viewer_controller.dart';
import '../../../log_render/log_viewer_store.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_tokens.dart';
import '../../../utils/local_file_io.dart';
import '../../../widgets/confirm_dialog.dart';
import '../../../widgets/overflow_text.dart';
import '../../../widgets/studio_drilldown.dart';
import '../../../widgets/studio_form_sheet.dart';
import '../../../widgets/v2_ui.dart';
import '../groups_players_pages.dart' show showDataToast;
import '../shared_detail_views.dart';
import 'log_message_list.dart';
import 'log_panels.dart';
import 'log_rows.dart';

/// Opens a log for reading: a large window on wide screens, a page of its own
/// on narrow ones.
Future<void> showLogViewer(
  BuildContext context, {
  required LogSource source,
  required String title,
}) async {
  final api = context.read<AppState>().api;
  final store = LogViewerStore(await SharedPreferences.getInstance());
  if (!context.mounted) return;
  final log = LogViewerController(api: api, source: source, store: store);
  try {
    if (MediaQuery.sizeOf(context).width >= 860) {
      await showStudioDesktopModal<void>(
        context,
        title: title,
        maxWidth: 1080,
        maxHeight: 900,
        headerTrailing: ListenableBuilder(
          listenable: log,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in _actions(context, log, title))
                V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: action.icon,
                  tooltip: action.label,
                  onPressed: action.onPressed,
                ),
            ],
          ),
        ),
        child: StudioSurface(onCanvas: true, child: LogViewer(log: log)),
      );
    } else {
      await pushStudioSubPage<void>(
        context,
        (context) => _NarrowPage(log: log, title: title),
      );
    }
  } finally {
    log.dispose();
  }
}

class _NarrowPage extends StatelessWidget {
  const _NarrowPage({required this.log, required this.title});

  final LogViewerController log;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTokens.of(context).canvasGrouped,
    body: SafeArea(
      child: StudioSurface(
        onCanvas: true,
        child: StudioGroupedStyleScope(
          groupedSheet: true,
          child: Column(
            children: [
              ListenableBuilder(
                listenable: log,
                builder: (context, _) => StudioSubPageBar(
                  title: title,
                  onBack: () => Navigator.of(context).maybePop(),
                  trailing: StudioBarActions(
                    actions: _actions(context, log, title),
                  ),
                ),
              ),
              Expanded(child: LogViewer(log: log)),
            ],
          ),
        ),
      ),
    ),
  );
}

List<StudioSettingsAction> _actions(
  BuildContext context,
  LogViewerController log,
  String title,
) => [
  if (log.live)
    StudioSettingsAction(
      variant: V2ButtonVariant.outline,
      icon: log.paused ? LucideIcons.play : LucideIcons.pause,
      label: context.tr(log.paused ? 'log_viewer.resume' : 'log_viewer.pause'),
      onPressed: () => log.setPaused(!log.paused),
    ),
  StudioSettingsAction(
    variant: V2ButtonVariant.outline,
    icon: LucideIcons.fileUp,
    label: context.tr('log_viewer.import'),
    onPressed: () => _import(context, log),
  ),
  StudioSettingsAction(
    variant: V2ButtonVariant.outline,
    icon: LucideIcons.download,
    label: context.tr('log_viewer.export_text'),
    onPressed: log.doc.items.isEmpty
        ? null
        : () => saveDownloadedBytes(
            context,
            filename: logTextFileName(log.importedName ?? title),
            bytes: utf8.encode(portableLogText(log.text)),
          ),
  ),
  StudioSettingsAction(
    variant: V2ButtonVariant.outline,
    icon: LucideIcons.refreshCw,
    label: context.tr('log_viewer.reload'),
    onPressed: () => _reload(context, log),
  ),
];

const _fileLimit = 30 * 1024 * 1024;

Future<void> _import(BuildContext context, LogViewerController log) async {
  final file = await pickLocalFile(
    context,
    title: context.tr('log_viewer.import'),
    extensions: const ['txt', 'json', 'log'],
  );
  if (file == null || !context.mounted) return;
  if (file.bytes.length > _fileLimit) {
    showDataToast(context, context.tr('log_viewer.file_too_large'));
    return;
  }
  final text = utf8.decode(file.bytes, allowMalformed: true);
  final name = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
  if (!log.importText(text, name)) {
    showDataToast(context, context.tr('log_viewer.file_unknown'));
  }
}

Future<void> _reload(BuildContext context, LogViewerController log) async {
  final confirmed = await showConfirmDialog(
    context,
    title: context.tr('log_viewer.reload_title'),
    message: context.tr('log_viewer.reload_desc'),
    confirmLabel: context.tr('log_viewer.reload'),
  );
  if (confirmed) await log.load();
}

enum _View { preview, chat, edit }

/// The log with its toolbar; [log] belongs to the caller.
class LogViewer extends StatefulWidget {
  const LogViewer({super.key, required this.log});

  final LogViewerController log;

  @override
  State<LogViewer> createState() => _LogViewerState();
}

class _LogViewerState extends State<LogViewer> {
  /// One list for each view, which do not share a scroll position.
  final _lists = {
    for (final view in _View.values) view: GlobalKey<LogMessageListState>(),
  };
  final _editor = TextEditingController();
  final _editorScroll = ScrollController();
  _View _view = _View.preview;
  bool _follow = true;
  int _arrivals = 0;
  int _revision = -1;

  LogViewerController get log => widget.log;

  @override
  void initState() {
    super.initState();
    log.addListener(_changed);
    _followNew();
  }

  @override
  void dispose() {
    log.removeListener(_changed);
    _editor.dispose();
    _editorScroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(_syncEditor);
    _followNew();
  }

  void _followNew() {
    if (_arrivals == log.arrivals) return;
    _arrivals = log.arrivals;
    if (log.live && _follow && _view != _View.edit) _toEnd();
  }

  void _syncEditor() {
    if (_view != _View.edit || _revision == log.editorRevision) return;
    _revision = log.editorRevision;
    _editor.value = TextEditingValue(
      text: log.pageText,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  void _setView(_View view) {
    if (view == _view) return;
    setState(() => _view = view);
    log.editing = view == _View.edit;
    if (log.live && _follow && view != _View.edit) _toEnd();
  }

  void _toEnd() {
    if (_view != _View.edit) {
      // The list is built in the next frame when the view has just changed.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _lists[_view]?.currentState?.scrollToEnd(),
      );
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (log.page != log.pageCount - 1) log.openPage(log.pageCount - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_editorScroll.hasClients) {
        _editorScroll.jumpTo(_editorScroll.position.maxScrollExtent);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _clear() async {
    final confirmed = await showDestructiveConfirm(
      context,
      title: context.tr('log_viewer.clear_title'),
      message: context.tr('log_viewer.clear_desc'),
      confirmLabel: context.tr('log_viewer.clear'),
    );
    if (confirmed) log.clear();
  }

  Future<void> _onMessage(LogMessageAction action, LogItem item) async {
    if (action == LogMessageAction.edit) {
      final text = await showStudioInputDialog(
        context,
        title: context.tr('log_viewer.edit_message'),
        initialValue: item.message,
        maxLines: 8,
      );
      if (text == null) return;
      log.update(
        (doc) => doc.copyWith(
          items: [
            for (final other in doc.items)
              other.id == item.id ? other.copyWith(message: text) : other,
          ],
        ),
      );
    } else {
      log.update(
        (doc) => doc.withItems([
          for (final other in doc.items)
            if (other.id != item.id) other,
        ], log.store.colors),
      );
    }
  }

  String get _meta => [
    log.importedName ?? log.groupName,
    if (log.importedName == null && log.status == LogViewerStatus.ready)
      context.tr(
        !log.live
            ? 'log_viewer.ended'
            : log.paused
            ? 'log_viewer.paused'
            : 'log_viewer.live',
      ),
    context.tr('log_viewer.count', {'count': '${log.doc.items.length}'}),
  ].where((part) => part.isNotEmpty).join(' · ');

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final tokens = AppTokens.of(context);
      final wide = constraints.maxWidth >= 720;
      final side = wide ? 16.0 : 12.0;
      final quiet = TextStyle(fontSize: 12, color: tokens.mutedForeground);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, wide ? 14 : 6, side, 10),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: StudioSegmentedControl<_View>(
                          value: _view,
                          options: [
                            V2SelectOption(
                              value: _View.preview,
                              label: context.tr('common.preview'),
                            ),
                            V2SelectOption(
                              value: _View.chat,
                              label: context.tr('log_viewer.view_chat'),
                            ),
                            V2SelectOption(
                              value: _View.edit,
                              label: context.tr('common.edit'),
                            ),
                          ],
                          onChanged: _setView,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final (icon, label, open) in [
                        (
                          LucideIcons.users,
                          'log_viewer.characters',
                          showLogCharacters,
                        ),
                        (
                          LucideIcons.slidersHorizontal,
                          'log_viewer.options',
                          showLogOptions,
                        ),
                      ]) ...[
                        V2Button(
                          variant: V2ButtonVariant.secondary,
                          size: wide ? V2ButtonSize.md : V2ButtonSize.icon,
                          icon: icon,
                          label: wide ? context.tr(label) : null,
                          tooltip: wide ? null : context.tr(label),
                          onPressed: () => open(context, log),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                if (wide) ..._listControls(context, tokens),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: V2Card(child: _content(context, tokens)),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(side + 2, 8, side + 2, 12),
            child: Row(
              children: [
                Expanded(child: OverflowText(_meta, style: quiet)),
                const SizedBox(width: 12),
                if (wide)
                  Text(context.tr('log_viewer.local_note'), style: quiet)
                else
                  ..._listControls(context, tokens),
              ],
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _listControls(BuildContext context, AppTokens tokens) => [
    if (log.live && _view != _View.edit) ...[
      Text(
        context.tr('log_viewer.follow'),
        style: TextStyle(fontSize: 13, color: tokens.foreground),
      ),
      const SizedBox(width: 8),
      V2Switch(
        value: _follow,
        onChanged: (on) {
          setState(() => _follow = on);
          if (on) _toEnd();
        },
      ),
      const SizedBox(width: 8),
    ],
    if (_view == _View.edit)
      V2Button(
        variant: V2ButtonVariant.ghost,
        size: V2ButtonSize.icon,
        icon: LucideIcons.eraser,
        tooltip: context.tr('log_viewer.clear'),
        onPressed: log.doc.items.isEmpty && log.doc.head.isEmpty
            ? null
            : _clear,
      ),
    V2Button(
      variant: V2ButtonVariant.ghost,
      size: V2ButtonSize.icon,
      icon: LucideIcons.arrowDownToLine,
      tooltip: context.tr('log_viewer.to_end'),
      onPressed: log.doc.items.isEmpty ? null : _toEnd,
    ),
  ];

  Widget _content(BuildContext context, AppTokens tokens) {
    Widget note(String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: tokens.mutedForeground),
        ),
      ),
    );
    switch (log.status) {
      case LogViewerStatus.loading:
        return const Center(child: StudioLoading());
      case LogViewerStatus.coreTooOld:
        return note(context.tr('app_native.compat.feature_needs_newer_core'));
      case LogViewerStatus.error:
        return SingleChildScrollView(
          child: V2EmptyState(
            icon: LucideIcons.circleAlert,
            title: context.tr('log_viewer.load_fail'),
            description: '${log.error}',
            action: V2Button(
              label: context.tr('common.retry'),
              onPressed: () => unawaited(log.load()),
            ),
          ),
        );
      case LogViewerStatus.ready:
        break;
    }
    if (_view == _View.edit) return _editorView(context, tokens);
    final rows = log.rows;
    if (rows.isEmpty) {
      return note(
        context.tr(
          log.doc.items.isEmpty ? 'log_viewer.empty' : 'log_viewer.all_hidden',
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => LogMessageList(
        key: _lists[_view],
        ids: [for (final row in rows) row.item.id],
        itemBuilder: (context, index) {
          final row = rows[index];
          final child = _view == _View.chat
              ? LogChatRow(
                  log: log,
                  row: row,
                  before: index == 0 ? null : rows[index - 1],
                  width: constraints.maxWidth,
                  onAction: _onMessage,
                )
              : LogPreviewRow(log: log, row: row, width: constraints.maxWidth);
          return Padding(
            key: ValueKey((_view, row.item.id)),
            padding: EdgeInsets.only(
              top: index == 0 ? 12 : 0,
              bottom: index == rows.length - 1 ? 14 : 0,
            ),
            child: child,
          );
        },
      ),
    );
  }

  Widget _editorView(BuildContext context, AppTokens tokens) => Column(
    children: [
      Expanded(
        child: TextField(
          controller: _editor,
          scrollController: _editorScroll,
          onChanged: log.editPage,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.top,
          keyboardType: TextInputType.multiline,
          style: TextStyle(
            fontSize: 13,
            height: 1.55,
            fontFamily: 'monospace',
            color: tokens.foreground,
          ),
          decoration: InputDecoration(
            hintText: context.tr('log_viewer.editor_ph'),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.all(16),
          ),
        ),
      ),
      if (log.pageCount > 1) ...[
        Divider(height: 1, color: tokens.hairline),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              V2Button(
                variant: V2ButtonVariant.ghost,
                step: true,
                size: V2ButtonSize.icon,
                icon: LucideIcons.chevronLeft,
                tooltip: context.tr('common.previous_page'),
                onPressed: log.page > 0
                    ? () => log.openPage(log.page - 1)
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '${log.page + 1} / ${log.pageCount}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
              V2Button(
                variant: V2ButtonVariant.ghost,
                step: true,
                size: V2ButtonSize.icon,
                icon: LucideIcons.chevronRight,
                tooltip: context.tr('common.next_page'),
                onPressed: log.page < log.pageCount - 1
                    ? () => log.openPage(log.page + 1)
                    : null,
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
