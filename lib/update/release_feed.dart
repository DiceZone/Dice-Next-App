import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Where a release comes from.
enum ReleaseSource {
  /// Standalone clients: `DiceZone/Dice-Next-App`.
  app,

  /// Packages of the App together with a core: `DiceZone/Dice-Next`.
  coreBundle,
}

class ReleaseAsset {
  const ReleaseAsset({
    required this.os,
    required this.arch,
    required this.name,
    required this.sha256,
    required this.size,
    required this.url,
  });

  final String os;
  final String arch;
  final String name;
  final String sha256;

  /// 0 when the manifest does not record it.
  final int size;
  final String url;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.build,
    required this.tag,
    required this.pageUrl,
    required this.assets,
  });

  final String version;

  /// Core build number; null for App releases.
  final int? build;
  final String tag;
  final String pageUrl;
  final List<ReleaseAsset> assets;

  ReleaseAsset? assetFor(String os, String arch) {
    for (final asset in assets) {
      if (asset.os == os && asset.arch == arch) return asset;
    }
    return null;
  }
}

class ReleaseFeedException implements Exception {
  const ReleaseFeedException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads release manifests and downloads assets, racing GitHub against the
/// same download mirrors the core uses (`assets/update-mirrors.json`).
class ReleaseFeed {
  ReleaseFeed({Future<List<String>> Function()? mirrors})
      : _mirrors = mirrors ?? _bundledMirrors;

  static const _appManifest =
      'https://github.com/DiceZone/Dice-Next-App/releases/latest/download/app-release-manifest.json';
  static const _coreManifest =
      'https://github.com/DiceZone/Dice-Next/releases/latest/download/update-manifest.json';
  static const _manifestLimit = 2 * 1024 * 1024;
  static const _assetLimit = 512 * 1024 * 1024;
  static final _safeName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
  static final _sha256 = RegExp(r'^[0-9a-f]{64}$');

  final Future<List<String>> Function() _mirrors;

  /// The prefix that answered the last manifest request first ('' = GitHub).
  String _preferred = '';

  static Future<List<String>> _bundledMirrors() async {
    try {
      final decoded = jsonDecode(
        await rootBundle.loadString('assets/update-mirrors.json'),
      );
      final list = decoded is Map ? decoded['mirrors'] : null;
      if (list is! List) return const [];
      return [
        for (final item in list)
          if (item is String && item.startsWith('https://'))
            item.replaceAll(RegExp(r'/+$'), ''),
      ];
    } catch (_) {
      return const [];
    }
  }

  static String _through(String prefix, String url) =>
      prefix.isEmpty ? url : '$prefix/$url';

  Future<ReleaseInfo> latest(ReleaseSource source) async {
    final url = source == ReleaseSource.app ? _appManifest : _coreManifest;
    final prefixes = ['', ...await _mirrors()];
    final clients = <HttpClient>[];
    final done = Completer<ReleaseInfo>();
    var pending = prefixes.length;
    Object? lastError;
    for (final prefix in prefixes) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      clients.add(client);
      () async {
        try {
          final body = await _get(client, _through(prefix, url), _manifestLimit)
              .timeout(const Duration(seconds: 20));
          final info = _parse(source, utf8.decode(body));
          if (!done.isCompleted) {
            _preferred = prefix;
            done.complete(info);
          }
        } catch (e) {
          lastError = e;
        } finally {
          pending--;
          if (pending == 0 && !done.isCompleted) {
            done.completeError(
              ReleaseFeedException('cannot read the release manifest: $lastError'),
            );
          }
        }
      }();
    }
    try {
      return await done.future;
    } finally {
      for (final client in clients) {
        client.close(force: true);
      }
    }
  }

