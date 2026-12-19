import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../auth/auth_gate.dart';
import '../pages/about_page.dart';
import '../pages/adapters_page.dart';
import '../pages/chat_page.dart';
import '../pages/dashboard_page.dart';
import '../pages/data_pages.dart';
import '../pages/extensions_hub_page.dart';
import '../pages/runtime_logs_page.dart';
import '../pages/settings_page.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import 'app_shell.dart';

/// Coordinates whether a GoRouter route was pushed on mobile so [_studioPage]
/// plays an authentic opaque push/pop horizontal slide (1.0 -> 0.0 on enter,
/// 0.0 -> 1.0 on pop) while preserving the underlying page & scroll position!
class AppRouteTransitionDirection {
  static bool _nextPush = false;

  static void markPush() => _nextPush = true;

  static bool consumePush() {
    final v = _nextPush;
    _nextPush = false;
    return v;
  }
}

bool _isPrimaryTabPath(String path) =>
    path == '/' ||
    path == '/chat' ||
    path == '/playground' ||
    path == '/runtime-logs' ||
    path == '/extensions';

/// Route-scoped [StudioShellScope] proxy + route-level [PopScope].
///
/// Isolates local in-page back handlers (`SettingsPage` N-level stack,
/// `ChatPage` room/settings stack, `GroupsPage`/`PlayersPage` detail,
/// Extension drill-down pages) to THIS exact [ModalRoute] so:
/// 1. Android / Xiaomi system edge-swipe (`<-`) ALWAYS intercepts at THIS route
///    and pops ONE in-page level instead of skipping straight back to the menu!
/// 2. Background routes underneath a newly pushed route (e.g. `GroupsPage`
///    detail underneath pushed `/sub/chat`) NEVER hijack foreground back events!
/// 3. Route-level horizontal swipe-back on [_StudioPageRoute] reactively yields
///    to in-page [StudioDirectionalSwitcher] whenever `hasLocalBack` is true!
class _StudioRouteShellProxy extends StatefulWidget {
  const _StudioRouteShellProxy({
    required this.hasLocalBackNotifier,
    required this.enablePopScope,
    required this.child,
  });

  final ValueNotifier<bool> hasLocalBackNotifier;
  final bool enablePopScope;
  final Widget child;

  @override
  State<_StudioRouteShellProxy> createState() => _StudioRouteShellProxyState();
}

/// Proxies currently mounted, so the desktop caption Back can close the
/// foreground page's own detail layer before leaving the page.
final Set<_StudioRouteShellProxyState> _liveRouteProxies = {};

_StudioRouteShellProxyState? _foregroundProxyWithBack() {
  for (final p in _liveRouteProxies) {
    if (!p.mounted || !p._hasLocalBack) continue;
    if (ModalRoute.of(p.context)?.isCurrent ?? false) return p;
  }
  return null;
}

/// True when the foreground page has an in-page layer (e.g. a group's
/// detail) that Back should close first.
bool studioRouteHasLocalBack() => _foregroundProxyWithBack() != null;

/// Closes the foreground page's topmost in-page layer; false when none.
bool studioRouteLocalBack() {
  final p = _foregroundProxyWithBack();
  if (p == null) return false;
  p._popLocal();
  return true;
}

