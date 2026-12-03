import 'dart:convert';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/widgets/chat_message_content.dart';
import 'package:dice_next_app/ws/ws_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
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

  testWidgets('CQ image bubbles load bytes from the connected core', (
    tester,
  ) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aB2sAAAAASUVORK5CYII=',
    );
    final requests = <Uri>[];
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
        child: const MaterialApp(
          home: Scaffold(
            body: ChatMessageContent(
              '照片[CQ:image,file=http://127.0.0.1:19000/api/chat/images/test.png]',
              style: TextStyle(),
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

    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
}
