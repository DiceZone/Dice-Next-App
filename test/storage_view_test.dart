import 'dart:convert';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/storage_view.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/widgets/v2_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response snapshot({bool cleaned = false, bool stale = false}) =>
    http.Response(
      jsonEncode({
        'code': 0,
        'data': {
          'scan_id': stale ? 'changed' : 'original',
          'core_bytes': 2048,
          'data_bytes': cleaned ? 9216 : 12288,
          'categories': [
            {
              'id': 'logs',
              'bytes': cleaned ? 0 : 3072,
              'count': cleaned ? 0 : 2,
              'cleanable': true,
            },
            {'id': 'exports', 'bytes': 1024, 'count': 1, 'cleanable': true},
            {'id': 'updates', 'bytes': 0, 'count': 0, 'cleanable': true},
            {'id': 'databases', 'bytes': 8192, 'count': 1, 'cleanable': false},
          ],
          'stale': stale,
          'released_bytes': cleaned ? 3072 : 0,
          'removed': cleaned ? 2 : 0,
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

Future<CoreApiClient> showStorage(
  WidgetTester tester,
  MockClient client,
) async {
  final api = CoreApiClient(
    baseUrl: 'https://remote.test',
    cookieJar: PersistentCookieJar(),
    httpClient: client,
  );
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(child: StorageView(api: api)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);
  final action = find.byKey(const ValueKey('storage-clean'));
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'narrow storage settings confirm selected categories only and refresh byte totals',
    (tester) async {
      final sent = <Object?>[];
      await showStorage(
        tester,
        MockClient((req) async {
          expect(req.url.path, '/api/system/storage');
          if (req.method == 'POST') {
            sent.add(jsonDecode(req.body));
            return snapshot(cleaned: true);
          }
          return snapshot();
        }),
      );
      expect(find.text('12.0 KB'), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(3));
      expect(tester.widget<StudioGroupedRow>(action).onTap, isNull);
      expect(
        tester
            .widget<StudioGroupedRow>(
              find.byKey(const ValueKey('storage-updates')),
            )
            .onTap,
        isNull,
      );
      await tap(tester, find.byKey(const ValueKey('storage-logs')));
      expect(tester.widget<StudioGroupedRow>(action).value, '3.0 KB');
      await tap(tester, action);
      expect(
        find.textContaining('https://remote.test', findRichText: true),
        findsWidgets,
      );
      await tap(tester, find.text('取消'));
      expect(sent, isEmpty);
      await tap(tester, action);
      await tap(
        tester,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('清理所选项'),
        ),
      );
      expect(sent, [
        {
          'scan_id': 'original',
          'categories': ['logs'],
        },
      ]);
      expect(find.text('9.0 KB'), findsOneWidget);
      expect(find.textContaining('已清理 2 个文件'), findsOneWidget);
      expect(tester.widget<StudioGroupedRow>(action).onTap, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a changed scan requires reselection and switching hosts prevents cleanup',
    (tester) async {
      int posts = 0;
      final api = await showStorage(
        tester,
        MockClient((req) async {
          if (req.method == 'POST') posts++;
          return snapshot(stale: posts > 0);
        }),
      );
      for (final switchHost in [false, true]) {
        await tap(tester, find.byKey(const ValueKey('storage-logs')));
        await tap(tester, action);
        if (switchHost) api.setBaseUrl('https://other.test');
        await tap(
          tester,
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('清理所选项'),
          ),
        );
        if (!switchHost) {
          expect(find.textContaining('未执行删除'), findsOneWidget);
          expect(tester.widget<StudioGroupedRow>(action).onTap, isNull);
        }
      }
      expect(posts, 1);
    },
  );

  testWidgets('older cores get an upgrade hint and no delete action', (
    tester,
  ) async {
    await showStorage(tester, MockClient((_) async => http.Response('', 404)));
    expect(find.textContaining('请更新核心'), findsOneWidget);
    expect(action, findsNothing);
  });
}
