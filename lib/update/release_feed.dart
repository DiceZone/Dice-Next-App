import 'dart:async';
import 'dart:collection';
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
  const ReleaseFeedException(this.message, {this.browserUrl});
  final String message;
  final Uri? browserUrl;
  @override
  String toString() => message;
}

/// Download sources from `assets/update-mirrors.json` (shared with the core).
class MirrorConfig {
  const MirrorConfig({this.official = '', this.mirrors = const []});

  /// DiceZone's own mirror. Trusted for manifests; packages come from it only
  /// after GitHub and every third-party mirror failed, in parallel ranges.
  final String official;

  /// Third-party GitHub proxies. Their manifests are used only when neither
  /// GitHub nor the official mirror answers, as they decide the SHA-256.
  final List<String> mirrors;
}

class _Source {
  const _Source(this.prefix, {this.trusted = false, this.delay = Duration.zero});
  final String prefix;
  final bool trusted;
  final Duration delay;
}

/// Reads release manifests and downloads assets, racing GitHub against the
/// same download mirrors the core uses (`assets/update-mirrors.json`).
class ReleaseFeed {
  /// [github] is put before GitHub URLs; tests point it at a local server.
  ReleaseFeed({
    Future<MirrorConfig> Function()? mirrors,
    this.github = '',
    this.slowWindow = const Duration(seconds: 30),
    this.slowEta = const Duration(minutes: 5),
    this.probeTime = const Duration(seconds: 5),
  }) : _mirrors = mirrors ?? _bundledMirrors;

  /// While another source is left to try, a download is given up when its
  /// speed over the last [slowWindow] would need longer than [slowEta] to
  /// finish the package (same rule as the core's updater).
  final Duration slowWindow;
  final Duration slowEta;

  /// The longest that comparing the sources before a download may take.
  final Duration probeTime;

  /// The official mirror's CDN caps each connection (5 Mbit/s); more
  /// parallel connections than this get the address rate-limited.
  static const officialSegments = 8;

  /// Lets GitHub answer first so the official mirror serves manifests only to
  /// those who cannot reach GitHub; skipped as soon as GitHub has failed.
  static const _officialHeadStart = Duration(milliseconds: 2500);

  static const _appManifest =
      'https://github.com/DiceZone/Dice-Next-App/releases/latest/download/app-release-manifest.json';
  static const _coreManifest =
      'https://github.com/DiceZone/Dice-Next/releases/latest/download/update-manifest.json';
  static const _manifestLimit = 2 * 1024 * 1024;
  static const _maxMirrors = 16;
  static const _probeBytes = 1024 * 1024;
  static const _assetLimit = 512 * 1024 * 1024;
  static final _safeName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
  static final _sha256 = RegExp(r'^[0-9a-f]{64}$');

  final Future<MirrorConfig> Function() _mirrors;
  /// Prefix for direct GitHub access ('' = github.com itself).
  final String github;

  /// The prefix whose manifest was used last ('' = GitHub).
  String _preferred = '';

  /// Human-readable label of the source that served the last manifest or asset.
  String _lastSourceLabel = '';
  String get lastSourceLabel => _lastSourceLabel;

