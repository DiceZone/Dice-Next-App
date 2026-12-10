import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Connects the desktop settings panel to a second view on the same engine.
class DesktopWindows extends ChangeNotifier {
  DesktopWindows._(this.mainViewId, this._channel, {required this.isWindows}) {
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
  final bool isWindows;
  int? settingsViewId;
  Widget? settingsPage;
  Completer<void>? _closed;

  Future<void> get whenSettingsClosed => _closed?.future ?? Future.value();

  static Future<DesktopWindows?> initialize() async {
    if (kIsWeb) return null;
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    final channel = switch (defaultTargetPlatform) {
      TargetPlatform.windows => const MethodChannel(
        'zone.dice.dicenext/windows_settings',
      ),
      TargetPlatform.macOS => const MethodChannel(
        'zone.dice.dicenext/macos_windows',
      ),
      TargetPlatform.linux => const MethodChannel(
        'zone.dice.dicenext/linux_windows',
      ),
      _ => null,
    };
    if (channel == null) return null;
    try {
      final id = await channel.invokeMethod<int>(
        'mainViewId',
        isWindows ? PlatformDispatcher.instance.engineId : null,
      );
      return id == null
          ? null
          : DesktopWindows._(id, channel, isWindows: isWindows);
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
    final isNew = settingsViewId != id;
    if (isNew) {
      _closed?.complete();
      _closed = Completer<void>();
      settingsViewId = id;
      settingsPage = page;
    } else if (replacePage) {
      settingsPage = page;
    }
    notifyListeners();
    if (isWindows && isNew) {
      await WidgetsBinding.instance.endOfFrame;
      if (settingsViewId == id) {
        await _channel.invokeMethod<void>('presentSettings', id);
      }
    }
    return true;
  }

  Future<void> closeSettings() => _channel.invokeMethod<void>('closeSettings');

  /// Opens a native save panel attached to [viewId] on macOS.
  Future<String?> chooseSavePath(String filename, int viewId) =>
      _channel.invokeMethod<String>('chooseSavePath', {
        'filename': filename,
        'viewId': viewId,
      });

  Future<String?> pickSettingsFile({
    required int viewId,
    required String title,
    required List<String> extensions,
  }) => _channel.invokeMethod<String>('pickFile', [
    viewId,
    title,
    extensions.map((extension) => '*.$extension').join(';'),
  ]);

  void dragSettings(PointerEvent event) {
    if (isWindows) {
      if (event is PointerDownEvent) {
        unawaited(
          _channel.invokeMethod<void>('dragStart', [
            event.position.dx,
            event.position.dy,
          ]),
        );
      } else if (event is PointerMoveEvent) {
        unawaited(_channel.invokeMethod<void>('dragMove'));
      } else {
        unawaited(_channel.invokeMethod<void>('dragEnd'));
      }
    } else if (event is PointerDownEvent) {
      unawaited(_channel.invokeMethod<void>('beginSettingsDrag'));
    }
  }
}
