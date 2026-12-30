// Verifies that activating the mobile soft keyboard (IME) never lifts the
// floating bottom navigation bar or causes Command Palette overflow.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';
import 'package:dice_next_app/api/core_api_client.dart';
import 'package:dice_next_app/l10n/app_localizations.dart';
import 'package:dice_next_app/layout/app_shell.dart';
import 'package:dice_next_app/state/app_state.dart';
import 'package:dice_next_app/theme/app_theme.dart';
import 'package:dice_next_app/ws/ws_client.dart';

Widget _buildMobileShellHarness({
  required AppState state,
  required double keyboardHeight,
}) {
  const size = Size(390, 844);
  const navBarInset = 24.0;
  final media = MediaQueryData(
    size: size,
    devicePixelRatio: 1.0,
    viewPadding: const EdgeInsets.only(top: 44, bottom: navBarInset),
    padding: EdgeInsets.only(
      top: 44,
      bottom: keyboardHeight > 0 ? 0 : navBarInset,
    ),
    viewInsets: EdgeInsets.only(bottom: keyboardHeight),
  );

  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MediaQuery(
      data: media,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        supportedLocales: [for (final l in supportedAppLanguages) l.locale],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(data: media, child: child!),
        home: const AppShell(
          currentPath: '/',
          currentLocation: '/',
          child: StudioMobilePrimaryShell(
            currentPath: '/',
            child: StudioMobilePrimaryTabFrame(
              path: '/',
              child: Center(child: Text('Overview body')),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppLocalizations.preloadAll();
  });

  testWidgets('mobile floating bottom bar stays fixed when IME opens and Command Palette stays clean',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final jar = PersistentCookieJar();
    final api = CoreApiClient(
      baseUrl: 'http://127.0.0.1:18088',
      cookieJar: jar,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    final state = AppState(
      cookieJar: jar,
      api: api,
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 1. Keyboard closed: measure bottom bar position.
    await tester.pumpWidget(
      _buildMobileShellHarness(state: state, keyboardHeight: 0),
    );
    await tester.pumpAndSettle();

    final bottomBarFinder =
        find.byKey(const ValueKey('mobile-persistent-bottom-bar'));
    expect(bottomBarFinder, findsOneWidget);
    final rectClosed = tester.getRect(bottomBarFinder);
    expect(rectClosed.bottom, greaterThan(800));

    // 2. Keyboard opened (340px IME): bottom bar MUST stay at the exact same coordinates!
    await tester.pumpWidget(
      _buildMobileShellHarness(state: state, keyboardHeight: 340),
    );
    await tester.pumpAndSettle();

    final rectOpen = tester.getRect(bottomBarFinder);
    expect(rectOpen, rectClosed);

    // 3. Open Command Palette while IME is open (340px): must not overflow!
    await tester.tap(find.byIcon(LucideIcons.search));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Dialog), findsOneWidget);
    final dialogCard = find
        .descendant(
          of: find.byType(Dialog),
          matching: find.byType(Material),
        )
        .first;
    final dialogRect = tester.getRect(dialogCard);
    // Dialog card itself avoids the keyboard (fits within 844 - 340 = 504).
    expect(dialogRect.bottom, lessThanOrEqualTo(504));
    // Bottom tab bar remains anchored at the bottom, NOT lifted into the dialog!
    expect(tester.getRect(bottomBarFinder), rectClosed);
  });

  testWidgets('a notice at the top stays clear of the status bar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final jar = PersistentCookieJar();
    final state = AppState(
      cookieJar: jar,
      api: CoreApiClient(
        baseUrl: 'http://127.0.0.1:18088',
        cookieJar: jar,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      ),
      ws: CoreWsClient(cookieJar: jar),
      enableWs: false,
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
        _buildMobileShellHarness(state: state, keyboardHeight: 0));
    await tester.pump(const Duration(milliseconds: 400));
    final body = tester.element(find.text('Overview body'));
    expect(MediaQuery.paddingOf(body).top, 44);

    state.markCoreDisconnected();
    await tester.pump(const Duration(milliseconds: 400));
    final notice = find.text(AppLocalizations.of(body).t('banner.disconnected'));
    expect(tester.getTopLeft(notice).dy, greaterThanOrEqualTo(44));
    // The page keeps its state and does not leave the same room once more.
    expect(tester.element(find.text('Overview body')), same(body));
    expect(MediaQuery.paddingOf(body).top, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