  static String cleanCustomMirror(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
      return trimmed;
    }
    return '';
  }

  static Future<MirrorConfig> _bundledMirrors() async {
    String clean(Object? item) => item is String && item.startsWith('https://')
        ? item.replaceAll(RegExp(r'/+$'), '')
        : '';
    try {
      final decoded = jsonDecode(
        await rootBundle.loadString('assets/update-mirrors.json'),
      );
      if (decoded is! Map) return const MirrorConfig();
      final list = decoded['mirrors'];
      return MirrorConfig(
        official: clean(decoded['official']),
        mirrors: [
          if (list is List)
            for (final item in list)
              if (clean(item).isNotEmpty) clean(item),
        ],
      );
    } catch (_) {
      return const MirrorConfig();
    }
  }

  /// The third-party mirrors to download from. The official mirror maintains
  /// and regularly ranks them; the bundled list is used when that cannot be
  /// read.
  static Future<List<String>> _rankedMirrors(MirrorConfig config) async {
    if (config.official.isEmpty) return config.mirrors;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final body = await _get(client, '${config.official}/update-mirrors.json', 64 * 1024)
          .timeout(const Duration(seconds: 4));
      final root = jsonDecode(utf8.decode(body));
      final list = root is Map && root['schema'] == 1 ? root['mirrors'] : null;
      // A list read over HTTPS may only name HTTPS mirrors.
      final schemes = {'https', Uri.parse(config.official).scheme};
      final ranked = <String>{
        if (list is List)
          for (final item in list)
            if (item is String && schemes.contains(Uri.tryParse(item)?.scheme) &&
                Uri.parse(item).host.isNotEmpty)
              item.replaceAll(RegExp(r'/+$'), ''),
      };
      return ranked.isEmpty ? config.mirrors : ranked.take(_maxMirrors).toList();
    } catch (_) {
      return config.mirrors;
    } finally {
      client.close(force: true);
    }
  }

  /// Orders [prefixes] by how fast they deliver the start of [asset] from
  /// here and now, which the ranking made elsewhere cannot tell. All are tried
  /// at once until one has delivered [_probeBytes] or [probeTime] is over;
  /// those that delivered nothing stay in their order at the end.
  Future<List<String>> _fastestFirst(List<String> prefixes, ReleaseAsset asset) async {
    if (prefixes.length < 2 || asset.size < 4 * _probeBytes) return prefixes;
    final received = List<int>.filled(prefixes.length, 0);
    final clients = [
      for (final _ in prefixes) HttpClient()..connectionTimeout = probeTime,
    ];
    final over = Completer<void>();
    void finish() {
      if (!over.isCompleted) over.complete();
    }

    Future<void> probe(int i) async {
      try {
        final request =
            await clients[i].getUrl(Uri.parse(_through(prefixes[i], asset.url)));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${_probeBytes - 1}');
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok &&
            response.statusCode != HttpStatus.partialContent) {
          return;
        }
        await for (final chunk in response) {
          if (over.isCompleted) return;
          received[i] += chunk.length;
          if (received[i] >= _probeBytes) return finish();
        }
        received[i] = 0; // Shorter than the package: an error page.
      } catch (_) {
        if (!over.isCompleted) received[i] = 0;
      }
    }

    final timer = Timer(probeTime, finish);
    unawaited(Future.wait([for (var i = 0; i < prefixes.length; i++) probe(i)])
        .then((_) => finish()));
    await over.future;
    timer.cancel();
    final speeds = [...received];
    for (final client in clients) {
      client.close(force: true);
    }
    final order = [for (var i = 0; i < prefixes.length; i++) i]
      ..sort((a, b) => speeds[a] != speeds[b] ? speeds[b] - speeds[a] : a - b);
    return [for (final i in order) prefixes[i]];
  }

  static String _label(String prefix) =>
      prefix.isEmpty ? 'GitHub' : (Uri.tryParse(prefix)?.host ?? prefix);

  static String _through(String prefix, String url) =>
      prefix.isEmpty ? url : '$prefix/$url';

  static Uri? browserDownloadUrl(String assetUrl, String prefix) {
    final asset = Uri.tryParse(assetUrl);
    if (asset == null || asset.scheme != 'https' || asset.host != 'github.com' ||
        asset.userInfo.isNotEmpty || asset.hasQuery || asset.hasFragment) {
      return null;
    }
    final base = prefix.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return asset;
    final mirror = Uri.tryParse(base);
    if (mirror == null || !{'https', 'http'}.contains(mirror.scheme) ||
        mirror.host.isEmpty || mirror.userInfo.isNotEmpty ||
        mirror.hasQuery || mirror.hasFragment) {
      return null;
    }
    return Uri.tryParse(_through(base, assetUrl));
  }

  Future<Uri?> coreBrowserDownload({
    required String tag,
    required String name,
    required String source,
    required String customMirror,
  }) async {
    if (!_safeName.hasMatch(tag) || !_safeName.hasMatch(name)) return null;
    final url = 'https://github.com/DiceZone/Dice-Next/releases/download/$tag/$name';
    if (source == 'direct') return browserDownloadUrl(url, github);
    if (source == 'custom') {
      final prefix = cleanCustomMirror(customMirror);
      return prefix.isEmpty ? null : browserDownloadUrl(url, prefix);
    }
    final config = await _mirrors();
    final prefix = config.official.isNotEmpty
        ? config.official
        : config.mirrors.firstOrNull;
    if (source == 'mirror' && prefix == null) return null;
    return browserDownloadUrl(url, prefix ?? github);
  }

  Future<ReleaseInfo> latest(
    ReleaseSource source, {
    String sourceMode = 'auto',
    String customMirror = '',
  }) async {
    final url = source == ReleaseSource.app ? _appManifest : _coreManifest;
    final config = await _mirrors();
    final List<_Source> sources;
    switch (sourceMode) {
      case 'direct':
        sources = [_Source(github, trusted: true)];
      case 'mirror':
        sources = [
          if (config.official.isNotEmpty)
            _Source(config.official, trusted: true),
          for (final mirror in config.mirrors) _Source(mirror),
        ];
        if (sources.isEmpty) {
          throw const ReleaseFeedException('no mirror sources configured');
        }
      case 'custom':
        final custom = cleanCustomMirror(customMirror);
        if (custom.isEmpty) {
          throw const ReleaseFeedException('custom mirror URL is empty or invalid');
        }
        sources = [_Source(custom, trusted: true)];
      default:
        sources = <_Source>[
          _Source(github, trusted: true),
          if (config.official.isNotEmpty)
            _Source(config.official, trusted: true, delay: _officialHeadStart),
          for (final mirror in config.mirrors) _Source(mirror),
        ];
    }
    final clients = <HttpClient>[];
    final done = Completer<ReleaseInfo>();
    final stop = Completer<void>();
    final githubFailed = Completer<void>();
    final errors = List<String?>.filled(sources.length, null);
    var pending = sources.length;
    var trustedPending = sources.where((s) => s.trusted).length;
    ReleaseInfo? thirdParty;
    var thirdPartyPrefix = '';

    void settle() {
      if (done.isCompleted) return;
      if (trustedPending == 0 && thirdParty != null) {
        _preferred = thirdPartyPrefix;
        _lastSourceLabel = _label(_preferred);
        done.complete(thirdParty);
      } else if (pending == 0) {
        final details = [
          for (var i = 0; i < sources.length; i++)
            if (errors[i] != null) '${_label(sources[i].prefix)}: ${errors[i]}',
        ].join('\n');
        done.completeError(
          ReleaseFeedException('cannot read the release manifest:\n$details'),
        );
      }
    }

    for (var i = 0; i < sources.length; i++) {
      final item = sources[i];
      () async {
        try {
          if (item.delay > Duration.zero) {
            await Future.any([
              Future<void>.delayed(item.delay),
              githubFailed.future,
              stop.future,
            ]);
          }
          if (stop.isCompleted) {
            errors[i] = 'not needed';
            return;
          }
          final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
          clients.add(client);
          final body = await _get(client, _through(item.prefix, url), _manifestLimit)
              .timeout(const Duration(seconds: 20));
          final info = _parse(source, utf8.decode(body));
          if (item.trusted) {
            if (!done.isCompleted) {
              _preferred = item.prefix;
              _lastSourceLabel = _label(_preferred);
              done.complete(info);
            }
          } else if (thirdParty == null) {
            thirdParty = info;
            thirdPartyPrefix = item.prefix;
          }
        } catch (e) {
          errors[i] = '$e';
          if (i == 0 && !githubFailed.isCompleted) githubFailed.complete();
        } finally {
          if (item.trusted) trustedPending--;
          pending--;
          settle();
        }
      }();
    }
    try {
      return await done.future;
    } finally {
      if (!stop.isCompleted) stop.complete();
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
      if (rawTag is! String || !_safeName.hasMatch(rawTag) || rawBuild is! int || rawBuild < 0) {
        throw const ReleaseFeedException('release manifest has an invalid tag or build');
      }
      tag = rawTag;
      build = rawBuild;
      final bundleAssets = root['app_bundle_assets'] is List
          ? root['app_bundle_assets'] as List
          : const [];
      List androidAssets = const [];
      for (final key in const [
        'android_flutter_assets_v3',
        'android_flutter_abi_assets',
        'android_flutter_assets',
      ]) {
        final candidate = root[key];
        if (candidate is List && candidate.isNotEmpty) {
          androidAssets = candidate;
          break;
        }
      }
      rawAssets = [...bundleAssets, ...androidAssets];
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

  /// Downloads [asset] into [target] and checks its SHA-256. Starts with the
  /// fastest of GitHub and the third-party mirrors; the official mirror comes
  /// last, fetched as parallel byte ranges. A source that fails or is too slow
  /// is given up for the next one. [onSource] is told the label of each source
  /// as it is tried.
  Future<void> download(
    ReleaseAsset asset,
    File target, {
    void Function(int received, int total)? onProgress,
    void Function(String label)? onSource,
    bool Function()? cancelled,
    String sourceMode = 'auto',
    String customMirror = '',
  }) async {
    final config = await _mirrors();
    List<String> prefixes;
    final bool allowOfficial;
    switch (sourceMode) {
      case 'direct':
        prefixes = <String>[github];
        allowOfficial = false;
      case 'mirror':
        prefixes = <String>[...await _rankedMirrors(config)];
        allowOfficial = config.official.isNotEmpty;
        if (prefixes.isEmpty && !allowOfficial) {
          throw const ReleaseFeedException('no mirror sources configured');
        }
      case 'custom':
        final custom = cleanCustomMirror(customMirror);
        if (custom.isEmpty) {
          throw const ReleaseFeedException('custom mirror URL is empty or invalid');
        }
        prefixes = <String>[custom];
        allowOfficial = false;
      default:
        final mirrors = await _rankedMirrors(config);
        prefixes = _preferred == github ? [github, ...mirrors] : [...mirrors, github];
        allowOfficial = config.official.isNotEmpty;
    }
    if (_preferred != config.official && prefixes.remove(_preferred)) {
      prefixes.insert(0, _preferred);
    }
    prefixes = await _fastestFirst(prefixes, asset);
    Object? lastError;
    void remember(Object e) {
      // A checksum mismatch says more than a mirror that could not be reached.
      final previous = lastError;
      if (!(previous is ReleaseFeedException && previous.message == 'checksum mismatch')) {
        lastError = e;
      }
    }

    void use(String prefix) {
      _lastSourceLabel = _label(prefix);
      onSource?.call(_lastSourceLabel);
    }

    for (final (index, prefix) in prefixes.indexed) {
      if (cancelled?.call() == true) throw const ReleaseFeedException('cancelled');
      use(prefix);
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        await _downloadOnce(client, _through(prefix, asset.url), asset, target,
            onProgress, cancelled,
            hasNext: allowOfficial || index + 1 < prefixes.length);
        return;
      } catch (e) {
        if (e is ReleaseFeedException && e.message == 'cancelled') rethrow;
        remember(e);
      } finally {
        client.close(force: true);
      }
    }
    if (allowOfficial && config.official.isNotEmpty) {
      final url = _through(config.official, asset.url);
      use(config.official);
      try {
        if (asset.size >= 4 * 1024 * 1024) {
          try {
            await _downloadRanges(url, asset, target, onProgress, cancelled);
            return;
          } on _RangeUnsupported {
            // Fall through to a single connection.
          }
        }
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
        try {
          await _downloadOnce(client, url, asset, target, onProgress, cancelled);
          return;
        } finally {
          client.close(force: true);
        }
      } catch (e) {
        if (e is ReleaseFeedException && e.message == 'cancelled') rethrow;
        remember(e);
      }
    }
    // Never direct users to a package that failed integrity verification.
    final mismatch = lastError is ReleaseFeedException &&
        (lastError as ReleaseFeedException).message == 'checksum mismatch';
    final prefix = allowOfficial ? config.official : prefixes.first;
    throw ReleaseFeedException('download failed: $lastError',
        browserUrl: mismatch ? null : browserDownloadUrl(asset.url, prefix));
  }

  /// Fetches [asset] as [officialSegments] byte ranges at once, then joins
  /// and verifies them. Throws [_RangeUnsupported] when the server ignores
  /// the Range header.
  Future<void> _downloadRanges(
    String url,
    ReleaseAsset asset,
    File target,
    void Function(int, int)? onProgress,
    bool Function()? cancelled,
  ) async {
    final size = asset.size;
    final chunk = (size + officialSegments - 1) ~/ officialSegments;
    final ranges = <(int, int)>[
      for (var first = 0; first < size; first += chunk)
        (first, (first + chunk < size ? first + chunk : size) - 1),
    ];
    final parts = [
      for (var i = 0; i < ranges.length; i++) File('${target.path}.seg$i'),
    ];
    final received = List<int>.filled(ranges.length, 0);
    var failed = false;
    bool stopped() => failed || cancelled?.call() == true;

    Future<void> fetchPart(int index) async {
      final (first, last) = ranges[index];
      final expected = last - first + 1;
      Object? error;
      for (var attempt = 0; attempt < 3 && !stopped(); attempt++) {
        received[index] = 0;
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
        try {
          final request = await client.getUrl(Uri.parse(url));
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$first-$last');
          final response = await request.close();
          if (response.statusCode == HttpStatus.ok) {
            // The whole file is on its way; closing the client drops it.
            throw const _RangeUnsupported();
          }
          if (response.statusCode != HttpStatus.partialContent) {
            await response.drain<void>();
            throw ReleaseFeedException('HTTP ${response.statusCode}');
          }
          final sink = parts[index].openWrite();
          try {
            await for (final data in response.timeout(const Duration(seconds: 30))) {
              if (cancelled?.call() == true) throw const ReleaseFeedException('cancelled');
              if (failed) throw const ReleaseFeedException('another range failed');
              received[index] += data.length;
              if (received[index] > expected) {
                throw const ReleaseFeedException('range is larger than requested');
              }
              sink.add(data);
              onProgress?.call(received.fold(0, (a, b) => a + b), size);
            }
          } finally {
            await sink.close();
          }
          if (received[index] != expected) {
            throw const ReleaseFeedException('range ended early');
          }
          return;
        } catch (e) {
          error = e;
          if (e is _RangeUnsupported ||
              (e is ReleaseFeedException && e.message == 'cancelled')) {
            break;
          }
        } finally {
          client.close(force: true);
        }
      }
      failed = true;
      if (cancelled?.call() == true) throw const ReleaseFeedException('cancelled');
      throw error ?? const ReleaseFeedException('download failed');
    }

    try {
      final results = await Future.wait([
        for (var i = 0; i < ranges.length; i++)
          fetchPart(i).then<Object?>((_) => null, onError: (Object e) => e),
      ]);
      // Report the range that failed for its own reason, not one stopped by it.
      final errors = results.whereType<Object>().toList();
      if (errors.isNotEmpty) {
        throw errors.firstWhere(
          (e) => !(e is ReleaseFeedException && e.message == 'another range failed'),
          orElse: () => errors.first,
        );
      }
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      final sink = target.openWrite();
      try {
        for (final part in parts) {
          await for (final data in part.openRead()) {
            hasher.add(data);
            sink.add(data);
          }
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      if (digest.value.toString() != asset.sha256) {
        await target.delete();
        throw const ReleaseFeedException('checksum mismatch');
      }
    } finally {
      for (final part in parts) {
        try {
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _downloadOnce(
    HttpClient client,
    String url,
    ReleaseAsset asset,
    File target,
    void Function(int, int)? onProgress,
    bool Function()? cancelled, {
    bool hasNext = false,
  }) async {
    final watch = Stopwatch()..start();
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close().timeout(const Duration(seconds: 30));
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
    // The first entry is the newest one at least [slowWindow] old.
    final samples = ListQueue<(Duration, int)>()..add((Duration.zero, 0));
    void checkSpeed() {
      final now = watch.elapsed;
      if (now - samples.last.$1 >= slowWindow ~/ 100) samples.add((now, received));
      while (samples.length > 1 && now - samples.elementAt(1).$1 >= slowWindow) {
        samples.removeFirst();
      }
      final span = now - samples.first.$1;
      if (span < slowWindow) return;
      final rate = (received - samples.first.$2) * 1000 / span.inMilliseconds;
      if (rate * slowEta.inMilliseconds / 1000 < total - received) {
        throw ReleaseFeedException('download too slow: about ${rate ~/ 1024} KB/s');
      }
    }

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
        if (hasNext) checkSpeed();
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

/// Numeric X.Y.Z order. An unknown version cannot establish equality.
int? compareVersions(String candidate, String current) {
  final a = parseVersion(candidate), b = parseVersion(current);
  if (a == null || b == null) return null;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

class _RangeUnsupported implements Exception {
  const _RangeUnsupported();
}
