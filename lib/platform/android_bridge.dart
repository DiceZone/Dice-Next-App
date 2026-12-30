import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidCoreInfo {
  const AndroidCoreInfo({
    required this.nativeAvailable,
    required this.coreRunning,
    required this.ignoringBatteryOptimizations,
    this.autostart = false,
    this.autostartDetectable = false,
    this.background = false,
    this.backgroundDetectable = false,
    this.notificationsEnabled = true,
    this.vendor = 'other',
    this.panelUrl,
    this.filesDir,
  });

  final bool nativeAvailable;
  final bool coreRunning;
  final bool ignoringBatteryOptimizations;
  final bool autostart;
  final bool autostartDetectable;
  final bool background;
  final bool backgroundDetectable;
  final bool notificationsEnabled;
  final String vendor;
  final String? panelUrl;
  final String? filesDir;
}

/// MethodChannel bridge to Android native CoreService, AssetPack, and keepalive
/// helpers (`zone.dice.dicenext/core`). Safe no-op on non-Android platforms.
class AndroidBridge {
  const AndroidBridge._();

  static const MethodChannel _channel = MethodChannel('zone.dice.dicenext/core');

  @visibleForTesting
  static bool? debugIsAndroid;

  static bool get isAndroid =>
      debugIsAndroid ?? (!kIsWeb && Platform.isAndroid);

  static Future<String> errorLogDirectory() async {
    final path = await _channel.invokeMethod<String>('errorLogDirectory');
    if (path == null || path.isEmpty) {
      throw const FileSystemException('Error log directory is unavailable');
    }
    return path;
  }

  static Future<bool> saveDocument(String filename, Uint8List bytes) async {
    return await _channel.invokeMethod<bool>('saveDocument', {
          'filename': filename,
          'bytes': bytes,
        }) ==
        true;
  }

  static Future<List<String>> pickChatPhotos({required int limit, bool camera = false}) async {
    return await _channel.invokeListMethod<String>('pickChatPhotos', {
      'camera': camera,
      'limit': limit,
    }) ?? const [];
  }


  static void setOpenRouteHandler(void Function(String route)? handler) {
    if (!isAndroid) return;
    if (handler == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openRoute') {
        final route = call.arguments?.toString();
        if (route != null && route.isNotEmpty) {
          handler(route);
        }
      }
    });
  }

  /// Opens the system installer for a downloaded update of this App. The APK
  /// must be in `filesDir/updates/pending`. Returns an error message, or ''.
  static Future<String> installUpdate(String path) async {
    if (!isAndroid) return 'not Android';
    return await _channel.invokeMethod<String>('installUpdate', {'path': path}) ?? '';
  }

  /// Reads the status of [core], optionally skipping keep-alive settings checks.
  static Future<AndroidCoreInfo?> getCoreInfo({
    bool lifecycleOnly = false,
    String core = 'main',
  }) async {
    if (!isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getCoreInfo',
        {'lifecycleOnly': lifecycleOnly, 'core': core},
      );
      if (raw == null) return null;
      return AndroidCoreInfo(
        nativeAvailable: raw['nativeAvailable'] == true,
        coreRunning: raw['coreRunning'] == true,
        ignoringBatteryOptimizations:
            raw['ignoringBatteryOptimizations'] == true,
        autostart: raw['autostart'] == true,
        autostartDetectable: raw['autostartDetectable'] == true,
        background: raw['background'] == true,
        backgroundDetectable: raw['backgroundDetectable'] == true,
        notificationsEnabled: raw['notificationsEnabled'] != false,
        vendor: raw['vendor']?.toString() ?? 'other',
        panelUrl: raw['panelUrl'] as String?,
        filesDir: raw['filesDir'] as String?,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Starts the cores that are set to start with the App. False when this App
  /// contains no core.
  static Future<bool> ensureCoreStarted() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('ensureCoreStarted');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Starts the service of [core] and keeps it alive from now on.
  static Future<bool> startCore(String core) => _controlCore('startCore', core);

  /// Gracefully stops the service of [core]. The watchdog leaves it stopped.
  static Future<bool> stopCore(String core) => _controlCore('stopCore', core);

  /// Gracefully stops the service process of [core] (if running) and launches a
  /// fresh instance without affecting the Flutter UI process.
  static Future<bool> restartCore(String core) =>
      _controlCore('restartCore', core);

  static Future<bool> _controlCore(String method, String core) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(method, {'core': core}) == true;
    } catch (_) {
      return false;
    }
  }

  /// Cancels the keep-alive watchdog, stops the core services that are
  /// running, removes the task from recents, and terminates the Android app.
  static Future<bool> quitApp() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('quitApp');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openKeepAliveItem(String id, {bool force = true}) async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openKeepAliveItem', {
        'id': id,
        'force': force,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotificationPermission() async {
    if (!isAndroid) return false;
    try {
      final ok =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openNotificationSettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openNotificationSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel
          .invokeMethod<bool>('requestIgnoreBatteryOptimizations');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openBatterySettings() async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openBatterySettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openExternalUrl(String url) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openExternalUrl', {'url': url});
    } catch (_) {}
  }
}