class _StudioRouteShellProxyState extends State<_StudioRouteShellProxy> {
  final List<StudioBackRegistration> _routeBackHandlers = [];
  final ValueNotifier<int> _routeBackRevision = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _liveRouteProxies.add(this);
  }

  @override
  void dispose() {
    _liveRouteProxies.remove(this);
    _routeBackRevision.dispose();
    super.dispose();
  }

  void _popLocal() {
    for (var i = _routeBackHandlers.length - 1; i >= 0; i--) {
      final reg = _routeBackHandlers[i];
      if (reg.canBack()) {
        reg.onBack();
        _syncBackState();
        StudioShellScope.maybeOf(context)?.notifyBackStateChanged();
        return;
      }
    }
  }

  bool get _hasLocalBack {
    for (var i = _routeBackHandlers.length - 1; i >= 0; i--) {
      if (_routeBackHandlers[i].canBack()) return true;
    }
    return false;
  }

  void _applyBackStateNow() {
    if (!mounted) return;
    final hasLocal = _hasLocalBack;
    if (widget.hasLocalBackNotifier.value != hasLocal) {
      widget.hasLocalBackNotifier.value = hasLocal;
    }
    _routeBackRevision.value++;
  }

  void _syncBackState() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyBackStateNow());
      return;
    }
    _applyBackStateNow();
  }

  void _register(StudioBackRegistration reg) {
    if (!_routeBackHandlers.contains(reg)) {
      _routeBackHandlers.add(reg);
      _syncBackState();
    }
  }

  void _unregister(StudioBackRegistration reg) {
    if (_routeBackHandlers.remove(reg)) {
      _syncBackState();
    }
  }

  void _handleBack(StudioShellScope? parent) {
    for (var i = _routeBackHandlers.length - 1; i >= 0; i--) {
      final reg = _routeBackHandlers[i];
      if (reg.canBack()) {
        reg.onBack();
        _syncBackState();
        parent?.notifyBackStateChanged();
        return;
      }
    }
    parent?.goBack();
  }

  @override
  Widget build(BuildContext context) {
    final parent = StudioShellScope.maybeOf(context);
    if (parent == null) return widget.child;

    return ListenableBuilder(
      listenable: _routeBackRevision,
      builder: (ctx, child) {
        final hasLocal = _hasLocalBack;
        final scoped = StudioShellScope(
          openCommandPalette: parent.openCommandPalette,
          openDrawer: parent.openDrawer,
          drawerOpenNotifier: parent.drawerOpenNotifier,
          backRevision: _routeBackRevision,
          checkHasLocalBack: () => _hasLocalBack,
          mobileDrawerBuilder: parent.mobileDrawerBuilder,
          pushRoute: parent.pushRoute,
          selectBottomTab: parent.selectBottomTab,
          goBack: () => _handleBack(parent),
          onInteractiveRoutePopped: parent.onInteractiveRoutePopped,
          leaveGuards: parent.leaveGuards,
          registerBackHandler: _register,
          unregisterBackHandler: _unregister,
          notifyBackStateChanged: () {
            _syncBackState();
            parent.notifyBackStateChanged();
          },
          isMobileShell: parent.isMobileShell,
          canGoBack: parent.canGoBack || hasLocal,
          hasLocalBack: hasLocal,
          hideBottomBar: _routeBackHandlers.any((reg) => reg.hidesBottomBar?.call() ?? false),
          inlineBackTarget: parent.inlineBackTarget,
          inlineBackLabel: parent.inlineBackLabel,
          child: child!,
        );

        if (!widget.enablePopScope) return scoped;

        return PopScope(
          canPop: !hasLocal,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _hasLocalBack) {
              _handleBack(parent);
            }
          },
          child: scoped,
        );
      },
      child: widget.child,
    );
  }
}

/// Interactive 1:1 finger-following slide route on mobile + zero-overlap
/// smooth transitions on desktop & primary shell host.
class _StudioPage extends Page<void> {
  const _StudioPage({
    required super.key,
    required this.child,
    required this.path,
    required this.useOpaqueSlide,
    required this.isPrimaryTabRoot,
    required this.isFullBleedTop,
    this.wrapWithRouteChrome = true,
    this.enableRoutePopScope = true,
  });

  final Widget child;
  final String path;
  final bool useOpaqueSlide;
  final bool isPrimaryTabRoot;
  final bool isFullBleedTop;
  final bool wrapWithRouteChrome;
  final bool enableRoutePopScope;

  @override
  Route<void> createRoute(BuildContext context) {
    return _StudioPageRoute(page: this);
  }
}

class _StudioPageRoute extends PageRoute<void> {
  _StudioPageRoute({required _StudioPage page}) : super(settings: page);

  _StudioPage get _page => settings as _StudioPage;

  final ValueNotifier<bool> _hasLocalBackNotifier = ValueNotifier<bool>(false);
  bool _coveredByOpaqueSlide = false;
  bool _userGestureActive = false;
  bool _settlingDrag = false;
  double _dragWidth = 390.0;

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => _page.useOpaqueSlide
      ? const Duration(milliseconds: 260)
      : _desktopFadeDuration;

