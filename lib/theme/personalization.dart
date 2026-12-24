import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';

/// Curated accent color swatches for the Personalization palette.
class AccentSwatch {
  const AccentSwatch(this.name, this.colorValue);

  final String name;
  final int colorValue;

  Color get color => Color(colorValue);
}

final List<AccentSwatch> presetAccentSwatches = [
  AccentSwatch(appTr('app_native.ui.personalization.s001'), 0xFF5652E5),
  AccentSwatch(appTr('app_native.ui.personalization.s002'), 0xFF2563EB),
  AccentSwatch(appTr('app_native.ui.personalization.s003'), 0xFF0891B2),
  AccentSwatch(appTr('app_native.ui.personalization.s004'), 0xFF10B981),
  AccentSwatch(appTr('app_native.ui.personalization.s005'), 0xFFF59E0B),
  AccentSwatch(appTr('app_native.ui.personalization.s006'), 0xFFEF4444),
  AccentSwatch(appTr('app_native.ui.personalization.s007'), 0xFFEC4899),
  AccentSwatch(appTr('app_native.ui.personalization.s008'), 0xFFF472B6),
  AccentSwatch(appTr('app_native.ui.personalization.s009'), 0xFF8B5CF6),
  AccentSwatch(appTr('app_native.ui.personalization.s010'), 0xFF475569),
];

/// Full user personalization configuration persisted locally in SharedPreferences.
@immutable
class PersonalizationConfig {
  const PersonalizationConfig({
    this.accentColorValue = 0xFF5652E5,
    this.wallpaperPath = '',
    this.wallpaperOpacity = 0.42,
    this.wallpaperBlur = 4.0,
    this.fontScale = 1.06,
    this.fontPreset = 'builtin', // builtin | system | serif | mono | custom
    this.customFontName = '',
    this.customFontPath = '',
    this.customFontFamily = '',
    this.scrollLongText = true,
    this.skinId = '',
    this.skinStill = false,
    this._radiusScale,
    this._windowRadiusScale,
  });

  // Read the local OS, even if this App is connected to a remote core.
  static final _windowsVersion =
      Platform.isWindows ? Platform.operatingSystemVersion : null;
  static final _defaultWindowScale = windowScaleFor(_windowsVersion);

  static double windowScaleFor(String? windowsVersion) {
    if (windowsVersion == null) return 1.0;
    // Dart reports e.g. "Windows 11 Pro" 10.0 (Build 22631).
    final build = int.tryParse(
      RegExp(r'\bBuild\s+(\d+)', caseSensitive: false)
              .firstMatch(windowsVersion)?.group(1) ??
          '',
    );
    final server = windowsVersion.toLowerCase().contains('server');
    if (build != null) return build >= (server ? 26100 : 22000) ? 0.7 : 0.0;
    final release = RegExp(r'Windows\s+(?:Server\s+)?(\d+)', caseSensitive: false)
        .firstMatch(windowsVersion);
    final version = int.tryParse(release?.group(1) ?? '') ?? 0;
    return version >= (server ? 2025 : 11) ? 0.7 : 0.0;
  }

  final int accentColorValue;
  final String wallpaperPath;
  final double wallpaperOpacity;
  final double wallpaperBlur;
  final double fontScale;
  final String fontPreset;
  final String customFontName;
  final String customFontPath;
  final String customFontFamily;

  /// Whether single-line text that does not fit scrolls after a pause.
  final bool scrollLongText;

  /// The active skin; empty for the App's own look.
  final String skinId;

  /// The animations of the active skin are stopped.
  final bool skinStill;
  final double? _radiusScale;
  final double? _windowRadiusScale;
  double get radiusScale => _radiusScale ?? (_windowsVersion == null ? 1.0 : 0.7);
  double get windowRadiusScale => _windowRadiusScale ?? _defaultWindowScale;

  Color get accentColor => Color(accentColorValue);

  bool get hasWallpaper => wallpaperPath.isNotEmpty;

