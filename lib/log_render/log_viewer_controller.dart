import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../api/core_api_client.dart';
import '../utils/core_time.dart';
import 'log_message.dart';
import 'log_model.dart';
import 'log_text.dart';
import 'log_viewer_store.dart';

/// A saved log, or all logs of a cross-group game ([session], by its code).
typedef LogSource = ({String id, bool session});

enum LogViewerStatus { loading, ready, error, coreTooOld }

/// The log on screen. While it is being recorded, new messages are fetched
/// and added. Nothing done here changes the saved log.
class LogViewerController extends ChangeNotifier {
  LogViewerController({
    required this._api,
    required this.source,
    required this.store,
  }) {
    unawaited(load());
  }

  static const _pollEvery = Duration(seconds: 3);
  static const _parseDelay = Duration(milliseconds: 400);

  /// Text per page of the Edit view: a text field lays out all of its text on
  /// every key press.
  static const _pageLength = 12000;

  final CoreApiClient _api;
  final LogSource source;
  final LogViewerStore store;

  LogDocument get doc => _doc;
  LogDocument _doc = const LogDocument();
  LogViewerStatus status = LogViewerStatus.loading;
  Object? error;

  String groupName = '';

  /// Name of the imported file that replaced the log.
  String? importedName;
  bool _active = false;

  bool get live =>
      status == LogViewerStatus.ready && importedName == null && _active;
  bool get paused => _paused;
  bool _paused = false;

  /// Goes up with every batch of new messages.
  int arrivals = 0;

  /// Keys for images on the newer QQ image host.
  Map<dynamic, dynamic>? imageKeys;
  bool _askedForKeys = false;

  /// Ids the core has sent. Messages deleted here stay in it, so they are not
  /// added again.
  Set<int> _known = {};

  /// Replies to requests of an earlier turn are dropped.
  int _turn = 0;
  Timer? _poll;
  bool _disposed = false;

  int get offsetMinutes =>
      CoreTime.offsetMinutes ?? DateTime.now().timeZoneOffset.inMinutes;