  @override
  Duration get reverseTransitionDuration => transitionDuration;

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (nextRoute is _StudioPageRoute && nextRoute._page.useOpaqueSlide) {
      _coveredByOpaqueSlide = true;
    } else if (nextRoute != null) {
      _coveredByOpaqueSlide = false;
    }
  }

  @override
  void dispose() {
    if (_userGestureActive) {
      _userGestureActive = false;
      navigator?.didStopUserGesture();
    }
    _hasLocalBackNotifier.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    if (!isCurrent || _settlingDrag || controller == null || navigator == null) {
      return;
    }
    _userGestureActive = true;
    navigator!.didStartUserGesture();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_userGestureActive || controller == null) return;
    final delta = details.delta.dx / _dragWidth;
    controller!.value = (controller!.value - delta).clamp(0.0, 1.0);
  }

  Future<void> _onDragEnd(DragEndDetails details, BuildContext ctx) async {
    if (!_userGestureActive || controller == null || navigator == null) return;
    _settlingDrag = true;
    final vx = details.velocity.pixelsPerSecond.dx;
    final progress = (1.0 - controller!.value).clamp(0.0, 1.0);
    final shouldPop = progress >= 0.28 || (progress > 0.05 && vx >= 360);

    try {
      if (shouldPop) {
        final remainingMs = ((1.0 - progress) * 260).round().clamp(140, 260);
        await controller!.animateTo(
          0.0,
          duration: Duration(milliseconds: remainingMs),
          curve: Curves.easeOutCubic,
        );
        if (isCurrent && navigator != null) {
          final shell = ctx.mounted ? StudioShellScope.maybeOf(ctx) : null;
          navigator!.pop();
          shell?.onInteractiveRoutePopped();
        }
      } else {
        final backMs = (progress * 220).round().clamp(120, 220);
        await controller!.animateTo(
          1.0,
          duration: Duration(milliseconds: backMs),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _settlingDrag = false;
      if (_userGestureActive) {
        _userGestureActive = false;
        navigator?.didStopUserGesture();
      }
    }
  }

  Future<void> _onDragCancel() async {
    if (!_userGestureActive || controller == null || navigator == null) return;
    _settlingDrag = true;
    try {
      await controller!.animateTo(
        1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _settlingDrag = false;
      if (_userGestureActive) {
        _userGestureActive = false;
        navigator?.didStopUserGesture();
      }
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final Widget body = _page.wrapWithRouteChrome
        ? StudioMobileRouteChrome(
            path: _page.path,
            isPrimaryTabRoot: _page.isPrimaryTabRoot,
            isFullBleedTop: _page.isFullBleedTop,
            child: _page.child,
          )
        : _page.child;

    return _StudioRouteShellProxy(
      hasLocalBackNotifier: _hasLocalBackNotifier,
      enablePopScope: _page.enableRoutePopScope,
      child: body,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMobile = MediaQuery.sizeOf(context).width < 860;
    final drawMobileBackground = isMobile && _page.wrapWithRouteChrome;
    final pageBg = _page.isFullBleedTop
        ? (isDark ? const Color(0xFF111216) : const Color(0xFFF2F3F5))
        : tokens.card;

    final bool linearGesture =
        _userGestureActive || (navigator?.userGestureInProgress ?? false);

    if (_page.useOpaqueSlide) {
      final Animation<double> effectiveAnim = linearGesture
          ? animation
          : CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeOutCubic,
            );
      final Animation<double> effectiveSecondary = linearGesture
          ? secondaryAnimation
          : CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeOutCubic,
            );

      final slideIn = Tween<Offset>(
        begin: const Offset(1.0, 0),
        end: Offset.zero,
      ).animate(effectiveAnim);

      final parallaxOut = Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.08, 0),
      ).animate(effectiveSecondary);

      return LayoutBuilder(
        builder: (ctx, box) {
          if (box.maxWidth.isFinite && box.maxWidth > 0) {
            _dragWidth = box.maxWidth;
          }
          return ValueListenableBuilder<bool>(
            valueListenable: _hasLocalBackNotifier,
            builder: (gCtx, hasLocal, routeChild) {
              final canDragThisRoute = isMobile && isCurrent && !hasLocal;
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: canDragThisRoute ? _onDragStart : null,
                onHorizontalDragUpdate: canDragThisRoute ? _onDragUpdate : null,
                onHorizontalDragEnd:
                    canDragThisRoute ? (d) => _onDragEnd(d, gCtx) : null,
                onHorizontalDragCancel:
                    canDragThisRoute ? _onDragCancel : null,
                child: routeChild,
              );
            },
            child: SlideTransition(
              position: parallaxOut,
              child: SlideTransition(
                position: slideIn,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pageBg,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: isDark ? 0.36 : 0.10),
                        blurRadius: 16,
                        offset: const Offset(-4, 0),
                      ),
                    ],
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      );
    }

    // Underlying primary shell being uncovered by an opaque pushed route:
    // stays 100% opaque & intact with subtle -0.08 parallax + light scrim!
    if (isMobile && _coveredByOpaqueSlide) {
      final Animation<double> effectiveSecondary = linearGesture
          ? secondaryAnimation
          : CurvedAnimation(
              parent: secondaryAnimation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeOutCubic,
            );
      final parallaxOut = Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.08, 0),
      ).animate(effectiveSecondary);

      return SlideTransition(
        position: parallaxOut,
        child: AnimatedBuilder(
          animation: effectiveSecondary,
          builder: (ctx, c) {
            final dim = effectiveSecondary.value * (isDark ? 0.18 : 0.06);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (drawMobileBackground)
                  ColoredBox(color: pageBg, child: c)
                else
                  ?c,
                if (dim > 0.002)
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dim),
                    ),
                  ),
              ],
            );
          },
          child: child,
        ),
      );
    }

    return _fadeThrough(
      animation,
      secondaryAnimation,
      drawMobileBackground ? ColoredBox(color: pageBg, child: child) : child,
      isDesktop: !isMobile,
    );
  }
}