  ReleaseInfo _parse(ReleaseSource source, String body) {
    final root = jsonDecode(body);
    if (root is! Map || root['schema'] != 1) {
      throw const ReleaseFeedException('unknown release manifest format');
    }
    final version = root['version'];
    if (version is! String || parseVersion(version) == null) {
      throw const ReleaseFeedException('release manifest has no version');
    }
    final String tag;
    final String repository;
    final List rawAssets;
    final int? build;
    if (source == ReleaseSource.app) {
      repository = 'DiceZone/Dice-Next-App';
      tag = 'v$version';
      build = null;
      rawAssets = root['assets'] is List ? root['assets'] as List : const [];
    } else {
      repository = 'DiceZone/Dice-Next';
      final rawTag = root['tag'];
      final rawBuild = root['build'];
      if (rawTag is! String || !_safeName.hasMatch(rawTag) || rawBuild is! int) {
        throw const ReleaseFeedException('release manifest has no tag');
      }
      tag = rawTag;
      build = rawBuild;
      rawAssets = root['app_bundle_assets'] is List
          ? root['app_bundle_assets'] as List
          : const [];
    }
    final assets = <ReleaseAsset>[];
    for (final item in rawAssets) {
      if (item is! Map) continue;
      final os = item['os'], arch = item['arch'], name = item['name'];
      final sha = item['sha256'], size = item['size'];
      if (os is! String || arch is! String || name is! String || sha is! String) {
        continue;
      }
      if (!_safeName.hasMatch(name) || !_sha256.hasMatch(sha)) continue;
      assets.add(ReleaseAsset(
        os: os,
        arch: arch,
        name: name,
        sha256: sha,
        size: size is int && size > 0 ? size : 0,
        url: 'https://github.com/$repository/releases/download/$tag/$name',
      ));
    }
    return ReleaseInfo(
      version: version,
      build: build,
      tag: tag,
      pageUrl: 'https://github.com/$repository/releases/tag/$tag',
      assets: assets,
    );
  }

  /// Downloads [asset] into [target] and checks its SHA-256. Tries the source
  /// that answered the manifest first, then the others in order.
  Future<void> download(
    ReleaseAsset asset,
    File target, {
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final prefixes = ['', ...await _mirrors()];
    prefixes
      ..remove(_preferred)
      ..insert(0, _preferred);
    Object? lastError;
    for (final prefix in prefixes) {
      if (cancelled?.call() == true) throw const ReleaseFeedException('cancelled');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        await _downloadOnce(client, _through(prefix, asset.url), asset, target,
            onProgress, cancelled);
        return;
      } catch (e) {
        if (e is ReleaseFeedException && e.message == 'cancelled') rethrow;
        // A checksum mismatch says more than a mirror that could not be reached.
        final previous = lastError;
        if (!(previous is ReleaseFeedException && previous.message == 'checksum mismatch')) {
          lastError = e;
        }
      } finally {
        client.close(force: true);
      }
    }
    throw ReleaseFeedException('download failed: $lastError');
  }

  Future<void> _downloadOnce(
    HttpClient client,
    String url,
    ReleaseAsset asset,
    File target,
    void Function(int, int)? onProgress,
    bool Function()? cancelled,
  ) async {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw ReleaseFeedException('HTTP ${response.statusCode}');
    }
    final total = asset.size > 0
        ? asset.size
        : (response.contentLength > 0 ? response.contentLength : 0);
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    final sink = target.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (cancelled?.call() == true) throw const ReleaseFeedException('cancelled');
        received += chunk.length;
        if (received > _assetLimit || (asset.size > 0 && received > asset.size)) {
          throw const ReleaseFeedException('download is larger than expected');
        }
        hasher.add(chunk);
        sink.add(chunk);
        onProgress?.call(received, total);
      }
    } finally {
      await sink.close();
    }
    hasher.close();
    if (digest.value.toString() != asset.sha256) {
      await target.delete();
      throw const ReleaseFeedException('checksum mismatch');
    }
  }

  static Future<List<int>> _get(HttpClient client, String url, int limit) async {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw ReleaseFeedException('HTTP ${response.statusCode}');
    }
    final body = <int>[];
    await for (final chunk in response) {
      body.addAll(chunk);
      if (body.length > limit) throw const ReleaseFeedException('response too large');
    }
    return body;
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// `1.2.3` → [1, 2, 3]; null when [text] is not a plain version.
List<int>? parseVersion(String text) {
  final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(text.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
}

/// Whether [candidate] is a later version than [current].
bool isNewerVersion(String candidate, String current) {
  final a = parseVersion(candidate), b = parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}
