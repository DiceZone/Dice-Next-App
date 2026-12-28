import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'log_message.dart';

/// What the log viewer keeps on this device: display options, character
/// colours by name and uploaded avatars by account.
class LogViewerStore {
  LogViewerStore(this._prefs);

  final SharedPreferences _prefs;

  static const _optionsKey = 'log_viewer.options';
  static const _colorsKey = 'log_viewer.colors';
  static const _avatarsKey = 'log_viewer.avatars';
  static const _colorLimit = 1000;

  Map<String, dynamic> _map(String key) {
    try {
      final saved = jsonDecode(_prefs.getString(key) ?? '{}');
      return saved is Map<String, dynamic> ? saved : {};
    } on FormatException {
      return {};
    }
  }

  late final Set<LogOption> options = () {
    final saved = _map(_optionsKey);
    return {
      for (final option in LogOption.values)
        if (saved[option.name] ?? option.initial case true) option,
    };
  }();

  void setOption(LogOption option, bool on) {
    on ? options.add(option) : options.remove(option);
    _prefs.setString(
      _optionsKey,
      jsonEncode({
        for (final option in LogOption.values)
          option.name: options.contains(option),
      }),
    );
  }

  /// 0xRRGGBB by name, so that a character looks the same in every log.
  late final Map<String, int> colors = {
    for (final MapEntry(:key, :value) in _map(_colorsKey).entries)
      if (value is int) key: value & 0xFFFFFF,
  };
  late int _savedColors = colors.length;

  /// Saves [colors]; without [changed], only when names were added.
  void saveColors({bool changed = false}) {
    if (!changed && colors.length == _savedColors) return;
    _savedColors = colors.length;
    final skip = colors.length > _colorLimit ? colors.length - _colorLimit : 0;
    _prefs.setString(
      _colorsKey,
      jsonEncode(Map.fromEntries(colors.entries.skip(skip))),
    );
  }

  late final Map<String, Uint8List> avatars = {
    for (final MapEntry(:key, :value) in _map(_avatarsKey).entries)
      if (value is String) key: ?_decode(value),
  };

  static Uint8List? _decode(String value) {
    try {
      return base64Decode(value);
    } on FormatException {
      return null;
    }
  }

  /// Null restores the default avatar. False when it could not be saved.
  Future<bool> setAvatar(String account, Uint8List? image) {
    image == null ? avatars.remove(account) : avatars[account] = image;
    return _prefs.setString(
      _avatarsKey,
      jsonEncode({
        for (final MapEntry(:key, :value) in avatars.entries)
          key: base64Encode(value),
      }),
    );
  }
}
