import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'api/cookie_jar.dart';
import 'api/core_api_client.dart';
import 'l10n/app_localizations.dart';
import 'layout/app_router.dart';
import 'pages/settings_page.dart';
import 'platform/android_bridge.dart';
import 'platform/bundled_core_host.dart';
import 'platform/core_discovery.dart';
import 'platform/desktop_shell.dart';
import 'platform/macos_edit_bridge.dart';
import 'platform/desktop_windows.dart';
import 'platform/performance_sampler.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'theme/theme_crossfade.dart';
import 'theme/app_tokens.dart';
import 'update/app_updater.dart';
import 'utils/client_error_logs.dart';
import 'utils/local_file_io.dart';
import 'widgets/overflow_text.dart';
import 'widgets/windows_caption_bar.dart';
import 'ws/ws_client.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final errorLogs = ClientErrorLogs.instance;
  errorLogs.installHandlers();
  await errorLogs.prepare();
  if (AndroidBridge.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  final windows = await DesktopWindows.initialize();
  MacOsEditBridge.initialize();
  AppMemorySampler.instance.start();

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
  AppUpdater.instance
    ..bundledCoreVersion = (() => appState.bundledCoreVersion)
    ..refreshBundledCoreVersion = appState.refreshBundledCoreVersion;
  await AppLocalizations.preloadAll();
  // Paint AuthGate before discovery or the first HTTP request can block.
  if (windows == null) {
    runApp(DiceNextApp(appState: appState));
  } else {
    runWidget(_DesktopAppViews(windows: windows, appState: appState));
  }

  // Before waiting for the core, so that closing the window meanwhile keeps the
  // App and its cores running.
  await DesktopShell.instance.initTray(TrayActions(
    openWeb: () =>
        unawaited(CoreDiscovery.openInExternalBrowser(appState.coreUrl)),
    openFolder: () {
      final folder = appState.trayCore?.dataDir;
      if (folder != null) unawaited(openLocalFolder(folder));
    },
    quit: BundledCoreHost.instance.quitApp,
  ));
  await appState.initialize(autoProbe: true);
  AppUpdater.instance.startAutoCheck();
}

final _supportedLocales = [for (final lang in supportedAppLanguages) lang.locale];
const _localizationDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

class _DesktopAppViews extends StatefulWidget {
  const _DesktopAppViews({required this.windows, required this.appState});

  final DesktopWindows windows;
  final AppState appState;

  @override
  State<_DesktopAppViews> createState() => _DesktopAppViewsState();
}

class _DesktopAppViewsState extends State<_DesktopAppViews>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() => setState(() {});

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: widget.windows,
      child: Consumer<DesktopWindows>(
        child: DiceNextApp(appState: widget.appState),
        builder: (context, windows, mainApp) {
          final views = {
            for (final view in WidgetsBinding.instance.platformDispatcher.views)
              view.viewId: view,
          };
          final main = views[windows.mainViewId];
          final settings = views[windows.settingsViewId];
          return ViewCollection(
            views: [
              if (main != null) View(view: main, child: mainApp!),
              if (settings != null && windows.settingsPage != null)
                View(
                  key: ValueKey(settings.viewId),
                  view: settings,
                  child: _DesktopSettingsApp(
                    appState: widget.appState,
                    onClose: windows.closeSettings,
                    nativeFrame: windows.isWindows,
                    page: windows.settingsPage!,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _DesktopSettingsApp extends StatelessWidget {
  const _DesktopSettingsApp({
    required this.appState,
    required this.onClose,
    required this.page,
    this.nativeFrame = false,
  });

  final AppState appState;
  final VoidCallback onClose;
  final Widget page;
  final bool nativeFrame;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: appState,
    child: Consumer<AppState>(
      builder: (context, app, _) => ThemeModeCrossfade(
        themeMode: app.shownThemeMode,
        builder: (context, themeMode, themeDuration) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(app.personalization, app.skin),
        darkTheme: AppTheme.dark(app.personalization, app.skin),
        themeMode: themeMode,
        themeAnimationDuration: themeDuration,
        themeAnimationCurve: AppTheme.transitionCurve,
        locale: app.locale,
        supportedLocales: _supportedLocales,
        localizationsDelegates: _localizationDelegates,
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(app.personalization.fontScale),
            ),
            child: OverflowTextScope(
              scroll: app.personalization.scrollLongText,
              child: SettingsWindowSurface(
                nativeFrame: nativeFrame,
                child: child!,
              ),
            ),
          );
        },
        home: Builder(
          builder: (context) => Scaffold(
            backgroundColor: AppTokens.of(context).background,
            body: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): onClose,
              },
              child: (app.authPhase == AuthGatePhase.authenticated ||
                      app.restartingCore)
                  ? page
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
      ),
    ),
  );
}

class DiceNextApp extends StatefulWidget {
  const DiceNextApp({super.key, required this.appState});

  final AppState appState;

  @override
  State<DiceNextApp> createState() => _DiceNextAppState();
}

class _DiceNextAppState extends State<DiceNextApp> {
  late final GoRouter _router;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _router = buildAppRouter();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _lifecycle = AppLifecycleListener(onResume: () {
        // The isolated service may have restarted on a new port in the background.
        final app = widget.appState;
        if (app.initialized && app.hasBundledCore &&
            !app.startingBundledCore && !app.restartingCore) {
          unawaited(app.refreshBundledCoreStatus());
        }
      });
    }
    AndroidBridge.setOpenRouteHandler((route) {
      if (!mounted) return;
      _router.push(route);
    });
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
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
          return ThemeModeCrossfade(
            themeMode: app.shownThemeMode,
            builder: (context, themeMode, themeDuration) => MaterialApp.router(
            title: 'Dice!Next',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(pers, app.skin),
            darkTheme: AppTheme.dark(pers, app.skin),
            themeMode: themeMode,
            themeAnimationDuration: themeDuration,
            themeAnimationCurve: AppTheme.transitionCurve,
            locale: app.locale,
            supportedLocales: _supportedLocales,
            localizationsDelegates: _localizationDelegates,
            builder: (ctx, child) {
              final mq = MediaQuery.of(ctx);
              final isDark = Theme.of(ctx).brightness == Brightness.dark;
              Widget content = child ?? const SizedBox.shrink();
              DesktopShell.instance.updateTray((
                show: ctx.tr('app_native.desktop.tray_show'),
                web: ctx.tr('app_native.desktop.tray_web'),
                folder: ctx.tr('app_native.desktop.tray_folder'),
                autostart: ctx.tr('settings.autostart'),
                quit: ctx.tr('app_native.desktop.tray_quit'),
                localCore: app.trayCore?.dataDir != null,
              ));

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
                    content,
                  ],
                );
              }

              if (AndroidBridge.isAndroid) {
                content = AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
                    systemStatusBarContrastEnforced: false,
                    systemNavigationBarColor: Colors.transparent,
                    systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
                    systemNavigationBarContrastEnforced: false,
                  ),
                  child: content,
                );
              }

              return MediaQuery(
                data: mq.copyWith(
                  textScaler: TextScaler.linear(pers.fontScale),
                ),
                child: OverflowTextScope(
                  scroll: pers.scrollLongText,
                  child: DesktopShell.supported &&
                          app.authPhase != AuthGatePhase.authenticated
                      ? Column(
                          children: [
                            const WindowsCaptionBar(),
                            Expanded(child: content),
                          ],
                        )
                      : content,
                ),
              );
            },
            routerConfig: _router,
            ),
          );
        },
      ),
    );
  }
}
