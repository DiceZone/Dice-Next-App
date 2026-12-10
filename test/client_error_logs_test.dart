import 'dart:convert';
import 'dart:io';

import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/pages/client_error_logs_view.dart';
import 'package:dice_next_app/utils/client_error_logs.dart';
import 'package:dice_next_app/utils/local_file_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLocalizations.preloadAll);

  late Directory directory;
  late ClientErrorLogs logs;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('dicenext-error-logs-');
    logs = ClientErrorLogs(() async => directory);
  });

  tearDown(() async => directory.delete(recursive: true));

  test(
    'a new launch can download and delete a buffered startup error',
    () async {
      logs.record(
        'Flutter framework',
        StateError(
          'Could not render a card, password="private value" '
          'https://test.example/logs?token=private-token',
        ),
        StackTrace.fromString(
          '  at LogCard.build (game_logs_page.dart:42)\n'
          'Authorization: Bearer private-header',
        ),
      );
      await logs.prepare();

      final nextLaunch = ClientErrorLogs(() async => directory);
      final file = (await nextLaunch.list()).single;
      final contents = utf8.decode(await nextLaunch.read(file.name));
      expect(file.size, greaterThan(0));
      expect(contents, contains('[Flutter framework]'));
      expect(contents, contains('LogCard.build'));
      expect(contents, contains('https://test.example/logs'));
      expect(contents, isNot(contains('private')));

      await nextLaunch.delete(file.name);
      expect(await nextLaunch.list(), isEmpty);
    },
  );

  test(
    'retention and deletion only touch recognized diagnostic files',
    () async {
      final unrelated = File.fromUri(directory.uri.resolve('preferences.log'));
      await unrelated.writeAsString('Keep this file');
      final symlink = Link.fromUri(
        directory.uri.resolve('native-linux-999-1.log'),
      );
      if (!Platform.isWindows) await symlink.create(unrelated.path);
      for (var index = 0; index < 22; index++) {
        final file = File.fromUri(
          directory.uri.resolve('native-linux-$index-1.log'),
        );
        await file.writeAsString('Fatal native signal');
        await file.setLastModified(
          DateTime(2026, 1, 1).add(Duration(days: index)),
        );
      }

      await logs.prepare();
      final files = await logs.list();
      expect(files, hasLength(20));
      expect(files.first.name, 'native-linux-21-1.log');
      expect(files.last.name, 'native-linux-2-1.log');
      await expectLater(logs.delete('../preferences.log'), throwsArgumentError);
      expect(await unrelated.readAsString(), 'Keep this file');
    },
  );

  testWidgets('error logs require confirmation before deleting a file', (
    tester,
  ) async {
    final fixture = _FixtureLogs();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [AppLocalizations.delegate],
        home: Scaffold(body: ClientErrorLogsView(logs: fixture)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(_FixtureLogs.filename), findsOneWidget);
    expect(find.byIcon(LucideIcons.download), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(fixture.deleted, isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text(_FixtureLogs.filename), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.trash2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(fixture.deleted, isTrue);
    expect(find.text('No error logs yet'), findsOneWidget);
  });

  testWidgets('a downloaded diagnostic is saved at the picker destination', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (innerContext) {
              context = innerContext;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    final exported = File.fromUri(directory.uri.resolve('downloaded.log'));
    await tester.runAsync(() async {
      final saved = await saveDownloadedBytes(
        context,
        filename: _FixtureLogs.filename,
        bytes: utf8.encode('Fatal native signal'),
        choosePath: (name) async {
          expect(name, _FixtureLogs.filename);
          return exported.path;
        },
      );
      expect(saved, exported.path);
      expect(await exported.readAsString(), 'Fatal native signal');
    });
  });
}

class _FixtureLogs extends ClientErrorLogs {
  _FixtureLogs() : super(() => throw UnimplementedError());

  static const filename = 'native-macos-123-45.log';
  bool deleted = false;

  @override
  Future<List<ClientErrorLogFile>> list() async => [
    if (!deleted) (name: filename, size: 100, modified: DateTime(2026, 12, 4)),
  ];

  @override
  Future<void> delete(String name) async => deleted = name == filename;
}