  PersonalizationConfig copyWith({
    int? accentColorValue,
    String? wallpaperPath,
    double? wallpaperOpacity,
    double? wallpaperBlur,
    double? fontScale,
    String? fontPreset,
    String? customFontName,
    String? customFontPath,
    String? customFontFamily,
    bool? scrollLongText,
    String? skinId,
    bool? skinStill,
    double? radiusScale,
    double? windowRadiusScale,
  }) {
    return PersonalizationConfig(
      accentColorValue: accentColorValue ?? this.accentColorValue,
      wallpaperPath: wallpaperPath ?? this.wallpaperPath,
      wallpaperOpacity:
          (wallpaperOpacity ?? this.wallpaperOpacity).clamp(0.05, 1.0),
      wallpaperBlur: (wallpaperBlur ?? this.wallpaperBlur).clamp(0.0, 30.0),
      fontScale: (fontScale ?? this.fontScale).clamp(0.85, 1.30),
      fontPreset: fontPreset ?? this.fontPreset,
      customFontName: customFontName ?? this.customFontName,
      customFontPath: customFontPath ?? this.customFontPath,
      customFontFamily: customFontFamily ?? this.customFontFamily,
      scrollLongText: scrollLongText ?? this.scrollLongText,
      skinId: skinId ?? this.skinId,
      skinStill: skinStill ?? this.skinStill,
      radiusScale: (radiusScale ?? this.radiusScale).clamp(0.0, 2.0),
      windowRadiusScale:
          (windowRadiusScale ?? this.windowRadiusScale).clamp(0.0, 2.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'accentColorValue': accentColorValue,
        'wallpaperPath': wallpaperPath,
        'wallpaperOpacity': wallpaperOpacity,
        'wallpaperBlur': wallpaperBlur,
        'fontScale': fontScale,
        'fontPreset': fontPreset,
        'customFontName': customFontName,
        'customFontPath': customFontPath,
        'customFontFamily': customFontFamily,
        'scrollLongText': scrollLongText,
        'skinId': skinId,
        'skinStill': skinStill,
        'radiusScale': radiusScale,
        'windowRadiusScale': windowRadiusScale,
      };

  String toJsonString() => jsonEncode(toJson());

  factory PersonalizationConfig.fromJson(Map<String, dynamic> json) {
    final radiusScale = (json['radiusScale'] as num?)?.toDouble().clamp(0.0, 2.0);
    return PersonalizationConfig(
      accentColorValue:
          (json['accentColorValue'] as num?)?.toInt() ?? 0xFF5652E5,
      wallpaperPath: json['wallpaperPath']?.toString() ?? '',
      wallpaperOpacity:
          ((json['wallpaperOpacity'] as num?)?.toDouble() ?? 0.42)
              .clamp(0.05, 1.0),
      wallpaperBlur:
          ((json['wallpaperBlur'] as num?)?.toDouble() ?? 4.0).clamp(0.0, 30.0),
      fontScale:
          ((json['fontScale'] as num?)?.toDouble() ?? 1.06).clamp(0.85, 1.30),
      fontPreset: json['fontPreset']?.toString() ?? 'builtin',
      customFontName: json['customFontName']?.toString() ?? '',
      customFontPath: json['customFontPath']?.toString() ?? '',
      customFontFamily: json['customFontFamily']?.toString() ?? '',
      scrollLongText: json['scrollLongText'] != false,
      skinId: json['skinId']?.toString() ?? '',
      skinStill: json['skinStill'] == true,
      radiusScale: radiusScale,
      // Older profiles had one explicit scale for both components and windows.
      windowRadiusScale:
          (json['windowRadiusScale'] as num?)?.toDouble().clamp(0.0, 2.0) ??
          radiusScale,
    );
  }

  factory PersonalizationConfig.fromJsonString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PersonalizationConfig.fromJson(decoded);
      }
    } catch (_) {}
    return const PersonalizationConfig();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PersonalizationConfig &&
        other.accentColorValue == accentColorValue &&
        other.wallpaperPath == wallpaperPath &&
        other.wallpaperOpacity == wallpaperOpacity &&
        other.wallpaperBlur == wallpaperBlur &&
        other.fontScale == fontScale &&
        other.fontPreset == fontPreset &&
        other.customFontName == customFontName &&
        other.customFontPath == customFontPath &&
        other.customFontFamily == customFontFamily &&
        other.scrollLongText == scrollLongText &&
        other.skinId == skinId &&
        other.skinStill == skinStill &&
        other.radiusScale == radiusScale &&
        other.windowRadiusScale == windowRadiusScale;
  }

  @override
  int get hashCode => Object.hash(
        accentColorValue,
        wallpaperPath,
        wallpaperOpacity,
        wallpaperBlur,
        fontScale,
        fontPreset,
        customFontName,
        customFontPath,
        customFontFamily,
        scrollLongText,
        skinId,
        skinStill,
        radiusScale,
        windowRadiusScale,
      );
}

