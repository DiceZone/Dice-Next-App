import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Platform helpers for core URL discovery and opening external links/WebUI.
class CoreDiscovery {
  const CoreDiscovery._();

  static const String defaultCoreUrl = 'http://127.0.0.1:18088';

  static bool get isDesktopPlatform =>
      !kIsWeb &&
      (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  static String currentPlatformLabel() {
    if (kIsWeb) return 'Web';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return Platform.operatingSystem;
  }

  static bool isValidCoreUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    return (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Normalizes user-entered core addresses (auto-prepending `http://` when no
  /// scheme is written, e.g. `192.168.1.10:18088` -> `http://192.168.1.10:18088`).
  static String normalizeUserCoreUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.contains('://')) {
      return 'http://$trimmed';
    }
    return trimmed;
  }

  static String? get unixBundledCoreUrl {
    if (kIsWeb || !(Platform.isLinux || Platform.isMacOS)) return null;
    final raw = Platform.environment['DICENEXT_BUNDLED_CORE_URL'];
    if (raw == null || !isValidCoreUrl(raw)) return null;
    final uri = Uri.parse(raw);
    return {'127.0.0.1', '::1', 'localhost'}.contains(uri.host) ? raw : null;
  }

  /// Reads `.panel-url` if present in a given directory (used on Android
  /// `filesDir` and future desktop launcher integration).
  static Future<String?> readPanelUrlFile(String directoryPath) async {
    try {
      final file = File('$directoryPath/.panel-url');
      if (!await file.exists()) return null;
      final content = (await file.readAsString()).trim();
      if (isValidCoreUrl(content)) return content;
    } catch (_) {}
    return null;
  }

  static Future<bool> openInExternalBrowser(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
