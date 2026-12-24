// Manifest trust order (GitHub → official mirror → third-party mirrors) and
// package download order (fastest of GitHub and the mirrors the official mirror
// lists, slow sources given up, official last in 8 ranges).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dice_next_app/update/release_feed.dart';

typedef _Handler = Future<void> Function(HttpRequest request);

class _Server {
  _Server._(this._server);
  final HttpServer _server;
  final requests = <String>[];
  final ranges = <String>[];

  /// Requests for a whole package; the speed comparison asks for a range.
  int packages = 0;
  _Handler handler = (request) async {
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  };

  static Future<_Server> start() async {
    final server = _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    server._server.listen((request) async {
      server.requests.add(request.uri.path);
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null) server.ranges.add(range);
      if (range == null && request.uri.path.endsWith('.exe')) server.packages++;
      await server.handler(request);
    });
    return server;
  }

  String get prefix => 'http://127.0.0.1:${_server.port}';
  Future<void> close() => _server.close(force: true);
}

String _manifest(String version, {String sha = '', int size = 0}) => jsonEncode({
      'schema': 1,
      'version': version,
      'assets': [
        {
          'os': 'windows',
          'arch': 'amd64',
          'name': 'DiceNext-App-$version-windows-amd64.exe',
          'sha256': sha.isEmpty ? '0' * 64 : sha,
          'size': size,
        },
      ],
    });

_Handler _respond(String body, {Duration delay = Duration.zero}) => (request) async {
      await Future<void>.delayed(delay);
      request.response.write(body);
      await request.response.close();
    };

_Handler _notFound() => (request) async {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    };

/// Serves [bytes] for asset paths, honouring Range when [ranges] is true.
_Handler _asset(List<int> bytes, {required bool ranges}) => (request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range ?? '');
      if (ranges && match != null) {
        final first = int.parse(match.group(1)!);
        final last = int.parse(match.group(2)!);
        request.response.statusCode = HttpStatus.partialContent;
        request.response.add(bytes.sublist(first, last + 1));
      } else {
        request.response.add(bytes);
      }
      await request.response.close();
    };