/// Manages local persistence and runtime registration (`FontLoader`) for
/// user-imported fonts and background wallpaper files.
class PersonalizationAssetStore {
  const PersonalizationAssetStore._();

  static final Set<String> _loadedFamilies = {};

  static Future<Directory?> _storageDir() async {
    if (kIsWeb) return null;
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    final basePath = home.isNotEmpty
        ? '$home/.dicenext-app/personalization'
        : '${Directory.systemTemp.path}/dicenext-app-personalization';
    try {
      final dir = Directory(basePath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      try {
        final fallback =
            Directory('${Directory.systemTemp.path}/dicenext-personalization');
        if (!await fallback.exists()) {
          await fallback.create(recursive: true);
        }
        return fallback;
      } catch (_) {
        return null;
      }
    }
  }

  static String _safeExt(String name, String fallback) {
    final idx = name.lastIndexOf('.');
    if (idx <= 0 || idx >= name.length - 1) return fallback;
    final ext = name.substring(idx + 1).toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
    return ext.isEmpty ? fallback : ext;
  }

  /// Copies an uploaded `.ttf`/`.otf` font locally and registers it live with
  /// Flutter's [FontLoader]. Returns `(savedPath, familyName)`.
  static Future<(String, String)> saveAndLoadFont({
    required String filename,
    required Uint8List bytes,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final family = 'DiceNextUserFont_$ts';
    String savedPath = '';

    final dir = await _storageDir();
    if (dir != null) {
      final ext = _safeExt(filename, 'ttf');
      final file = File('${dir.path}/font_$ts.$ext');
      await file.writeAsBytes(bytes, flush: true);
      savedPath = file.path;
    }

    await registerFontBytes(family: family, bytes: bytes);
    return (savedPath, family);
  }

  /// Registers raw font bytes under [family] for immediate rendering.
  static Future<void> registerFontBytes({
    required String family,
    required Uint8List bytes,
  }) async {
    if (family.isEmpty || _loadedFamilies.contains(family)) return;
    final loader = FontLoader(family);
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loadedFamilies.add(family);
  }

  /// Loads a previously persisted custom font from disk during app startup.
  static Future<bool> ensurePersistedFontLoaded(
    PersonalizationConfig config,
  ) async {
    if (kIsWeb ||
        config.fontPreset != 'custom' ||
        config.customFontPath.isEmpty ||
        config.customFontFamily.isEmpty) {
      return false;
    }
    if (_loadedFamilies.contains(config.customFontFamily)) return true;
    try {
      final file = File(config.customFontPath);
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return false;
      await registerFontBytes(family: config.customFontFamily, bytes: bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Copies a user-selected background image into local storage.
  static Future<String?> saveWallpaper({
    required String filename,
    required Uint8List bytes,
  }) async {
    final dir = await _storageDir();
    if (dir == null) return null;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = _safeExt(filename, 'png');
    final file = File('${dir.path}/wallpaper_$ts.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
