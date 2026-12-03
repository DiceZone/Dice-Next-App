import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Connects the settings panel to a second view on the same Flutter engine
/// on macOS and Linux.
class MacOsWindows extends ChangeNotifier {
  MacOsWindows._(this.mainViewId, this._channel) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'settingsClosed' && call.arguments == settingsViewId) {
        _closed?.complete();
        _closed = null;
        settingsViewId = null;
        settingsPage = null;
        notifyListeners();
      }
    });
  }

  final MethodChannel _channel;

  final int mainViewId;
  int? settingsViewId;
  Widget? settingsPage;
  Completer<void>? _closed;

  Future<void> get whenSettingsClosed => _closed?.future ?? Future.value();

  static Future<MacOsWindows?> initialize() async {
    if (kIsWeb) return null;
    final channel = switch (defaultTargetPlatform) {
      TargetPlatform.macOS => const MethodChannel('zone.dice.dicenext/macos_windows'),
      TargetPlatform.linux => const MethodChannel('zone.dice.dicenext/linux_windows'),
      _ => null,
    };
    if (channel == null) return null;
    try {
      final id = await channel.invokeMethod<int>('mainViewId');
      return id == null ? null : MacOsWindows._(id, channel);
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> showSettings({
    required String title,
    required Widget page,
    required bool replacePage,
  }) async {
    final id = await _channel.invokeMethod<int>('openSettings', title);
    if (id == null) return false;
    if (settingsViewId != id) {
      _closed?.complete();
      _closed = Completer<void>();
      settingsViewId = id;
      settingsPage = page;
    } else if (replacePage) {
      settingsPage = page;
    }
    notifyListeners();
    return true;
  }

  Future<void> closeSettings() => _channel.invokeMethod<void>('closeSettings');

  void beginSettingsDrag() =>
      unawaited(_channel.invokeMethod<void>('beginSettingsDrag'));
}
