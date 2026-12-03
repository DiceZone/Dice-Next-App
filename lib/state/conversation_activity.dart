import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Which conversations have recent activity, plus the user's pins,
/// dismissed ("deleted") conversations and read marks for the chat list.
///
/// Pins and dismissals are local to this device. Dismissing only hides the
/// conversation window; it reappears when a message newer than the dismissal
/// arrives, the way QQ treats a deleted chat.
class ConversationActivity {
  ConversationActivity({String? adapterId}) : _adapterId = adapterId;

  static const _pinnedKey = 'chat.active.pinned';
  static const _dismissedKey = 'chat.active.dismissed';
  static const _readKey = 'chat.active.read';
  static const _unreadSinceKey = 'chat.active.unread_since';

  final String? _adapterId;

  String _key(String key) => _adapterId == null ? key : '$key.$_adapterId';

  final Map<String, int> _at = {};
  final Map<String, String> _preview = {};
  final Set<String> _pinned = {};
  final Map<String, int> _dismissedAt = {};
  final Map<String, List<int>> _incoming = {};
  final Map<String, int> _readAt = {};
  int _unreadSince = 0;
  SharedPreferences? _prefs;

  Future<void> load() async {
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      _pinned
        ..clear()
        ..addAll(prefs.getStringList(_key(_pinnedKey)) ?? const []);
      final raw = prefs.getString(_key(_dismissedKey));
      _dismissedAt.clear();
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _dismissedAt['$k'] = v.toInt();
          });
        }
      }
      final read = prefs.getString(_key(_readKey));
      _readAt.clear();
      if (read != null) {
        final decoded = jsonDecode(read);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _readAt['$k'] = v.toInt();
          });
        }
      }
      // Messages from before the first run are not counted as unread.
      _unreadSince = prefs.getInt(_key(_unreadSinceKey)) ?? 0;
      if (_unreadSince == 0) {
        _unreadSince = _nowSeconds();
        await prefs.setInt(_key(_unreadSinceKey), _unreadSince);
      }
    } catch (_) {
      // Preferences unavailable: pins and dismissals only last this session.
    }
  }

  /// Records activity for [roomId] at [epochSeconds]; keeps the newest one.
  void note(String roomId, int epochSeconds, [String? preview]) {
    if (epochSeconds <= 0) return;
    final current = _at[roomId] ?? 0;
    if (epochSeconds >= current) {
      _at[roomId] = epochSeconds;
      if (preview != null && preview.isNotEmpty) _preview[roomId] = preview;
    }
  }

  /// The core's latest message for [roomId]: replaces the preview even when
  /// the time is unchanged (switching bot accounts changes what is seen).
  void setLatest(String roomId, int epochSeconds, String preview) {
    if (epochSeconds <= 0) return;
    if (epochSeconds >= (_at[roomId] ?? 0)) _at[roomId] = epochSeconds;
    if (preview.isNotEmpty) _preview[roomId] = preview;
  }

  /// Arrival times (unix seconds) of [roomId]'s recent incoming messages.
  void setIncoming(String roomId, List<int> times) => _incoming[roomId] = times;

  /// Incoming messages newer than the last time [roomId] was read.
  int unread(String roomId) {
    final times = _incoming[roomId];
    if (times == null || times.isEmpty) return 0;
    final since = (_readAt[roomId] ?? 0) > _unreadSince
        ? _readAt[roomId]!
        : _unreadSince;
    return times.where((t) => t > since).length;
  }

  /// Marks everything [roomId] has received so far as read.
  Future<void> markRead(String roomId) async {
    final times = _incoming[roomId];
    var newest = _at[roomId] ?? 0;
    if (times != null) {
      for (final t in times) {
        if (t > newest) newest = t;
      }
    }
    if (newest <= (_readAt[roomId] ?? 0)) return;
    _readAt[roomId] = newest;
    await _prefs?.setString(_key(_readKey), jsonEncode(_readAt));
  }

  int lastAt(String roomId) => _at[roomId] ?? 0;
  String? preview(String roomId) => _preview[roomId];
  bool isPinned(String roomId) => _pinned.contains(roomId);

  /// Shown in the Active tab: pinned, or active after any dismissal.
  bool isActive(String roomId) {
    if (_pinned.contains(roomId)) return true;
    final at = _at[roomId] ?? 0;
    return at > 0 && at > (_dismissedAt[roomId] ?? 0);
  }

  /// Pinned first, then most recent activity first.
  int compare(String a, String b) {
    final pa = _pinned.contains(a), pb = _pinned.contains(b);
    if (pa != pb) return pa ? -1 : 1;
    return (_at[b] ?? 0).compareTo(_at[a] ?? 0);
  }

  Future<void> togglePin(String roomId) async {
    if (!_pinned.remove(roomId)) _pinned.add(roomId);
    await _prefs?.setStringList(_key(_pinnedKey), _pinned.toList());
  }

  Future<void> dismiss(String roomId) async {
    _pinned.remove(roomId);
    final now = _nowSeconds();
    _dismissedAt[roomId] = (_at[roomId] ?? 0) > now ? _at[roomId]! : now;
    await _prefs?.setStringList(_key(_pinnedKey), _pinned.toList());
    await _prefs?.setString(_key(_dismissedKey), jsonEncode(_dismissedAt));
  }

  static int _nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// Unix seconds from a number (seconds or milliseconds) or a date string
  /// such as "2026-12-02 08:30:00" or "2026-12-02". Null when unreadable.
  static int? parseTime(Object? raw) {
    if (raw == null) return null;
    if (raw is num) {
      final n = raw.toInt();
      if (n <= 0) return null;
      return n > 100000000000 ? n ~/ 1000 : n;
    }
    final text = '$raw'.trim();
    if (text.isEmpty) return null;
    final asNumber = int.tryParse(text);
    if (asNumber != null) return parseTime(asNumber);
    final parsed = DateTime.tryParse(text.replaceFirst(' ', 'T'));
    return parsed == null ? null : parsed.millisecondsSinceEpoch ~/ 1000;
  }
}
