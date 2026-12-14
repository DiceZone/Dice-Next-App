// Manifest trust order (GitHub → official mirror → third-party mirrors) and
// package download order (third-party first, official last in 8 ranges).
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
      expect(github.requests.where((p) => p.endsWith('.exe')), hasLength(1));
      expect(mirror.requests.where((p) => p.endsWith('.exe')), hasLength(1));
      expect(official.ranges, hasLength(ReleaseFeed.officialSegments));
      expect(temp.listSync(), hasLength(1)); // no leftover range files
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
