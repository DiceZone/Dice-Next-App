import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/utils/qq_face_cache.dart';
import 'package:dice_next_app/widgets/chat_emoji_picker.dart';
import 'package:dice_next_app/widgets/chat_message_content.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'QQ catalog contains classic and super faces with native codes',
    () async {
      final faces = await QqFace.catalog;
      expect(faces.length, greaterThan(350));
      expect(faces[0]!.superFace, isFalse);
      expect(faces[469]!.superFace, isTrue);
      expect(faces[469]!.code, '[CQ:face,id=469]');
      expect(QqFace.loadedCatalog, same(faces));
    },
  );

  test('QQ face images survive a fresh cache instance and recover from corruption', () async {
    final directory = await Directory.systemTemp.createTemp('qq-face-cache-');
    addTearDown(() => directory.delete(recursive: true));
    final url = Uri.https('example.test', '/qq-face.png');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgqP//HwAEfwJ+n8GAKAAAAABJRU5ErkJggg==',
    );
    var downloads = 0;
    var connected = true;
    final client = MockClient((request) async {
      expect(request.url, url);
      downloads++;
      return connected
          ? http.Response.bytes(png, 200)
          : http.Response('offline', 503);
    });
    addTearDown(client.close);

    QqFaceCache newCache() => QqFaceCache(
      cacheRoot: () async => directory,
      client: client,
    );
    Future<void> decode(QqFaceCache cache) async {
      final codec = await cache.load(url, ui.instantiateImageCodecWithSize);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 1);
      frame.image.dispose();
      codec.dispose();
    }

    await decode(newCache());
    expect(downloads, 1);
    connected = false;
    await decode(newCache());
    expect(downloads, 1);

    final entry = Directory('${directory.path}/qq-faces-v1').listSync().single as File;
    await entry.writeAsString('damaged');
    connected = true;
    await decode(newCache());
    expect(downloads, 2);
    expect(await entry.readAsBytes(), png);
  });

  test('chat images prefer the core cache over the original URL', () {
    expect(
      chatImageSource([
        'https://example.test/image.png',
        'http://127.0.0.1:19000/api/chat/images/local.png',
      ]),
      '/api/chat/images/local.png',
    );
    expect(
      chatImageSource([r'data\images\cache\chat\saved.png']),
      '/api/chat/images/saved.png',
    );
    expect(
      chatImageSource(['data/images/shared/pasted.png']),
      '/api/resources/images/content?id=data%2Fimages%2Fshared%2Fpasted.png',
    );
  });

  test('chat images decode escaped URLs and skip opaque file identifiers', () {
    expect(
      chatImageSource([
        'opaque.image',
        'https://example.test/a.png?a=1&amp;b=2',
      ]),
      'https://example.test/a.png?a=1&b=2',
    );
    expect(chatImageSource(['opaque.image']), isNull);
  });

  testWidgets('incoming QQ face IDs and older official face markers render inline', (tester) async {
    await tester.runAsync(() => QqFace.catalog);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ChatMessageContent(
      '前[CQ:sface,face_id=5]中<faceType=1,faceId="424",ext="e30=">后<emoji:4>',
      style: TextStyle(),
    ))));
    await tester.pumpAndSettle();
    expect(tester.widgetList<QqFaceImage>(find.byType(QqFaceImage)).map((image) => image.face.id),
        [5, 424, 4]);
    expect(find.textContaining('faceType'), findsNothing);
  });

  testWidgets(
    'mixed image messages show the image menu and open a zoomable preview',
    (tester) async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgqP//HwAEfwJ+n8GAKAAAAABJRU5ErkJggg==',
      );
      final requests = <Uri>[];
      final menuImages = <String>[];
      final jar = PersistentCookieJar();
      final api = CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((request) async {
          requests.add(request.url);
          return http.Response.bytes(
            png,
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      final app = AppState(
        cookieJar: jar,
        api: api,
        ws: CoreWsClient(cookieJar: jar),
        enableWs: false,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: Scaffold(
              body: ChatMessageContent(
                '照片[CQ:mface,url=http://127.0.0.1:19000/api/chat/images/test.png]',
                style: const TextStyle(),
                onImageMenu: (source, _) => menuImages.add(source),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(requests, [
        Uri.parse('http://127.0.0.1:18088/api/chat/images/test.png'),
      ]);
      expect(find.byType(Image), findsOneWidget);
      expect(find.textContaining('[CQ:image'), findsNothing);
      await tester.tapAt(
        tester.getCenter(find.byType(Image)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      expect(menuImages, ['/api/chat/images/test.png']);
      await tester.tap(find.byType(Image));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      app.dispose();
    },
  );
}