const _desktopFadeDuration = Duration(milliseconds: 210);
const _desktopFadeHandoff = 0.27;

Widget _fadeThrough(
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child, {
  required bool isDesktop,
}) {
  final exitEnd = isDesktop ? _desktopFadeHandoff : 0.35;
  final enterStart = isDesktop ? _desktopFadeHandoff : 0.38;
  final outgoingOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
    CurvedAnimation(
      parent: secondaryAnimation,
      curve: Interval(0.0, exitEnd, curve: Curves.easeOut),
      reverseCurve: Interval(0.0, exitEnd, curve: Curves.easeIn),
    ),
  );
  final incomingOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
    CurvedAnimation(
      parent: animation,
      curve: Interval(enterStart, 1.0,
          curve: isDesktop ? Curves.easeOutSine : Curves.easeOutCubic),
      reverseCurve: Interval(enterStart, 1.0, curve: Curves.easeIn),
    ),
  );
  final incomingSlide = Tween<Offset>(
    begin: const Offset(0, 0.012),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: animation,
      curve: Interval(enterStart, 1.0, curve: Curves.easeOutCubic),
    ),
  );

  final fade = FadeTransition(
    opacity: outgoingOpacity,
    child: FadeTransition(
      opacity: incomingOpacity,
      child: SlideTransition(
        position: incomingSlide,
        child: child,
      ),
    ),
  );
  if (!isDesktop) return fade;

  return SlideTransition(
    position: secondaryAnimation.drive(Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, -0.008),
    ).chain(CurveTween(curve: const Interval(0, _desktopFadeHandoff)))),
    child: fade,
  );
}

Page<void> _studioPage(
  BuildContext context,
  GoRouterState state,
  Widget child, {
  bool isSubPage = false,
}) {
  final isMobile = MediaQuery.sizeOf(context).width < 860;
  final isPushed = AppRouteTransitionDirection.consumePush();
  final useOpaqueSlide = isMobile && (isSubPage || isPushed);
  final path = state.uri.path;

  return _StudioPage(
    // Keep the same route when crossing the desktop breakpoint.
    key: state.pageKey,
    child: child,
    path: path,
    useOpaqueSlide: useOpaqueSlide,
    isPrimaryTabRoot: !isSubPage && !isPushed && _isPrimaryTabPath(path),
    isFullBleedTop: const {
      '/settings',
      '/about',
      '/ai',
      '/replies',
      '/qq-official',
      '/data',
      '/players',
      '/logs',
      '/files',
      '/permissions',
      '/modules',
      '/rules',
      '/decks',
      '/commands',
      '/help',
    }.contains(path),
  );
}

