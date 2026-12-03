import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'api/cookie_jar.dart';
import 'api/core_api_client.dart';
import 'auth/auth_gate.dart';
import 'l10n/app_localizations.dart';
import 'layout/app_router.dart';
import 'pages/settings_page.dart';
import 'platform/android_bridge.dart';
import 'platform/core_discovery.dart';
import 'platform/desktop_shell.dart';
import 'platform/macos_edit_bridge.dart';
import 'platform/macos_windows.dart';
import 'platform/windows_settings_window.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'theme/app_tokens.dart';
import 'ws/ws_client.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsOnly =
      supportsWindowsSettingsWindow && args.contains(windowsSettingsArgument);
  final windows = await MacOsWindows.initialize();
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
    enableWs: !settingsOnly,
  );
  await AppLocalizations.preloadAll();
  await appState.initialize(autoProbe: true, discoverLocalCore: !settingsOnly);
  if (settingsOnly) {
    runApp(_WindowsSettingsApp(appState: appState));
    return;
  }
  await DesktopShell.instance.initTray(webUrl: () => appState.coreUrl);

  if (windows == null) {
    runApp(DiceNextApp(appState: appState));
  } else {
    runWidget(_MacOsAppViews(windows: windows, appState: appState));
  }
}

final _supportedLocales = [for (final lang in supportedAppLanguages) lang.locale];
const _localizationDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

class _MacOsAppViews extends StatefulWidget {
  const _MacOsAppViews({required this.windows, required this.appState});

  final MacOsWindows windows;
  final AppState appState;

  @override
  State<_MacOsAppViews> createState() => _MacOsAppViewsState();
}

class _MacOsAppViewsState extends State<_MacOsAppViews>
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
      child: Consumer<MacOsWindows>(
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

class _WindowsSettingsApp extends StatefulWidget {
  const _WindowsSettingsApp({required this.appState});

  final AppState appState;

  @override
  State<_WindowsSettingsApp> createState() => _WindowsSettingsAppState();
}

class _WindowsSettingsAppState extends State<_WindowsSettingsApp> {
  Map<String, Object?>? _request;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    windowsSettingsChannel.setMethodCallHandler((call) async {
      if (call.method == 'requestChanged' && call.arguments is Map) {
        _showRequest(Map<String, Object?>.from(call.arguments as Map));
      }
    });
    unawaited(_loadRequest());
  }

  Future<void> _loadRequest() async {
    final request = await windowsSettingsChannel
        .invokeMapMethod<String, Object?>('request');
    if (_request == null && request != null) _showRequest(request);
  }

  void _showRequest(Map<String, Object?> request) {
    if (!mounted) return;
    setState(() {
      _request = request;
      _revision++;
    });
  }

  void _close() =>
      unawaited(windowsSettingsChannel.invokeMethod<void>('close'));

  void _handleDrag(PointerEvent event) {
    if (event is PointerDownEvent) {
      unawaited(
        windowsSettingsChannel.invokeMethod<void>('dragStart', [
          event.position.dx,
          event.position.dy,
        ]),
      );
    } else if (event is PointerMoveEvent) {
      unawaited(windowsSettingsChannel.invokeMethod<void>('dragMove'));
    } else {
      unawaited(windowsSettingsChannel.invokeMethod<void>('dragEnd'));
    }
  }

  @override
  void dispose() {
    windowsSettingsChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _DesktopSettingsApp(
    appState: widget.appState,
    onClose: _close,
    showAuthGate: true,
    page: _request == null
        ? const SizedBox.shrink()
        : SettingsPage(
            key: ValueKey(_revision),
            inModal: true,
            initialSection: _request!['section'] as String?,
            initialScope: _request!['scope'] as String?,
            initialTarget: _request!['target'] as String?,
            onCloseModal: _close,
            onNativeDrag: _handleDrag,
          ),
  );
}

class _DesktopSettingsApp extends StatelessWidget {
  const _DesktopSettingsApp({
    required this.appState,
    required this.onClose,
    required this.page,
    this.showAuthGate = false,
  });

  final AppState appState;
  final VoidCallback onClose;
  final Widget page;
  final bool showAuthGate;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: appState,
    child: Consumer<AppState>(
      builder: (context, app, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(app.personalization),
        darkTheme: AppTheme.dark(app.personalization),
        themeMode: app.themeMode,
        locale: app.locale,
        supportedLocales: _supportedLocales,
        localizationsDelegates: _localizationDelegates,
        builder: (context, child) {
          final tokens = AppTokens.of(context);
          // The Win32 settings host clips the native outer window region.
          final corners = showAuthGate
              ? BorderRadius.zero
              : BorderRadius.circular(tokens.r(12));
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(app.personalization.fontScale),
            ),
            child: ClipRRect(
              borderRadius: corners,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: corners,
                  border: Border.all(
                    color: tokens.border,
                    width: 1 / MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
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
              child: showAuthGate
                  ? AuthGate(child: page)
                  : app.authPhase == AuthGatePhase.authenticated
                  ? page
                  : const SizedBox.shrink(),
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
            supportedLocales: _supportedLocales,
            localizationsDelegates: _localizationDelegates,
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
