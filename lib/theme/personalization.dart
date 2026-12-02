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
    this.surfaceOpacity = 1.0,
    this.frostBlur = 0.0,
    this.wallpaperPath = '',
    this.wallpaperOpacity = 0.42,
    this.wallpaperBlur = 4.0,
    this.fontScale = 1.06,
    this.fontPreset = 'builtin', // builtin | system | serif | mono | custom
    this.customFontName = '',
    this.customFontPath = '',
    this.customFontFamily = '',
    this.radiusScale = 1.0,
  });

  final int accentColorValue;
  final double surfaceOpacity;
  final double frostBlur;
  final String wallpaperPath;
  final double wallpaperOpacity;
  final double wallpaperBlur;
  final double fontScale;
  final String fontPreset;
  final String customFontName;
  final String customFontPath;
  final String customFontFamily;
  final double radiusScale;

  Color get accentColor => Color(accentColorValue);

  bool get hasWallpaper => wallpaperPath.isNotEmpty;

  bool get hasGlassEffect => frostBlur > 0.5 || surfaceOpacity < 0.995;

  PersonalizationConfig copyWith({
    int? accentColorValue,
    double? surfaceOpacity,
    double? frostBlur,
    String? wallpaperPath,
    double? wallpaperOpacity,
    double? wallpaperBlur,
    double? fontScale,
    String? fontPreset,
    String? customFontName,
    String? customFontPath,
    String? customFontFamily,
    double? radiusScale,
  }) {
    return PersonalizationConfig(
      accentColorValue: accentColorValue ?? this.accentColorValue,
      surfaceOpacity:
          (surfaceOpacity ?? this.surfaceOpacity).clamp(0.50, 1.0),
      frostBlur: (frostBlur ?? this.frostBlur).clamp(0.0, 30.0),
      wallpaperPath: wallpaperPath ?? this.wallpaperPath,
      wallpaperOpacity:
          (wallpaperOpacity ?? this.wallpaperOpacity).clamp(0.05, 1.0),
      wallpaperBlur: (wallpaperBlur ?? this.wallpaperBlur).clamp(0.0, 30.0),
      fontScale: (fontScale ?? this.fontScale).clamp(0.85, 1.30),
      fontPreset: fontPreset ?? this.fontPreset,
      customFontName: customFontName ?? this.customFontName,
      customFontPath: customFontPath ?? this.customFontPath,
      customFontFamily: customFontFamily ?? this.customFontFamily,
      radiusScale: (radiusScale ?? this.radiusScale).clamp(0.0, 2.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'accentColorValue': accentColorValue,
        'surfaceOpacity': surfaceOpacity,
        'frostBlur': frostBlur,
        'wallpaperPath': wallpaperPath,
        'wallpaperOpacity': wallpaperOpacity,
        'wallpaperBlur': wallpaperBlur,
        'fontScale': fontScale,
        'fontPreset': fontPreset,
        'customFontName': customFontName,
        'customFontPath': customFontPath,
        'customFontFamily': customFontFamily,
        'radiusScale': radiusScale,
      };

  String toJsonString() => jsonEncode(toJson());

  factory PersonalizationConfig.fromJson(Map<String, dynamic> json) {
    return PersonalizationConfig(
      accentColorValue:
          (json['accentColorValue'] as num?)?.toInt() ?? 0xFF5652E5,
      surfaceOpacity:
          ((json['surfaceOpacity'] as num?)?.toDouble() ?? 1.0).clamp(0.50, 1.0),
      frostBlur:
          ((json['frostBlur'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 30.0),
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
      radiusScale:
          ((json['radiusScale'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 2.0),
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
        other.surfaceOpacity == surfaceOpacity &&
        other.frostBlur == frostBlur &&
        other.wallpaperPath == wallpaperPath &&
        other.wallpaperOpacity == wallpaperOpacity &&
        other.wallpaperBlur == wallpaperBlur &&
        other.fontScale == fontScale &&
        other.fontPreset == fontPreset &&
        other.customFontName == customFontName &&
        other.customFontPath == customFontPath &&
        other.customFontFamily == customFontFamily &&
        other.radiusScale == radiusScale;
  }

  @override
  int get hashCode => Object.hash(
        accentColorValue,
        surfaceOpacity,
        frostBlur,
        wallpaperPath,
        wallpaperOpacity,
        wallpaperBlur,
        fontScale,
        fontPreset,
        customFontName,
        customFontPath,
        customFontFamily,
        radiusScale,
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