/// Smooth, zero-blank-frame cross-dissolve for the 4 primary tabs inside
/// [StudioMobilePrimaryShell]. The floating bottom bar stays 100% mounted and
/// stationary while only the tab body dissolves cleanly!
Page<void> _primaryTabBodyPage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  final path = state.uri.path;
  final isDesktop = MediaQuery.sizeOf(context).width >= 860;
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: isDesktop
        ? _desktopFadeDuration
        : const Duration(milliseconds: 160),
    reverseTransitionDuration: isDesktop
        ? _desktopFadeDuration
        : const Duration(milliseconds: 140),
    child: StudioMobilePrimaryTabFrame(path: path, child: child),
    transitionsBuilder: (ctx, animation, secondaryAnimation, c) {
      final isDesktop = MediaQuery.sizeOf(ctx).width >= 860;
      final hasWallpaper = ctx.select<AppState, bool>(
        (app) => app.personalization.hasWallpaper,
      );
      if (isDesktop || hasWallpaper) {
        return _fadeThrough(
          animation, secondaryAnimation, c, isDesktop: isDesktop,
        );
      }
      final tokens = AppTokens.of(ctx);
      final fade = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: fade,
        child: ColoredBox(color: tokens.card, child: c),
      );
    },
  );
}

Widget _sessionChatPage(String? initialRoomId) {
  return Consumer<ChatSession>(
    builder: (context, session, _) => ChatPage(
      key: ValueKey((session, initialRoomId)),
      session: session,
      initialRoomId: initialRoomId,
    ),
  );
}