  @override
  void dispose() {
    _disposed = true;
    _turn++;
    _poll?.cancel();
    _parse?.cancel();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  // New messages are fetched only while the log is on screen.
  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) _schedulePoll();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _poll?.cancel();
    _parse?.cancel();
  }

  // ── Document ──────────────────────────────────────────────────────────

  List<LogRow> get rows => _rows ??= _doc.rows(store.options);
  List<LogRow>? _rows;

  Color colorOf(CharacterKey who) =>
      Color(0xFF000000 | (_colors[who] ?? 0x4b5563));
  Map<CharacterKey, int> _colors = const {};

  void _show(LogDocument next, {bool colorsOnly = false}) {
    _doc = next;
    if (!colorsOnly) _rows = null;
    _colors = {for (final who in next.characters) who.key: who.color};
    store.saveColors();
    unawaited(_loadImageKeys());
    notifyListeners();
  }

  /// A change made outside the Edit view, which then shows the new text.
  void update(LogDocument Function(LogDocument doc) change) {
    _applyEdit();
    _show(change(_doc));
    _resetEditor();
  }

  void setRole(CharacterKey key, LogRole role) =>
      _setCharacters((who) => who.key == key ? who.copyWith(role: role) : who);

  /// Roles before hiding, to go back to.
  final _roleBefore = <CharacterKey, LogRole>{};

  void toggleHidden(LogCharacter who) {
    if (who.role == LogRole.hidden) {
      setRole(who.key, _roleBefore[who.key] ?? LogRole.player);
    } else {
      _roleBefore[who.key] = who.role;
      setRole(who.key, LogRole.hidden);
    }
  }

  void setColor(CharacterKey key, int color) {
    _setCharacters(
      (who) => who.key == key ? who.copyWith(color: color) : who,
      colorsOnly: true,
    );
    store.colors[key.name] = color;
    store.saveColors(changed: true);
  }

  void resetColors() {
    var next = 0;
    _setCharacters(
      (who) => who.copyWith(color: logPalette[next++ % logPalette.length]),
      colorsOnly: true,
    );
    for (final who in _doc.characters) {
      store.colors[who.name] = who.color;
    }
    store.saveColors(changed: true);
  }

  void _setCharacters(
    LogCharacter Function(LogCharacter who) change, {
    bool colorsOnly = false,
  }) => _show(
    _doc.copyWith(characters: _doc.characters.map(change).toList()),
    colorsOnly: colorsOnly,
  );

  void setOption(LogOption option, bool on) {
    store.setOption(option, on);
    _rows = null;
    notifyListeners();
  }

  Future<bool> setAvatar(String account, Uint8List? image) async {
    final saved = await store.setAvatar(account, image);
    notifyListeners();
    return saved;
  }

  // ── Loading ───────────────────────────────────────────────────────────

  Future<dynamic> _fetch([int? after]) {
    final id = Uri.encodeComponent(source.id);
    final path = source.session
        ? '/api/game-sessions/$id/items'
        : '/api/logs/$id/items';
    return _api.getJsonIfPresent(after == null ? path : '$path?after=$after');
  }

  static List<LogItem> _items(dynamic data) => [
    for (final item in (data as Map)['items'] as List)
      LogItem.fromJson(item as Map),
  ];

  void _readMeta(dynamic data) {
    groupName = '${data['groupName'] ?? ''}';
    _active = data['active'] == true;
  }

  Future<void> load() async {
    final turn = ++_turn;
    _poll?.cancel();
    status = LogViewerStatus.loading;
    notifyListeners();
    try {
      final data = await _fetch();
      if (turn != _turn) return;
      if (data == null) {
        await _loadExport(turn);
        return;
      }
      final items = _items(data);
      _known = {for (final item in items) item.id};
      _readMeta(data);
      _open(items, head: '');
      arrivals++;
      notifyListeners();
      _schedulePoll();
    } catch (failure) {
      if (turn != _turn) return;
      error = failure;
      status = LogViewerStatus.error;
      notifyListeners();
    }
  }

  /// Cores without the preview API can still export a log as text. That says
  /// neither who the dice bot is nor whether the log is being recorded.
  Future<void> _loadExport(int turn) async {
    ParsedLog? parsed;
    if (!source.session) {
      final id = Uri.encodeComponent(source.id);
      final text = await _api.getText('/api/logs/$id/export?format=txt');
      if (turn != _turn) return;
      parsed = parseLogText(text, offsetMinutes);
    }
    if (parsed == null) {
      status = LogViewerStatus.coreTooOld;
      notifyListeners();
    } else {
      _open(parsed.items, head: parsed.head);
    }
  }

  void _open(List<LogItem> items, {required String head}) {
    _dropEdit();
    importedName = null;
    status = LogViewerStatus.ready;
    _page = 0;
    _show(_doc.withItems(items, store.colors, head: head));
    _resetEditor();
  }

  void setPaused(bool value) {
    _paused = value;
    _schedulePoll();
    notifyListeners();
  }

  void _schedulePoll() {
    _poll?.cancel();
    if (!live || _paused || _disposed || !hasListeners) return;
    final turn = _turn;
    _poll = Timer(_pollEvery, () async {
      final state = WidgetsBinding.instance.lifecycleState;
      final hidden =
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached;
      try {
        if (!hidden) await _fetchNew(turn);
      } catch (_) {
        // The core is out of reach; the next round tries again.
      }
      if (turn == _turn) _schedulePoll();
    });
  }

  Future<void> _fetchNew(int turn) async {
    var data = await _fetch(_known.fold<int>(0, math.max));
    var items = _items(data);
    // A total that does not add up: messages were recalled or deleted.
    final gone = (data['total'] as num) != _known.length + items.length;
    if (gone) {
      if (turn != _turn) return;
      data = await _fetch();
      items = _items(data);
    }
    if (turn != _turn) return;
    final wasActive = _active;
    _readMeta(data);
    final fresh = [
      for (final item in items)
        if (!_known.contains(item.id)) item,
    ];
    if (gone) {
      _known = {for (final item in items) item.id};
    } else {
      _known.addAll(fresh.map((item) => item.id));
    }
    if (fresh.isEmpty && !gone) {
      if (_active != wasActive) notifyListeners();
      return;
    }
    if (gone) _applyEdit();
    final kept = gone
        ? _doc.items.where((item) => item.id < 0 || _known.contains(item.id))
        : _doc.items;
    // What the Edit view shows now stays as it is; new messages go after it.
    if (!gone && _page == _pages.length - 1 && _editing) {
      _pages.add(_doc.items.length);
    }
    if (fresh.isNotEmpty) arrivals++;
    _show(_doc.withItems([...kept, ...fresh], store.colors));
    if (gone || !_editing) _resetEditor();
  }

  Future<void> _loadImageKeys() async {
    if (_askedForKeys ||
        !_doc.items.any((item) => logImageNeedsKey(item.message))) {
      return;
    }
    _askedForKeys = true;
    try {
      final keys = await _api.getJsonIfPresent('/api/logs/image-keys');
      if (keys is Map) {
        imageKeys = keys;
        notifyListeners();
      }
    } catch (_) {
      // Those images then show as text.
    }
  }

  // ── Import and the Edit view ──────────────────────────────────────────

  /// Shows a log file of another program instead. False when its format is
  /// unknown.
  bool importText(String text, String name) {
    final parsed = text.trim().isEmpty
        ? null
        : parseLogText(text, offsetMinutes);
    if (parsed == null) return false;
    _turn++;
    _poll?.cancel();
    _doc = const LogDocument();
    _open(parsed.items, head: parsed.head);
    importedName = name;
    notifyListeners();
    return true;
  }

  void clear() => update((_) => const LogDocument());

  String get text {
    _applyEdit();
    return logText(_doc.head, _doc.items, offsetMinutes);
  }

  /// First message of each page.
  List<int> _pages = [0];
  int _page = 0;
  bool _editing = false;

  /// The message before the page, to which text without a header belongs.
  LogItem? _before;
  String? _edit;
  Timer? _parse;

  int get page => _page;
  int get pageCount => _pages.length;

  /// Goes up when the Edit view has to show [pageText] anew.
  int editorRevision = 0;

  int get _pageEnd =>
      _page + 1 < _pages.length ? _pages[_page + 1] : _doc.items.length;

  String get pageText => logText(
    _page == 0 ? _doc.head : '',
    _doc.items.getRange(_pages[_page], _pageEnd),
    offsetMinutes,
  );

  /// The Edit view opens or closes.
  set editing(bool value) {
    _applyEdit();
    _editing = value;
    _resetEditor();
  }

  void _resetEditor() {
    final starts = [0];
    var length = 0;
    for (final (index, item) in _doc.items.indexed) {
      if (length > _pageLength) {
        starts.add(index);
        length = 0;
      }
      length += item.message.length + item.nickname.length + 40;
    }
    _pages = starts;
    openPage(math.min(_page, starts.length - 1));
  }

  void openPage(int page) {
    _applyEdit();
    _page = page;
    final start = _pages[page];
    _before = start == 0 ? null : _doc.items[start - 1];
    editorRevision++;
    notifyListeners();
  }

  /// The text of the page was edited; it is read once typing stops.
  void editPage(String text) {
    _edit = text;
    _parse?.cancel();
    _parse = Timer(_parseDelay, _applyEdit);
  }

  void _dropEdit() {
    _parse?.cancel();
    _edit = null;
  }

  void _applyEdit() {
    final text = _edit;
    _dropEdit();
    if (text == null) return;
    final parsed = text.trim().isEmpty
        ? (head: '', items: const <LogItem>[])
        : parseLogText(text, offsetMinutes) ??
              (head: text, items: const <LogItem>[]);
    final start = _pages[_page];
    final end = _pageEnd;
    final items = _doc.items;
    final lead = items.sublist(0, start);
    if (_before case final before?) {
      lead.last = parsed.head.trim().isEmpty
          ? before
          : before.copyWith(
              message: '${before.message}\n${parsed.head.trimRight()}',
            );
    }
    final edited = carryOver(
      items.sublist(start, end),
      parsed.items,
      lowestId: items.fold(0, (low, item) => math.min(low, item.id)),
    );
    for (var i = _page + 1; i < _pages.length; i++) {
      _pages[i] += edited.length - (end - start);
    }
    _show(
      _doc.withItems(
        [...lead, ...edited, ...items.getRange(end, items.length)],
        store.colors,
        head: _before == null ? parsed.head : null,
      ),
    );
  }
}