void main() {
  late _Server github, official, mirror;

  setUp(() async {
    github = await _Server.start();
    official = await _Server.start();
    mirror = await _Server.start();
  });

  tearDown(() async {
    await github.close();
    await official.close();
    await mirror.close();
  });

  ReleaseFeed feed() => ReleaseFeed(
        github: github.prefix,
        mirrors: () async => MirrorConfig(
          official: official.prefix,
          mirrors: [mirror.prefix],
        ),
      );

  test('a third-party manifest is ignored while GitHub answers', () async {
    mirror.handler = _respond(_manifest('9.9.9')); // forged, and first
    github.handler = _respond(_manifest('1.2.3'), delay: const Duration(milliseconds: 150));
    official.handler = _respond(_manifest('1.2.3'));
    final info = await feed().latest(ReleaseSource.app);
    expect(info.version, '1.2.3');
    expect(official.requests, isEmpty);
  });

  test('the official mirror answers as soon as GitHub fails', () async {
    mirror.handler = _respond(_manifest('9.9.9'));
    github.handler = _notFound();
    official.handler = _respond(_manifest('1.2.3'));
    final watch = Stopwatch()..start();
    final info = await feed().latest(ReleaseSource.app);
    expect(info.version, '1.2.3');
    expect(watch.elapsed, lessThan(const Duration(milliseconds: 1500)));
  });

  test('a third-party manifest is used only when trusted sources fail', () async {
    mirror.handler = _respond(_manifest('9.9.9'));
    github.handler = _notFound();
    official.handler = _notFound();
    final info = await feed().latest(ReleaseSource.app);
    expect(info.version, '9.9.9');
  });

  test('a failed check names every source', () async {
    final error = await feed().latest(ReleaseSource.app).then<Object?>(
          (_) => null,
          onError: (Object e) => e,
        );
    expect(error, isA<ReleaseFeedException>());
    final message = '$error';
    expect(message, contains('127.0.0.1'));
    expect('\n'.allMatches(message).length, 3);
  });

  test('coreBundle manifest includes Android bundled Flutter APK assets',
      () async {
    final coreManifest = jsonEncode({
      'schema': 1,
      'version': '3.0.0',
      'tag': 'v3.0.0-beta.1010',
      'build': 1010,
      'app_bundle_assets': [
        {
          'os': 'macos',
          'arch': 'arm64',
          'name': 'DiceNext-App-with-Core-v3.0.0-beta.1010-macos-arm64.dmg',
          'sha256': 'a' * 64,
          'size': 42000000,
        },
      ],
      'android_flutter_assets_v3': [
        {
          'os': 'android',
          'arch': 'arm64',
          'name': 'DiceNext-Android-App-v3.0.0-beta.1010-arm64.apk',
          'sha256': 'b' * 64,
          'size': 36000000,
        },
        {
          'os': 'android',
          'arch': 'armv7',
          'name': 'DiceNext-Android-App-v3.0.0-beta.1010-armv7.apk',
          'sha256': 'c' * 64,
          'size': 34000000,
        },
      ],
    });
    github.handler = _respond(coreManifest);
    final info = await feed().latest(ReleaseSource.coreBundle);
    expect(info.build, 1010);
    expect(info.tag, 'v3.0.0-beta.1010');
    expect(info.assetFor('macos', 'arm64')?.name, contains('macos-arm64.dmg'));
    expect(info.assetFor('android', 'arm64')?.name, contains('arm64.apk'));
    expect(info.assetFor('android', 'armv7')?.name, contains('armv7.apk'));
  });

  group('downloads', () {
    final payload = List<int>.generate(5 * 1024 * 1024 + 7, (i) => i * 31 % 251);
    final digest = sha256.convert(payload).toString();
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('release_feed_test');
      github.handler = (request) async {
        if (request.uri.path.endsWith('.json')) {
          await _respond(_manifest('1.2.3', sha: digest, size: payload.length))(request);
        } else {
          await _notFound()(request);
        }
      };
      mirror.handler = _notFound();
    });

    tearDown(() => temp.delete(recursive: true));

    test('failed transfers offer the complete package URL for the chosen source', () async {
      final releases = feed();
      final asset = (await releases.latest(ReleaseSource.app)).assets.single;
      final target = File('${temp.path}/app.exe');
      for (final (mode, prefix) in [
        ('auto', official.prefix), ('mirror', official.prefix),
        ('direct', github.prefix), ('custom', '${mirror.prefix}/custom'),
      ]) {
        await expectLater(
          releases.download(asset, target, sourceMode: mode, customMirror: '$prefix///'),
          throwsA(isA<ReleaseFeedException>().having(
            (e) => e.browserUrl.toString(), 'browser URL', '$prefix/${asset.url}')),
        );
      }
      await expectLater(releases.download(asset, target, cancelled: () => true),
          throwsA(isA<ReleaseFeedException>().having((e) => e.browserUrl, 'browser URL', isNull)));
      expect(await releases.coreBrowserDownload(
        tag: 'v3.0.7', name: 'DiceNext-Android-arm64.apk', source: 'auto', customMirror: '',
      ), Uri.parse('${official.prefix}/https://github.com/DiceZone/Dice-Next/releases/download/v3.0.7/DiceNext-Android-arm64.apk'));
      expect(ReleaseFeed.browserDownloadUrl(asset.url, 'javascript:bad'), isNull);
      expect(ReleaseFeed.browserDownloadUrl(asset.url, 'https://example.org?key=private'), isNull);
    });

    test('a rejected checksum is not offered as a browser download', () async {
      final releases = feed();
      final asset = (await releases.latest(ReleaseSource.app)).assets.single;
      mirror.handler = _asset([1,2,3], ranges: false);
      await expectLater(
        releases.download(asset, File('${temp.path}/app.exe'),
            sourceMode: 'custom', customMirror: mirror.prefix),
        throwsA(isA<ReleaseFeedException>().having((e) => e.browserUrl, 'browser URL', isNull)),
      );
    });

    test('come from the official mirror last, in 8 ranges', () async {
      official.handler = _asset(payload, ranges: true);
      final releases = feed();
      final info = await releases.latest(ReleaseSource.app);
      final target = File('${temp.path}/app.exe');
      await releases.download(info.assets.single, target);
      expect(sha256.convert(await target.readAsBytes()).toString(), digest);
      expect(github.packages, 1);
      expect(mirror.packages, 1);
      expect(official.ranges, hasLength(ReleaseFeed.officialSegments));
      expect(temp.listSync(), hasLength(1)); // no leftover range files
    });

    /// Serves [payload] in small pieces: about [perSecond] bytes a second.
    _Handler trickle(int perSecond) => (request) async {
          try {
            request.response.bufferOutput = false;
            final piece = perSecond ~/ 20;
            for (var i = 0; i < payload.length; i += piece) {
              request.response.add(payload.sublist(i, (i + piece).clamp(0, payload.length)));
              await request.response.flush();
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
            await request.response.close();
          } catch (_) {
            // The client gave up on this source.
          }
        };

    /// [probe] answers the speed comparison, [package] the download itself.
    _Handler split({required _Handler probe, required _Handler package}) => (request) =>
        (request.headers.value(HttpHeaders.rangeHeader) != null ? probe : package)(request);

    group('with several mirrors', () {
      late _Server second;
      setUp(() async => second = await _Server.start());
      tearDown(() => second.close());

      ReleaseFeed ranked({Duration window = const Duration(seconds: 30)}) => ReleaseFeed(
            github: github.prefix,
            mirrors: () async => MirrorConfig(
              official: official.prefix,
              mirrors: [mirror.prefix],
            ),
            slowWindow: window,
            slowEta: const Duration(seconds: 5),
            probeTime: const Duration(seconds: 1),
          );

      /// The official mirror: manifest, and the ranked list [mirrors].
      _Handler officialWith(Object? mirrors) => (request) async {
            if (request.uri.path == '/update-mirrors.json') {
              await _respond(jsonEncode({'schema': 1, 'mirrors': mirrors}))(request);
            } else if (request.uri.path.endsWith('.json')) {
              await _respond(_manifest('1.2.3', sha: digest, size: payload.length))(request);
            } else {
              await _asset(payload, ranges: true)(request);
            }
          };

      Future<ReleaseAsset> check(ReleaseFeed releases) async =>
          (await releases.latest(ReleaseSource.app)).assets.single;

      test('start with whichever source is fastest from here', () async {
        // Listed first, and it answers the check, yet neither is the fastest.
        official.handler = officialWith([mirror.prefix, second.prefix]);
        mirror.handler = trickle(200 * 1024);
        github.handler = (request) => request.uri.path.endsWith('.json')
            ? _respond(_manifest('1.2.3', sha: digest, size: payload.length))(request)
            : trickle(400 * 1024)(request);
        second.handler = _asset(payload, ranges: true);
        final releases = ranked();
        final sources = <String>[];
        await releases.download(await check(releases), File('${temp.path}/app.exe'),
            onSource: sources.add);
        expect([mirror.packages, github.packages, second.packages], [0, 0, 1]);
        expect(official.ranges, isEmpty);
        expect(sources, hasLength(1));

        second.handler = _notFound(); // GitHub is the fastest of the rest
        github.handler = split(probe: trickle(400 * 1024), package: _asset(payload, ranges: false));
        await releases.download(
            ReleaseAsset(os: '', arch: '', name: 'x', sha256: digest, size: payload.length,
                url: 'https://github.com/a/b/releases/download/v1/x.exe'),
            File('${temp.path}/app.exe'));
        expect([mirror.packages, github.packages, second.packages], [0, 1, 1]);
      });

      test('put error pages and sources that do not answer last', () async {
        official.handler = officialWith([mirror.prefix, second.prefix]);
        mirror.handler = _respond('<html>please verify you are human</html>');
        github.handler = split(
            probe: (request) => Future<void>.delayed(const Duration(seconds: 2)),
            package: _notFound());
        second.handler = split(
            probe: trickle(100 * 1024), package: _asset(payload, ranges: false));
        final releases = ranked();
        final asset = await check(releases);
        final watch = Stopwatch()..start();
        await releases.download(asset, File('${temp.path}/app.exe'));
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
        expect([mirror.packages, github.packages, second.packages], [0, 0, 1]);
      });

      test('use the bundled mirrors when the maintained list is unusable', () async {
        github.handler = _notFound();
        mirror.handler = _asset(payload, ranges: true);
        for (final list in [null, <String>[], ['javascript:x', 'http://', 5]]) {
          official.handler = officialWith(list);
          final releases = ranked();
          await releases.download(await check(releases), File('${temp.path}/app.exe'));
        }
        expect(mirror.packages, 3);
      });

      test('leave a source that turns out too slow and report the next one', () async {
        github.handler = _notFound();
        official.handler = officialWith([mirror.prefix, second.prefix]);
        // Needs about 50 s for the package, 5 s are allowed.
        mirror.handler = split(probe: _asset(payload, ranges: true), package: trickle(100 * 1024));
        second.handler = split(probe: trickle(100 * 1024), package: _asset(payload, ranges: false));
        final releases = ranked(window: const Duration(seconds: 1));
        final asset = await check(releases);
        final target = File('${temp.path}/app.exe');
        final sources = <String>[];
        final watch = Stopwatch()..start();
        await releases.download(asset, target, onSource: sources.add);
        expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
        expect(sha256.convert(await target.readAsBytes()).toString(), digest);
        expect(sources, hasLength(2));
        expect([mirror.packages, second.packages], [1, 1]);
        expect(official.ranges, isEmpty);
      });

      test('do not leave a source that is fast enough, nor the last one', () async {
        github.handler = _notFound();
        official.handler = officialWith([mirror.prefix]);
        final releases = ranked(window: const Duration(seconds: 1));
        final asset = await check(releases);
        mirror.handler = trickle(3 * 1024 * 1024); // about 2 s
        await releases.download(asset, File('${temp.path}/app.exe'));
        expect(mirror.packages, 1);
        expect(official.ranges, isEmpty);
        // The only source: slower than allowed, yet finished.
        mirror.handler = trickle(800 * 1024);
        await releases.download(asset, File('${temp.path}/app.exe'),
            sourceMode: 'custom', customMirror: mirror.prefix);
        expect(mirror.packages, 2);
      });
    });

    test('fall back to one connection when ranges are ignored', () async {
      official.handler = _asset(payload, ranges: false);
      final releases = feed();
      final info = await releases.latest(ReleaseSource.app);
      final target = File('${temp.path}/app.exe');
      await releases.download(info.assets.single, target);
      expect(sha256.convert(await target.readAsBytes()).toString(), digest);
      expect(temp.listSync(), hasLength(1));
    });
  });
}