/// Complete native application router covering all Dice!Next WebUI modules plus
/// the native 4-tab primary destinations (`/`, `/chat`, `/runtime-logs`,
/// `/extensions`) and hierarchical query-parameterized `/settings`.
///
/// Architecture:
/// - Outer [ShellRoute]: [AuthGate] (under root [Navigator] & [Overlay])
/// - Middle [ShellRoute]: [AppShell] (desktop left rail + mobile shell scope)
/// - Inner [ShellRoute]: [StudioMobilePrimaryShell] (keeps the 4-tab floating
///   bottom bar & persistent Drawer host 100% mounted across tab switches!)
/// - Sibling routes on [appShellNavKey]: pushed sub-pages (`/settings`,
///   `/adapters`, `/decks`, `/ai`, `/sub/runtime-logs`, `/sub/chat`, etc.)
///   slide 100% opaquely OVER the bottom bar and open Drawer!
GoRouter buildAppRouter({String initialLocation = '/'}) {
  final rootNavKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final authNavKey = GlobalKey<NavigatorState>(debugLabel: 'auth');
  final appShellNavKey = GlobalKey<NavigatorState>(debugLabel: 'appShell');
  final primaryTabsNavKey =
      GlobalKey<NavigatorState>(debugLabel: 'primaryTabs');

  return GoRouter(
    navigatorKey: rootNavKey,
    initialLocation: initialLocation,
    routes: [
      ShellRoute(
        navigatorKey: authNavKey,
        builder: (context, state, child) {
          return AuthGate(
            child: Selector<AppState, (String, String)>(
              selector: (_, app) => (app.activeConnectionId, app.coreUrl),
              builder: (_, connection, navigator) => Provider<ChatSession>(
                key: ValueKey(connection),
                create: (_) => ChatSession(),
                child: navigator,
              ),
              child: DesktopSettingsHost(child: child),
            ),
          );
        },
        routes: [
          ShellRoute(
            navigatorKey: appShellNavKey,
            builder: (context, state, child) {
              return AppShell(
                currentPath: state.uri.path,
                currentLocation: state.uri.toString(),
                child: child,
              );
            },
            routes: [
              // ── Persistent 4-Tab Primary Mobile Shell ─────────────────
              ShellRoute(
                navigatorKey: primaryTabsNavKey,
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state, child) => _StudioPage(
                  key: const ValueKey('studio-primary-tabs-shell'),
                  path: state.uri.path,
                  useOpaqueSlide: false,
                  isPrimaryTabRoot: true,
                  isFullBleedTop: false,
                  wrapWithRouteChrome: false,
                  enableRoutePopScope: false,
                  child: StudioMobilePrimaryShell(
                    currentPath: state.uri.path,
                    child: child,
                  ),
                ),
                routes: [
                  GoRoute(
                    path: '/',
                    pageBuilder: (context, state) => _primaryTabBodyPage(
                      context,
                      state,
                      const DashboardPage(),
                    ),
                  ),
                  GoRoute(
                    path: '/chat',
                    pageBuilder: (context, state) => _primaryTabBodyPage(
                      context,
                      state,
                      _sessionChatPage(state.uri.queryParameters['room']),
                    ),
                  ),
                  GoRoute(
                    path: '/playground',
                    pageBuilder: (context, state) => _primaryTabBodyPage(
                      context,
                      state,
                      _sessionChatPage('sim:group'),
                    ),
                  ),
                  GoRoute(
                    path: '/runtime-logs',
                    pageBuilder: (context, state) => _primaryTabBodyPage(
                      context,
                      state,
                      const RuntimeLogsPage(),
                    ),
                  ),
                  GoRoute(
                    path: '/extensions',
                    pageBuilder: (context, state) => _primaryTabBodyPage(
                      context,
                      state,
                      const ExtensionsHubPage(),
                    ),
                  ),
                ],
              ),

              // ── Pushed Mobile Sub-Routes for Primary Pages ────────────
              // Launching Chat/Logs/Extensions from Dashboard quick cards,
              // Groups/Players "打开聊天", or Drawer pushes cleanly OVER the
              // bottom bar and returns directly to its exact caller!
              GoRoute(
                path: '/sub/chat',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  ChatPage(
                    initialRoomId: state.uri.queryParameters['room'],
                  ),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/sub/playground',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const ChatPage(initialRoomId: 'sim:group'),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/sub/runtime-logs',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const RuntimeLogsPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/sub/extensions',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const ExtensionsHubPage(),
                  isSubPage: true,
                ),
              ),

              // ── Extension Sub-Pages ───────────────────────────────────
              GoRoute(
                path: '/modules',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const ModulesPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/rules',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const RulesPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/decks',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const DecksPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/replies',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) {
                  final isDesktop = MediaQuery.sizeOf(context).width >= 860;
                  final sec = state.uri.queryParameters['section'];
                  return _studioPage(
                    context,
                    state,
                    RepliesPage(
                      initialCategory: sec,
                      startInMobileDetail: !isDesktop && sec != null,
                    ),
                    isSubPage: true,
                  );
                },
              ),
              GoRoute(
                path: '/qq-official',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) {
                  final isDesktop = MediaQuery.sizeOf(context).width >= 860;
                  return _studioPage(
                    context,
                    state,
                    RepliesPage(
                      initialCategory:
                          state.uri.queryParameters['section'] ?? 'qq_menu',
                      startInMobileDetail: !isDesktop,
                    ),
                    isSubPage: true,
                  );
                },
              ),
              GoRoute(
                path: '/commands',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const CommandsPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/help',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const HelpDocsPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/ai',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) {
                  final isDesktop = MediaQuery.sizeOf(context).width >= 860;
                  final sec = state.uri.queryParameters['section'];
                  return _studioPage(
                    context,
                    state,
                    AiPage(
                      initialCategory: sec,
                      initialPart: state.uri.queryParameters['part'],
                      startInMobileDetail: !isDesktop && sec != null,
                    ),
                    isSubPage: true,
                  );
                },
              ),
              GoRoute(
                path: '/data',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const DataHubPage(),
                  isSubPage: true,
                ),
              ),

              // ── Connections & Analytics ───────────────────────────────
              GoRoute(
                path: '/adapters',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const AdaptersPage(),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/statistics',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const StatisticsPage(),
                  isSubPage: true,
                ),
              ),

              // ── Data Management ───────────────────────────────────────
              GoRoute(
                path: '/groups',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  GroupsPage(initialPart: state.uri.queryParameters['part']),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/players',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  PlayersPage(initialPart: state.uri.queryParameters['part']),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/logs',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  GameLogsPage(initialPart: state.uri.queryParameters['part']),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/files',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  FilesPage(initialPart: state.uri.queryParameters['part']),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/permissions',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  PermissionsPage(initialPart: state.uri.queryParameters['part']),
                  isSubPage: true,
                ),
              ),

              // ── System & About ────────────────────────────────────────
              GoRoute(
                path: '/settings',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  SettingsPage(
                    initialSection: state.uri.queryParameters['section'],
                    initialScope: state.uri.queryParameters['scope'],
                    initialTarget: state.uri.queryParameters['target'],
                  ),
                  isSubPage: true,
                ),
              ),
              GoRoute(
                path: '/about',
                parentNavigatorKey: appShellNavKey,
                pageBuilder: (context, state) => _studioPage(
                  context,
                  state,
                  const AboutPage(),
                  isSubPage: true,
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
