import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'api/cookie_jar.dart';
import 'api/core_api_client.dart';
import 'l10n/app_localizations.dart';
import 'layout/app_router.dart';
import 'platform/android_bridge.dart';
import 'platform/core_discovery.dart';
import 'platform/desktop_shell.dart';
import 'platform/macos_edit_bridge.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'theme/app_tokens.dart';
import 'ws/ws_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MacOsEditBridge.initialize();

  final cookieJar = PersistentCookieJar();
  late final AppState appState;

  final api = CoreApiClient(
    baseUrl: CoreDiscovery.defaultCoreUrl,
    cookieJar: cookieJar,
    onUnauthorized: () => appState.handleUnauthorized(),
  );
  final ws = CoreWsClient(
    cookieJar: cookieJar,
    onConnectionChanged: (connected) =>
        appState.handleWsConnectionChanged(connected),
  );
  appState = AppState(
    cookieJar: cookieJar,
    api: api,
    ws: ws,
  );
  await AppLocalizations.preloadAll();
  await appState.initialize(autoProbe: true);
  await DesktopShell.instance.initTray(webUrl: () => appState.coreUrl);

  runApp(DiceNextApp(appState: appState));
}

class DiceNextApp extends StatefulWidget {
  const DiceNextApp({super.key, required this.appState});

  final AppState appState;

  @override
  State<DiceNextApp> createState() => _DiceNextAppState();
}

class _DiceNextAppState extends State<DiceNextApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = buildAppRouter();
    AndroidBridge.setOpenRouteHandler((route) {
      if (!mounted) return;
      _router.push(route);
    });
  }

  @override
  void dispose() {
    AndroidBridge.setOpenRouteHandler(null);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: widget.appState,
      child: Consumer<AppState>(
        builder: (context, app, _) {
          final pers = app.personalization;
          return MaterialApp.router(
            title: 'Dice!Next',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(pers),
            darkTheme: AppTheme.dark(pers),
            themeMode: app.themeMode,
            themeAnimationDuration: const Duration(milliseconds: 160),
            themeAnimationCurve: Curves.easeOutCubic,
            locale: app.locale,
            supportedLocales: [
              for (final lang in supportedAppLanguages) lang.locale,
            ],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (ctx, child) {
              final mq = MediaQuery.of(ctx);
              final tokens = AppTokens.of(ctx);
              final isDark = Theme.of(ctx).brightness == Brightness.dark;
              Widget content = child ?? const SizedBox.shrink();
              DesktopShell.instance.updateLabels(
                show: ctx.tr('app_native.desktop.tray_show'),
                web: ctx.tr('app_native.desktop.tray_web'),
                quit: ctx.tr('app_native.desktop.tray_quit'),
              );

              if (!kIsWeb && pers.hasWallpaper) {
                final baseSolid =
                    isDark ? const Color(0xFF0E1015) : const Color(0xFFE8EAF0);
                Widget wallpaper = Image.file(
                  File(pers.wallpaperPath),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                );
                if (pers.wallpaperBlur > 0.2) {
                  wallpaper = ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: pers.wallpaperBlur,
                      sigmaY: pers.wallpaperBlur,
                    ),
                    child: wallpaper,
                  );
                }
                content = Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: baseSolid),
                    IgnorePointer(
                      child: Opacity(
                        opacity: pers.wallpaperOpacity,
                        child: wallpaper,
                      ),
                    ),
                    if (tokens.frostBlur > 0.5)
                      IgnorePointer(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: tokens.frostBlur * 0.45,
                            sigmaY: tokens.frostBlur * 0.45,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    content,
                  ],
                );
              }

              return MediaQuery(
                data: mq.copyWith(
                  textScaler: TextScaler.linear(pers.fontScale),
                ),
                child: content,
              );
            },
            routerConfig: _router,
          );
        },
      ),
    );
  }
}
