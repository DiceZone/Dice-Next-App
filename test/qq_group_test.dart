import 'dart:convert';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/api/qq_group.dart';
import 'package:dice_next_app/api/generated/core_wire.g.dart';
import 'package:dice_next_app/pages/data/qq_group_view.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('An ordinary bot cannot use a previous grant and an absent grant is unknown', () {
    final data = <String, dynamic>{
      'member_role': 'admin',
      'admin_permissions': [
        {'permission': 'remove_member', 'group_authorized': true},
      ],
    };
    final state = QQGroupAdminWire.fromJson(data);
    expect(qqGrant(state, 'remove_member'), isTrue);
    expect(qqGrant(state, 'at_all_members'), isNull);
    data['member_role'] = 'member';
    expect(qqGrant(QQGroupAdminWire.fromJson(data), 'remove_member'), isFalse);
  });

  testWidgets(
    'Bot state stays visible on narrow screens when the owner API is denied',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = CoreApiClient(
        baseUrl: 'http://localhost',
        cookieJar: PersistentCookieJar(prefs: prefs),
        httpClient: MockClient((request) async {
          final owner = request.url.queryParameters['section'] == 'info';
          return http.Response(
            jsonEncode(
              owner
                  ? {'code': 11253, 'message': 'denied'}
                  : {
                      'code': 0,
                      'data': {
                        'member_role': 'admin',
                        'recv_msg_setting': 'mention_and_context',
                        'allow_proactive_msg': false,
                        'admin_permissions': [
                          {
                            'permission': 'remove_member',
                            'group_authorized': true,
                          },
                        ],
                      },
                    },
            ),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: QQGroupPanel(
                api: QQGroupApi(client, 'public', 'adapter-a', 'group-a'),
                section: 'status',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StudioGroupedRow), findsNWidgets(6));
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test('QQ recall uses seconds, milliseconds or ISO dates and expires at two minutes', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1800000000000);
    expect(inQQRecallWindow('1799999881', now), isTrue);
    expect(inQQRecallWindow('1799999880000', now), isFalse);
    expect(inQQRecallWindow(now.toIso8601String(), now), isTrue);
    expect(inQQRecallWindow('1800000001', now), isFalse);
    expect(inQQRecallWindow('', now), isFalse);
    expect(
      qqGroupError(const ApiException(1, 'unknown section')),
      'unsupported',
    );
    expect(qqGroupError(const ApiException(11253, '')), 'denied');
    expect(qqGroupError(const ApiException(40064004, '')), 'expired');
  });

  testWidgets(
    'Scoped announcement pages retain guidelines only once and stop at a repeated cursor',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final requests = <Uri>[];
      final client = CoreApiClient(
        baseUrl: 'http://localhost',
        cookieJar: PersistentCookieJar(prefs: prefs),
        httpClient: MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'announces': [
                  {'type': 'instruction', 'content': 'guidelines'},
                  {
                    'type': 'announcement',
                    'content': 'page-${requests.length}',
                  },
                ],
                'next_cursor': 'x+/=',
              },
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QQGroupPanel(
              api: QQGroupApi(client, 'public', 'adapter-a', 'group-a'),
              section: 'announces',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('page-1'), findsOneWidget);
      expect(requests.first.queryParameters['adapterId'], 'adapter-a');
      expect(requests.first.queryParameters['endpointId'], 'group-a');
      expect(
        requests.first.path,
        '/api/groups/qq_official/public/qq-official-admin',
      );
      await tester.tap(find.byType(V2Button).last);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['cursor'], 'x+/=');
      expect(find.text('page-2'), findsOneWidget);
      expect(find.text('guidelines'), findsOneWidget);
      expect(find.byType(V2Button), findsOneWidget);
    },
  );
}
