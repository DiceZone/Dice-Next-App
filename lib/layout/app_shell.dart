import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../skin/skin_sweep.dart';
import '../skin/skin_theme.dart';
import '../api/api_compat.dart';
import '../l10n/app_localizations.dart';
import '../pages/settings_page.dart';
import '../platform/android_bridge.dart';
import '../platform/core_discovery.dart';
import '../platform/desktop_shell.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/brand_icons.dart';
import '../widgets/overflow_text.dart';
import '../widgets/studio_form_sheet.dart';
import '../widgets/v2_ui.dart';
import '../widgets/theme_switch.dart';
import '../widgets/windows_caption_bar.dart';
import 'app_nav_catalog.dart';
import 'app_router.dart';

typedef _NavItem = AppNavItem;

const List<AppNavItem> _primaryNavItems = appPrimaryNavItems;
List<AppNavItem> get _extensionSubRoutes => appExtensionsGroup.children;
List<AppNavItem> get _allSearchableItems => appAllSearchableItems;

/// Android / iOS, including tablets that otherwise use the wide desktop rail.
///
/// Widget tests default [defaultTargetPlatform] to Android, so production
/// Android is detected via [AndroidBridge.isAndroid] and tests opt in with
/// [debugDefaultTargetPlatformOverride].
bool isTouchShell(BuildContext context) {
  if (kIsWeb) return false;
  if (AndroidBridge.isAndroid) return true;
  final override = debugDefaultTargetPlatformOverride;
  if (override != null) {
    return override == TargetPlatform.android ||
        override == TargetPlatform.iOS;
  }
  return Theme.of(context).platform == TargetPlatform.iOS;
}

bool _isPrimaryPath(String path) =>
    path == '/' ||
    path == '/chat' ||
    path == '/playground' ||
    path == '/runtime-logs' ||
    path == '/control';

String _effectivePrimaryTab(String path) {
  if (path == '/playground' || path.startsWith('/chat')) return '/chat';
  if (path == '/runtime-logs') return '/runtime-logs';
  if (path == '/control' || path == '/') return path;
  return '';
}

class _OpenPaletteIntent extends Intent {
  const _OpenPaletteIntent();
}

class _HistoryBackIntent extends Intent {
  const _HistoryBackIntent();
}

class _HistoryForwardIntent extends Intent {
  const _HistoryForwardIntent();
}

/// Registration entry allowing pages with local in-page drill-down layers
/// (Settings N-level stack, Chat room/settings, Adapter inspector, etc.) to
/// hook seamlessly into the global mobile swipe-right back gesture & `<` back!
class StudioBackRegistration {
  const StudioBackRegistration({
    required this.canBack,
    required this.onBack,
    this.hidesBottomBar,
  });

  final bool Function() canBack;
  final VoidCallback onBack;
  final bool Function()? hidesBottomBar;
}

/// Immutable per-route mobile chrome metadata provided by
/// [StudioMobileRouteChrome]. Because it is bound to the route itself rather
/// than the live GoRouter location, exiting routes keep their `<` back chevron
/// and title alignment rock-steady throughout the entire pop/swipe-back slide.
class StudioRouteChromeScope extends InheritedWidget {
  const StudioRouteChromeScope({
    super.key,
    required this.showInlineBack,
    required super.child,
  });

  final bool showInlineBack;

  static bool? maybeShowInlineBack(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<StudioRouteChromeScope>()
        ?.showInlineBack;
  }

  @override
  bool updateShouldNotify(covariant StudioRouteChromeScope oldWidget) =>
      showInlineBack != oldWidget.showInlineBack;
}

/// Shared scope letting pages trigger the Command Palette (`⌘K`), open the
/// swipe-right left navigation drawer programmatically, push routes smoothly
/// on mobile (`pushRoute`), register local in-page back handlers, or invoke
/// the unified previous-page back stack (`goBack`).
class StudioShellScope extends InheritedWidget {
  const StudioShellScope({
    super.key,
    required this.openCommandPalette,
    required this.openDrawer,
    required this.drawerOpenNotifier,
    required this.backRevision,
    required this.checkHasLocalBack,
    required this.mobileDrawerBuilder,
    required this.pushRoute,
    required this.selectBottomTab,
    required this.goBack,
    required this.onInteractiveRoutePopped,
    required this.registerBackHandler,
    required this.unregisterBackHandler,
    required this.notifyBackStateChanged,
    this.leaveGuards,
    this.isMobileShell = false,
    this.canGoBack = false,
    this.hasLocalBack = false,
    this.hideBottomBar = false,
    this.inlineBackTarget,
    this.inlineBackLabel,
    super.child = const SizedBox.shrink(),
  });

  final VoidCallback openCommandPalette;
  final VoidCallback openDrawer;
  final ValueNotifier<bool> drawerOpenNotifier;
  final ValueNotifier<int> backRevision;
  final bool Function() checkHasLocalBack;
  final WidgetBuilder mobileDrawerBuilder;
  final void Function(String location, {bool fromDrawer}) pushRoute;
  final void Function(String path) selectBottomTab;
  final VoidCallback goBack;
  final VoidCallback onInteractiveRoutePopped;
  final void Function(StudioBackRegistration registration) registerBackHandler;
  final void Function(StudioBackRegistration registration) unregisterBackHandler;
  final VoidCallback notifyBackStateChanged;

  // Desktop rail and history replace a route without invoking its back handler.
  final Set<Future<bool> Function()>? leaveGuards;
  final bool isMobileShell;
  final bool canGoBack;
  final bool hasLocalBack;
  final bool hideBottomBar;
  final String? inlineBackTarget;
  final String? inlineBackLabel;

  bool get showInlineBack =>
      isMobileShell &&
      (canGoBack ||
          (inlineBackTarget != null && inlineBackTarget!.isNotEmpty));

  static StudioShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<StudioShellScope>();
  }

  /// Dashboard shortcuts share the routes, labels and icons of the command palette.
  static final shortcutDestinations = Map<String, ({String label, IconData icon})>.unmodifiable({
    for (final item in _allSearchableItems)
      if (item.path != '/') item.path: (label: item.labelKey, icon: item.icon),
  });

  /// Navigates cleanly: pushes onto the real Navigator stack on mobile (so back
  /// slides smoothly back out to the right and preserves the underlying scroll
  /// position!), and switches via `context.go` on desktop.
  static void navigate(BuildContext context, String location) {
    final shell = maybeOf(context);
    if (shell != null) {
      shell.pushRoute(location);
    } else {
      context.go(location);
    }
  }

  @override
  bool updateShouldNotify(covariant StudioShellScope oldWidget) =>
      isMobileShell != oldWidget.isMobileShell ||
      canGoBack != oldWidget.canGoBack ||
      hasLocalBack != oldWidget.hasLocalBack ||
      hideBottomBar != oldWidget.hideBottomBar ||
      inlineBackTarget != oldWidget.inlineBackTarget ||
      inlineBackLabel != oldWidget.inlineBackLabel;
}

const _workspaceTopInset = 8.0;
const _workspaceInsets = EdgeInsets.fromLTRB(8, _workspaceTopInset, 8, 8);
const _wallpaperCanvasAlpha = 0.58;

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.currentPath,
    String? currentLocation,
    required this.child,
  }) : currentLocation = currentLocation ?? currentPath;

  final String currentPath;
  final String currentLocation;
  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final ValueNotifier<bool> _mobileDrawerOpen = ValueNotifier<bool>(false);
  final ValueNotifier<int> _backRevision = ValueNotifier<int>(0);
  bool _collapsed = false;
  final _expandedGroup = ValueNotifier<String?>(null);
  final List<String> _locations = [];
  int _locationIndex = 0;

  // Local in-page back handlers (Settings N-level, Chat room/settings, Adapter detail, etc.)
  final List<StudioBackRegistration> _localBackHandlers = [];
  final _leaveGuards = <Future<bool> Function()>{};
  bool _checkingLeave = false;
  final _sidePanel = GlobalKey<StudioSidePanelHostState>();

  @override
  void initState() {
    super.initState();
    _locations.add(widget.currentLocation);
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPath != widget.currentPath) {
      // A form panel belongs to the page that opened it.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _sidePanel.currentState?.close(),
      );
    }
    final location = widget.currentLocation;
    if (oldWidget.currentLocation != location) {
      final ownerGroup = navGroupIdForLocation(location, widget.currentPath);
      if (ownerGroup != null &&
          widget.currentPath != '/extensions' &&
          widget.currentPath != '/data' &&
          ownerGroup != _expandedGroup.value) {
        _expandedGroup.value = ownerGroup;
      }
    }
    if (oldWidget.currentLocation == location ||
        _locations[_locationIndex] == location) {
      return;
    }
    _locations.removeRange(_locationIndex + 1, _locations.length);
    _locations.add(location);
    _locationIndex = _locations.length - 1;
  }

  // Desktop caption Back / Alt+←: an open in-page layer (a group's detail,
  // a settings level…) closes first, like a page the user drilled into.
  bool get _canDesktopBack =>
      _locationIndex > 0 || _hasLocalBack || studioRouteHasLocalBack();

  void _desktopBack() {
    for (var i = _localBackHandlers.length - 1; i >= 0; i--) {
      final reg = _localBackHandlers[i];
      if (reg.canBack()) {
        reg.onBack();
        _scheduleBackStateRefresh();
        return;
      }
    }
    if (studioRouteLocalBack()) {
      _scheduleBackStateRefresh();
      return;
    }
    _stepThroughHistory(-1);
  }

  void _stepThroughHistory(int step) {
    final next = _locationIndex + step;
    if (next < 0 || next >= _locations.length ||
        _locations[_locationIndex] != widget.currentLocation) {
      return;
    }
    _replaceLocation(_locations[next], historyIndex: next);
  }

  Future<void> _replaceLocation(String location, {int? historyIndex}) async {
    if (_checkingLeave || location == widget.currentLocation) return;
    final from = widget.currentLocation;
    _checkingLeave = true;
    try {
      for (final check in _leaveGuards.toList().reversed) {
        if (!await check() || !mounted || widget.currentLocation != from) return;
      }
      void go() {
        if (!mounted) return;
        if (historyIndex != null) _locationIndex = historyIndex;
        context.go(location);
      }

      // 同一个页面里换分区不播放过场。
      if (Uri.parse(location).path == widget.currentPath) return go();
      SkinSweep.run(skinPageNameOf(location), go);
    } finally {
      _checkingLeave = false;
    }
  }

  @override
  void dispose() {
    _mobileDrawerOpen.dispose();
    _backRevision.dispose();
    _expandedGroup.dispose();
    super.dispose();
  }

  void _toggleGroup(String id) {
    _expandedGroup.value = _expandedGroup.value == id ? null : id;
  }

  bool get _isMac => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  bool get _hasLocalBack {
    for (var i = _localBackHandlers.length - 1; i >= 0; i--) {
      if (_localBackHandlers[i].canBack()) return true;
    }
    return false;
  }

  bool _canRoutePop(BuildContext context) {
    try {
      return GoRouter.of(context).canPop();
    } catch (_) {
      return false;
    }
  }

  bool _hasActiveBack(BuildContext context) =>
      _hasLocalBack ||
      _canRoutePop(context) ||
      !_isPrimaryPath(widget.currentPath);

  void _registerBackHandler(StudioBackRegistration reg) {
    if (!_localBackHandlers.contains(reg)) {
      _localBackHandlers.add(reg);
      _scheduleBackStateRefresh();
    }
  }

  void _unregisterBackHandler(StudioBackRegistration reg) {
    if (_localBackHandlers.remove(reg)) {
      _scheduleBackStateRefresh();
    }
  }

  void _scheduleBackStateRefresh() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.persistentCallbacks &&
        phase != SchedulerPhase.midFrameMicrotasks) {
      _backRevision.value++;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _backRevision.value++;
      setState(() {});
    });
  }

  String _mobilePushLocation(String location) {
    final uri = Uri.tryParse(location);
    final path = uri?.path ?? location;
    String? mappedPath;
    if (path == '/runtime-logs') {
      mappedPath = '/sub/runtime-logs';
    } else if (path == '/chat') {
      mappedPath = '/sub/chat';
    } else if (path == '/playground') {
      mappedPath = '/sub/playground';
    }
    if (mappedPath == null) return location;
    if (uri == null || uri.query.isEmpty) return mappedPath;
    return Uri(path: mappedPath, query: uri.query).toString();
  }

  void _pushOrGo(
    BuildContext context,
    String location, {
    bool fromDrawer = false,
  }) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    if (isDesktop) {
      _replaceLocation(location);
      return;
    }
    final target = _mobilePushLocation(location);
    AppRouteTransitionDirection.markPush();
    context.push(target);
    _scheduleBackStateRefresh();
  }

  /// Performs one unified mobile back step:
  /// 1) Pops topmost in-page drill-down layer (Settings N-level, Chat room/settings, Adapter detail, etc.)
  /// 2) Pops the real Navigator route (`context.pop()`) — if opened from the Drawer,
  ///    the Drawer stayed open underneath so it is immediately revealed with zero bounce!
  /// 3) If on a primary tab with the Drawer open, closes the Drawer cleanly.
  void _handleBack(BuildContext context) {
    for (var i = _localBackHandlers.length - 1; i >= 0; i--) {
      final reg = _localBackHandlers[i];
      if (reg.canBack()) {
        reg.onBack();
        _scheduleBackStateRefresh();
        return;
      }
    }
    if (_canRoutePop(context)) {
      context.pop();
      _scheduleBackStateRefresh();
      return;
    }
    if (_mobileDrawerOpen.value) {
      _mobileDrawerOpen.value = false;
      _scheduleBackStateRefresh();
      return;
    }
    if (!_isPrimaryPath(widget.currentPath)) {
      final isDataChild = appDataGroup.children
          .any((e) => e.path == widget.currentPath);
      final fallback =
          _extensionSubRoutes.any((e) => e.path == widget.currentPath)
              ? '/extensions'
              : (isDataChild ? '/data' : '/');
      context.go(fallback);
    }
  }

  void _onInteractiveRoutePopped() {
    _scheduleBackStateRefresh();
  }

  void _selectBottomTab(BuildContext context, String path) {
    _mobileDrawerOpen.value = false;
    if (widget.currentPath == path && !_canRoutePop(context)) return;
    SkinSweep.run(skinPageNameOf(path), () {
      if (context.mounted) context.go(path);
    });
  }

  void _navigate(BuildContext context, String path) {
    final fromDrawer = _mobileDrawerOpen.value;
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;
    if (path == '/settings' ||
        path == '/settings?section=performance' ||
        path == '/settings?section=storage') {
      if (isDesktop) {
        showSettingsModal(context, section: Uri.parse(path).queryParameters['section']);
      } else {
        // Keep the Drawer open underneath on mobile so swiping right directly
        // reveals the already-open Drawer instead of flashing Overview!
        _pushOrGo(context, path, fromDrawer: fromDrawer);
      }
      return;
    }
    if (path == '/about') {
      if (isDesktop) {
        showSettingsModal(context, section: 'about');
      } else {
        _pushOrGo(context, '/settings?section=about', fromDrawer: fromDrawer);
      }
      return;
    }
    if (path == '/updates') {
      if (isDesktop) {
        showSettingsModal(context, section: 'updates');
      } else {
        _pushOrGo(context, '/settings?section=updates', fromDrawer: fromDrawer);
      }
      return;
    }
    if (isDesktop) {
      _replaceLocation(path);
    } else if (path == '/') {
      if (widget.currentPath == '/' && !_canRoutePop(context)) {
        _mobileDrawerOpen.value = false;
        return;
      }
      SkinSweep.run(skinPageNameOf(path), () {
        _mobileDrawerOpen.value = false;
        if (context.mounted) context.go('/');
      });
    } else {
      SkinSweep.run(skinPageNameOf(path), () {
        if (context.mounted) _pushOrGo(context, path, fromDrawer: fromDrawer);
      });
    }
  }

  Future<void> _openInBrowser(AppState app) async {
    final uri = Uri.tryParse(app.coreUrl);
    if (uri == null) return;
    if (AndroidBridge.isAndroid) {
      await AndroidBridge.openExternalUrl(uri.toString());
    } else {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _showCommandPalette(BuildContext context) async {
    final app = context.read<AppState>();
    final result = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.36),
      builder: (_) => _CommandPaletteDialog(app: app),
    );
    if (result == null || !context.mounted) return;
    if (result == 'action:theme') {
      await switchThemeMode(context, app);
    } else if (result == 'action:core') {
      await _showCoreUrlDialog(context, app);
    } else if (result == 'action:browser') {
      await _openInBrowser(app);
    } else if (result.startsWith('/')) {
      _navigate(context, result);
    }
  }

  Future<void> _showCoreUrlDialog(BuildContext context, AppState app) async {
    final l10n = AppLocalizations.of(context);
    await showStudioFormDialog(
      context,
      title: l10n.t('core.connect_title'),
      description: l10n.t('core.connect_desc'),
      fields: [
        StudioFormFieldSpec(
          key: 'url',
          label: l10n.t('core.url_label'),
          hintText: l10n.t('core.url_hint'),
          initialValue: app.coreUrl,
          monospace: true,
          autofocus: true,
        ),
      ],
      cancelLabel: l10n.t('common.cancel'),
      confirmLabel: l10n.t('core.connect_btn'),
      validator: (v) {
        final normalized = CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? '');
        return CoreDiscovery.isValidCoreUrl(normalized)
            ? null
            : l10n.t('core.url_invalid');
      },
      onSubmit: (v) =>
          app.setCoreUrl(CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? '')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 860;
    final isPrimary = _isPrimaryPath(widget.currentPath);
    final isExtSub =
        _extensionSubRoutes.any((e) => e.path == widget.currentPath);
    final isDataSub =
        appDataGroup.children.any((e) => e.path == widget.currentPath);
    final inlineBackTarget = (!isDesktop && !isPrimary)
        ? (isExtSub ? '/extensions' : (isDataSub ? '/data' : '/'))
        : null;
    final inlineBackLabel = inlineBackTarget == '/extensions'
        ? l10n.t('nav.ext_mgmt')
        : (inlineBackTarget == '/data'
            ? l10n.t('nav.data_mgmt')
            : (inlineBackTarget != null ? l10n.t('nav.dashboard') : null));

    final hasBack = !isDesktop && _hasActiveBack(context);
    final hasLocalBack = !isDesktop && _hasLocalBack;
    final hasWallpaper = !kIsWeb && app.personalization.hasWallpaper;
    final railBackground = hasWallpaper
        ? tokens.rail.withValues(alpha: 0.70)
        : tokens.rail;

    final touchInsets = isDesktop && isTouchShell(context)
        ? MediaQuery.viewPaddingOf(context)
        : EdgeInsets.zero;
    Widget workspace = isDesktop
        ? _buildDesktopWorkspace(
            app, tokens, l10n, railBackground, hasWallpaper, touchInsets,
          )
        : _buildMobileShell(app, l10n);
    if (touchInsets != EdgeInsets.zero) {
      workspace = MediaQuery.removePadding(
        context: context,
        removeLeft: true,
        removeTop: true,
        removeRight: true,
        removeBottom: true,
        child: workspace,
      );
    }
    if (DesktopShell.supported) {
      final switcherWidth = _collapsed ? 66 : 174;
      final workspaceStart = _collapsed ? 66 : 240;
      final canGoForward = _locationIndex + 1 < _locations.length;
      // Keep Forward available when Back returns to a primary page.
      final showHistory = isDesktop && (!isPrimary || canGoForward);
      workspace = Column(
        children: [
          WindowsCaptionBar(
            railColor: hasWallpaper ? railBackground : null,
            leadingWidth: showHistory
                ? workspaceStart + WindowsCaptionNavigation.width
                : (isDesktop ? switcherWidth : 0),
            leading: isDesktop
                ? Row(
                    children: [
                      SizedBox(
                        width: switcherWidth.toDouble(),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: _collapsed ? 0 : 10,
                          ),
                          child: _WorkspaceSwitcherButton(
                            app: app,
                            collapsed: _collapsed,
                            inCaption: true,
                            versionText: app.coreVersion?.formatted() ?? '',
                            showLogout: app.authStatus != null &&
                                !app.authStatus!.passwordless,
                            onExpand: () => setState(() => _collapsed = false),
                            onSwitchCore: () => showSettingsModal(
                              context, section: 'connection',
                            ),
                            onOpenBrowser: () => _openInBrowser(app),
                          ),
                        ),
                      ),
                      if (showHistory) ...[
                        SizedBox(width: (workspaceStart - switcherWidth).toDouble()),
                        WindowsCaptionNavigation(
                          onBack: _canDesktopBack ? _desktopBack : null,
                          onForward: canGoForward ? () => _stepThroughHistory(1) : null,
                        ),
                      ],
                    ],
                  )
                : null,
          ),
          Expanded(child: workspace),
        ],
      );
    }

    Widget buildMobileDrawer(BuildContext drawerCtx) => Drawer(
          width: (width - 48.0).clamp(240.0, 320.0),
          backgroundColor: AppTokens.of(drawerCtx).rail.withValues(alpha: 1),
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
          ),
          child: SafeArea(
            child: _LeftNavRail(
              app: app,
              isMac: _isMac,
              isDrawer: true,
              currentPath: widget.currentPath,
              currentLocation: widget.currentLocation,
              collapsed: false,
              expandedGroup: _expandedGroup,
              onToggleGroup: _toggleGroup,
              onToggleCollapse: () {},
              onSelect: (path) => _navigate(context, path),
              onOpenPalette: () {
                _mobileDrawerOpen.value = false;
                _showCommandPalette(context);
              },
              onSwitchCore: () {
                _pushOrGo(
                  context,
                  '/settings?section=connection',
                  fromDrawer: true,
                );
              },
              onOpenBrowser: () => _openInBrowser(app),
            ),
          ),
        );

    return StudioShellScope(
      openCommandPalette: () => _showCommandPalette(context),
      openDrawer: () => _mobileDrawerOpen.value = true,
      drawerOpenNotifier: _mobileDrawerOpen,
      backRevision: _backRevision,
      checkHasLocalBack: () => _hasLocalBack,
      mobileDrawerBuilder: buildMobileDrawer,
      pushRoute: (loc, {bool fromDrawer = false}) =>
          _pushOrGo(context, loc, fromDrawer: fromDrawer),
      selectBottomTab: (path) => _selectBottomTab(context, path),
      goBack: () => _handleBack(context),
      onInteractiveRoutePopped: _onInteractiveRoutePopped,
      leaveGuards: _leaveGuards,
      registerBackHandler: _registerBackHandler,
      unregisterBackHandler: _unregisterBackHandler,
      notifyBackStateChanged: _scheduleBackStateRefresh,
      isMobileShell: !isDesktop,
      canGoBack: hasBack,
      hasLocalBack: hasLocalBack,
      hideBottomBar: _localBackHandlers.any((reg) => reg.hidesBottomBar?.call() ?? false),
      inlineBackTarget: inlineBackTarget,
      inlineBackLabel: inlineBackLabel,
      child: PopScope(
        canPop: !hasBack && !_mobileDrawerOpen.value,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && (hasBack || _mobileDrawerOpen.value)) {
            _handleBack(context);
          }
        },
        child: Shortcuts(
          shortcuts: <ShortcutActivator, Intent>{
            SingleActivator(
              LogicalKeyboardKey.keyK,
              meta: _isMac,
              control: !_isMac,
            ): const _OpenPaletteIntent(),
            SingleActivator(
              _isMac ? LogicalKeyboardKey.bracketLeft : LogicalKeyboardKey.arrowLeft,
              meta: _isMac,
              alt: !_isMac,
            ): const _HistoryBackIntent(),
            SingleActivator(
              _isMac ? LogicalKeyboardKey.bracketRight : LogicalKeyboardKey.arrowRight,
              meta: _isMac,
              alt: !_isMac,
            ): const _HistoryForwardIntent(),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _OpenPaletteIntent: CallbackAction<_OpenPaletteIntent>(
                onInvoke: (_) {
                  _showCommandPalette(context);
                  return null;
                },
              ),
              _HistoryBackIntent: CallbackAction<_HistoryBackIntent>(
                onInvoke: (_) {
                  if (isDesktop) _desktopBack();
                  return null;
                },
              ),
              _HistoryForwardIntent: CallbackAction<_HistoryForwardIntent>(
                onInvoke: (_) {
                  if (isDesktop) _stepThroughHistory(1);
                  return null;
                },
              ),
            },
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : isDesktop
                  ? tokens.rail.withValues(alpha: 1)
                  : tokens.skin != null
                  ? tokens.background
                  : (isDark ? Colors.black : const Color(0xFFE6E7EE)),
              body: workspace,
            ),
          ),
        ),
      ),
    );
  }

  /// AppFlowy purple-tinted left rail + floating rounded inset workspace canvas.
  Widget _buildDesktopWorkspace(
    AppState app,
    AppTokens tokens,
    AppLocalizations l10n,
    Color railBackground,
    bool hasWallpaper,
    EdgeInsets touchInsets,
  ) {
    // Paint the status bar and cutout margins as part of the rail. The
    // rounded workspace starts below them, just like the desktop canvas.
    final hasInsets = touchInsets != EdgeInsets.zero;
    final workspaceRadius = BorderRadius.circular(tokens.r(12));
    final workspaceInsets = _workspaceInsets.copyWith(
      top: _workspaceTopInset + touchInsets.top,
      right: _workspaceInsets.right + touchInsets.right,
      bottom: _workspaceInsets.bottom + touchInsets.bottom,
    );
    final workspaceBackground = hasInsets && widget.currentPath == '/settings'
        ? StudioGroupedStyleScope.canvasColor(context)
        : hasWallpaper
            ? tokens.background.withValues(alpha: _wallpaperCanvasAlpha)
            : tokens.background;

    return Row(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: (_collapsed ? 66 : 240) + touchInsets.left,
          child: ClipRect(
            child: DecoratedBox(
              decoration: tokens.skinned(
                'sidebar',
                BoxDecoration(color: railBackground),
                own: {if (hasWallpaper) 'fill'},
              ),
              child: Padding(
                key: hasInsets ? const ValueKey('touch-status-gap') : null,
                padding: touchInsets.copyWith(right: 0),
                child: LayoutBuilder(
                  builder: (ctx, railBox) {
                    final showCollapsed = _collapsed || railBox.maxWidth < 176;
                    return _LeftNavRail(
                      app: app,
                      isMac: _isMac,
                      isDrawer: false,
                      workspaceInCaption: DesktopShell.supported,
                      currentPath: widget.currentPath,
                      currentLocation: widget.currentLocation,
                      collapsed: showCollapsed,
                      expandedGroup: _expandedGroup,
                      onToggleGroup: _toggleGroup,
                      onToggleCollapse: () =>
                          setState(() => _collapsed = !_collapsed),
                      onSelect: (path) => _navigate(context, path),
                      onOpenPalette: () => _showCommandPalette(context),
                      onSwitchCore: () =>
                          showSettingsModal(context, section: 'connection'),
                      onOpenBrowser: () => _openInBrowser(app),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: CustomPaint(
            painter: _WorkspaceGutter(
              railBackground,
              workspaceRadius,
              workspaceInsets,
            ),
            child: Padding(
              padding: workspaceInsets,
              child: ClipRRect(
                borderRadius: workspaceRadius,
                child: SkinSweep(
                  child: SkinSurface(
                    key: hasInsets
                        ? const ValueKey('touch-workspace-surface')
                        : null,
                    decoration: tokens.skinned(
                      'page',
                      BoxDecoration(
                        color: workspaceBackground,
                        borderRadius: workspaceRadius,
                        border: Border.all(
                          color: tokens.hairline.withValues(alpha: 0.68),
                        ),
                      ),
                      own: {
                        'border',
                        if (hasWallpaper) ...['fill', 'texture', 'effects'],
                      },
                    ),
                    child: Column(
                      children: [
                        if (app.restartingCore || app.coreDisconnected)
                          _DisconnectedStrip(app: app, l10n: l10n),
                        if (app.compat != CompatNotice.none)
                          _CompatStrip(
                            app: app,
                            l10n: l10n,
                            onOpenUpdates: () => _navigate(context, '/updates'),
                          ),
                        Expanded(
                          child: StudioSidePanelHost(
                            key: _sidePanel,
                            child: widget.child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Full-bleed mobile shell container: never toggles top SafeArea, top brand
  /// headers, or bottom tab bar spacing outside the Navigator! Each route owns
  /// its own stable chrome via [StudioMobileRouteChrome], so interactive 1:1
  /// swipe-back never causes underlying pages to shift, squish, or flash the
  /// Home Logo prematurely.
  Widget _buildMobileShell(
    AppState app,
    AppLocalizations l10n,
  ) {
    final disconnected = app.restartingCore || app.coreDisconnected;
    final outdated = app.compat != CompatNotice.none;
    // The first strip reaches under the status bar, so the page below it must
    // not leave room for that again.
    final media = MediaQuery.of(context);
    final top = media.padding.top;
    return Column(
      children: [
        if (disconnected)
          _DisconnectedStrip(app: app, l10n: l10n, topInset: top),
        if (outdated)
          _CompatStrip(
            app: app,
            l10n: l10n,
            topInset: disconnected ? 0 : top,
            onOpenUpdates: () => _navigate(context, '/updates'),
          ),
        Expanded(
          child: MediaQuery(
            data: disconnected || outdated
                ? media.removePadding(removeTop: true)
                : media,
            child: SkinSweep(child: widget.child),
          ),
        ),
      ],
    );
  }
}

class _WorkspaceGutter extends CustomPainter {
  const _WorkspaceGutter(this.color, this.radius, this.insets);

  final Color color;
  final BorderRadius radius;
  final EdgeInsets insets;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final content = insets.deflateRect(bounds);
    final gutter = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds);
    if (!content.isEmpty) gutter.addRRect(radius.toRRect(content));
    canvas.drawPath(gutter, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WorkspaceGutter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius ||
      oldDelegate.insets != insets;
}

class _LeftNavRail extends StatelessWidget {
  const _LeftNavRail({
    required this.app,
    required this.isMac,
    required this.isDrawer,
    this.workspaceInCaption = false,
    required this.currentPath,
    required this.currentLocation,
    required this.collapsed,
    required this.expandedGroup,
    required this.onToggleGroup,
    required this.onToggleCollapse,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSwitchCore,
    required this.onOpenBrowser,
  });

  final AppState app;
  final bool isMac;
  final bool isDrawer;
  final bool workspaceInCaption;
  final String currentPath;
  final String currentLocation;
  final bool collapsed;
  final ValueListenable<String?> expandedGroup;
  final ValueChanged<String> onToggleGroup;
  final VoidCallback onToggleCollapse;
  final ValueChanged<String> onSelect;
  final VoidCallback onOpenPalette;
  final VoidCallback onSwitchCore;
  final VoidCallback onOpenBrowser;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: expandedGroup,
    builder: (context, expanded, _) => _buildRail(context, expanded),
  );

  Widget _buildRail(BuildContext context, String? expanded) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final versionText = app.coreVersion?.formatted() ?? '';
    final showLogout = app.authStatus != null && !app.authStatus!.passwordless;
    final search = collapsed
        ? Center(
            child: _RailIconButton(
              onRail: true,
              icon: LucideIcons.search,
              size: 17,
              boxSize: 40,
              radius: 10,
              tooltip: l10n.t('header.search_placeholder'),
              onPressed: onOpenPalette,
            ),
          )
        : _RailSearchPill(
            placeholder: l10n.t('header.search_placeholder'),
            shortcut: isDrawer ? '' : (isMac ? '⌘K' : '⌃K'),
            large: isDrawer,
            onTap: onOpenPalette,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (workspaceInCaption)
          Padding(
            padding: EdgeInsets.fromLTRB(
              collapsed ? 0 : 12,
              _workspaceTopInset,
              collapsed ? 0 : 12,
              10,
            ),
            child: search,
          )
        else ...[
          SizedBox(height: isDrawer ? (isMac ? 42 : 8) : (isMac ? 32 : 12)),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 0 : 10,
              vertical: 4,
            ),
            child: _WorkspaceSwitcherButton(
              app: app,
              collapsed: collapsed,
              versionText: versionText,
              showLogout: showLogout,
              onExpand: onToggleCollapse,
              onSwitchCore: onSwitchCore,
              onOpenBrowser: onOpenBrowser,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              collapsed ? 0 : (isDrawer ? 14 : 12),
              isDrawer ? 6 : 4,
              collapsed ? 0 : (isDrawer ? 14 : 12),
              isDrawer ? 12 : 10,
            ),
            child: search,
          ),
        ],

        // Structured scrollable navigation
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: isDrawer ? 12 : 10),
            children: [
              if (isDrawer) ...[
                // Narrow-screen Drawer: flat modules ONLY (no expanded sub-trees).
                for (final item in appModuleNavItems)
                  _RailNavRow(
                    item: item,
                    selected: switch (navGroupForItem(item)) {
                      final group? => navGroupContainsLocation(
                          group,
                          currentLocation,
                          currentPath,
                        ),
                      null => item.path == currentPath,
                    },
                    collapsed: false,
                    isDark: isDark,
                    large: true,
                    onTap: () => onSelect(item.path),
                  ),
              ] else ...[
                // Wide-screen Rail: primary items, then modules (collapsible
                // when they have children).
                for (final item in appDesktopPrimaryDirectItems)
                  _RailNavRow(
                    item: item,
                    selected: _effectivePrimaryTab(currentPath) == item.path ||
                        currentPath == item.path,
                    collapsed: collapsed,
                    isDark: isDark,
                    onTap: () => onSelect(item.path),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: Divider(height: 1, color: tokens.railLine),
                ),
                for (final item in appModuleNavItems)
                  if (navGroupForItem(item) case final group?)
                    ..._buildWideGroup(
                      context,
                      group,
                      expanded: expanded,
                      isDark: isDark,
                      l10n: l10n,
                    )
                  else
                    _RailNavRow(
                      item: item,
                      selected: currentPath == item.path,
                      collapsed: collapsed,
                      isDark: isDark,
                      onTap: () => onSelect(item.path),
                    ),
              ],

              if (!collapsed) ...[
                Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: Divider(height: 1, color: tokens.railLine),
                ),

                // System Settings (opens AppFlowy modal on desktop / drill-down on mobile)
                for (final item in appSystemNavItems)
                  _RailNavRow(
                    item: item,
                    selected: currentPath == item.path,
                    collapsed: false,
                    isDark: isDark,
                    large: isDrawer,
                    onTap: () => onSelect(item.path),
                  ),
              ],
            ],
          ),
        ),

        // Bottom footer:
        // - Collapsed: pinned Expand and System Settings buttons
        // - Expanded: Version + Language + Theme toggle + Collapse
        Padding(
          padding: isDrawer
              ? const EdgeInsets.fromLTRB(12, 6, 12, 12)
              : const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: Column(
            children: [
              Divider(height: 1, color: tokens.railLine),
              SizedBox(height: isDrawer ? 10 : 8),
              if (collapsed)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // A fixed way back to the full menu, besides the logo.
                    _RailPinnedSettingsButton(
                      icon: LucideIcons.panelLeftOpen,
                      tooltip: l10n.t('header.expand_sidebar'),
                      selected: false,
                      onPressed: onToggleCollapse,
                    ),
                    const SizedBox(height: 4),
                    _RailPinnedSettingsButton(
                      tooltip: l10n.t('nav.settings'),
                      selected: currentPath == '/settings',
                      onPressed: () => onSelect('/settings'),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(tokens.r(6)),
                        onTap: () => onSelect('/updates'),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isDrawer ? 8 : 6,
                            vertical: isDrawer ? 12 : 5,
                          ),
                          child: Row(
                            children: [
                              if (app.updateAvailable && !SkinSign.drawn(context, 'new')) ...[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: tokens.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: SkinNew(
                                  show: app.updateAvailable,
                                  size: isDrawer ? 13 : 11,
                                  child: OverflowText(
                                    versionText.isNotEmpty
                                        ? versionText
                                        : 'Dice!Next',
                                    style: TextStyle(
                                      fontSize: isDrawer ? 14 : 11.5,
                                      fontFamily: 'monospace',
                                      color: tokens.railMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (isDrawer) const SizedBox(width: 8),
                    _RailLanguageMenu(app: app, large: isDrawer),
                    if (isDrawer) const SizedBox(width: 8),
                    _ThemeSvgButton(app: app, large: isDrawer),
                    if (skinMotionToggle(context, app) case final motion?) ...[
                      if (isDrawer) const SizedBox(width: 8),
                      _RailIconButton(
                        onRail: true,
                        icon: motion.icon,
                        size: isDrawer ? 20 : 15,
                        boxSize: isDrawer ? 44 : 30,
                        radius: isDrawer ? 10 : 7,
                        tooltip: motion.label,
                        onPressed: motion.toggle,
                      ),
                    ],
                    if (!isDrawer)
                      _RailIconButton(
                        onRail: true,
                        icon: LucideIcons.panelLeftClose,
                        size: 15,
                        tooltip: l10n.t('header.collapse_sidebar'),
                        onPressed: onToggleCollapse,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _buildWideGroup(
    BuildContext context,
    AppNavGroup group, {
    required String? expanded,
    required bool isDark,
    required AppLocalizations l10n,
  }) {
    final hasActive =
        navGroupContainsLocation(group, currentLocation, currentPath);
    if (collapsed) {
      return [
        _RailCollapsedGroupButton(
          group: group,
          selected: hasActive,
          currentLocation: currentLocation,
          currentPath: currentPath,
          onSelect: onSelect,
        ),
      ];
    }
    final isExpanded = expanded == group.id;
    return [
      _RailGroupHeader(
        icon: group.icon,
        label: l10n.t(group.labelKey),
        expanded: isExpanded,
        hasActiveChild: hasActive,
        large: false,
        onTap: () => onToggleGroup(group.id),
      ),
      if (isExpanded)
        for (final child in group.children)
          _RailNavRow(
            item: child,
            selected: matchesNavLocation(
              child.path,
              currentLocation,
              currentPath,
            ),
            collapsed: false,
            indent: true,
            isDark: isDark,
            large: false,
            onTap: () => onSelect(child.path),
          ),
    ];
  }
}

Set<SkinState> _navStates({bool hovered = false, bool selected = false}) => {
      if (hovered) SkinState.hover,
      if (selected) SkinState.selected,
    };

class _RailCollapsedGroupButton extends StatefulWidget {
  const _RailCollapsedGroupButton({
    required this.group,
    required this.selected,
    required this.currentLocation,
    required this.currentPath,
    required this.onSelect,
  });

  final AppNavGroup group;
  final bool selected;
  final String currentLocation;
  final String currentPath;
  final ValueChanged<String> onSelect;

  @override
  State<_RailCollapsedGroupButton> createState() =>
      _RailCollapsedGroupButtonState();
}

class _RailCollapsedGroupButtonState extends State<_RailCollapsedGroupButton> {
  bool _hovered = false;

  Future<void> _openGroupMenu(BuildContext anchorCtx) async {
    final l10n = AppLocalizations.of(anchorCtx);
    final chosen = await showStudioPopoverMenu<String>(
      context: anchorCtx,
      minWidth: 210,
      entries: [
        StudioPopoverHeader<String>(
          title: l10n.t(widget.group.labelKey),
        ),
        const StudioPopoverDivider<String>(),
        for (final child in widget.group.children)
          StudioPopoverItem<String>(
            value: child.path,
            icon: child.icon,
            label: l10n.t(child.labelKey),
            selected: matchesNavLocation(
              child.path,
              widget.currentLocation,
              widget.currentPath,
            ),
          ),
      ],
    );
    if (chosen != null) {
      widget.onSelect(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final label = l10n.t(widget.group.labelKey);
    final bg = widget.selected
        ? tokens.railActive
        : (_hovered ? tokens.railHover : tokens.railHover.withValues(alpha: 0));
    final states = _navStates(hovered: _hovered, selected: widget.selected);
    return Builder(
      builder: (btnCtx) => Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 250),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Center(
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                key: ValueKey('collapsed-group-${widget.group.id}'),
                onTap: () => _openGroupMenu(btnCtx),
                child: SkinContainer(
                  'nav.item',
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(tokens.r(10)),
                  ),
                  states: states,
                  child: Icon(
                    widget.group.icon,
                    size: 17.5,
                    color: tokens.skinBox('nav.item', states).ink(
                        widget.selected
                            ? tokens.primary
                            : tokens.mutedForeground),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSvgButton extends StatefulWidget {
  const _ThemeSvgButton({required this.app, this.large = false});

  final AppState app;
  final bool large;

  @override
  State<_ThemeSvgButton> createState() => _ThemeSvgButtonState();
}

class _ThemeSvgButtonState extends State<_ThemeSvgButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: lockedThemeNote(context, widget.app) ?? l10n.t('header.toggle_theme'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: () => switchThemeMode(context, widget.app),
          child: Container(
            width: widget.large ? 44 : 30,
            height: widget.large ? 44 : 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered
                  ? tokens.railHover
                  : tokens.railHover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(tokens.r(widget.large ? 10 : 7)),
            ),
            child: ThemeSvgIcon(
              mode: widget.app.shownThemeMode,
              size: widget.large ? 21 : 15.5,
              color: tokens.railMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pinned button in the collapsed desktop rail footer (settings gear, expand).
/// Stays anchored at the bottom regardless of menu list height.
class _RailPinnedSettingsButton extends StatefulWidget {
  const _RailPinnedSettingsButton({
    required this.tooltip,
    required this.selected,
    required this.onPressed,
    this.icon = LucideIcons.settings,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;

  @override
  State<_RailPinnedSettingsButton> createState() =>
      _RailPinnedSettingsButtonState();
}

class _RailPinnedSettingsButtonState extends State<_RailPinnedSettingsButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = widget.selected
        ? tokens.railActive
        : (_hovered ? tokens.railHover : tokens.railHover.withValues(alpha: 0));
    final states = _navStates(hovered: _hovered, selected: widget.selected);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: SkinContainer(
            'nav.item',
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(tokens.r(10)),
            ),
            states: states,
            child: Icon(
              widget.icon,
              size: 18,
              color: tokens.skinBox('nav.item', states).ink(
                  widget.selected ? tokens.primary : tokens.mutedForeground),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailGroupHeader extends StatefulWidget {
  const _RailGroupHeader({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.hasActiveChild,
    required this.onTap,
    this.large = false,
  });

  final IconData icon;
  final String label;
  final bool expanded;
  final bool hasActiveChild;
  final VoidCallback onTap;
  final bool large;

  @override
  State<_RailGroupHeader> createState() => _RailGroupHeaderState();
}

class _RailGroupHeaderState extends State<_RailGroupHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final states = _navStates(hovered: _hovered);
    final box = tokens.skinBox('nav.item', states);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: widget.large ? 2.5 : 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: SkinContainer(
            'nav.item',
            height: widget.large ? 44 : 34,
            padding: EdgeInsets.symmetric(horizontal: widget.large ? 12 : 10),
            decoration: BoxDecoration(
              color: _hovered
                  ? tokens.railHover
                  : tokens.railHover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(tokens.r(8)),
            ),
            states: states,
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: widget.large ? 19 : 15.5,
                  color: box.ink(widget.hasActiveChild
                      ? tokens.primary
                      : tokens.mutedForeground),
                ),
                SizedBox(width: widget.large ? 12 : 9),
                Expanded(
                  child: OverflowText(
                    box.label(widget.label),
                    style: box.style(TextStyle(
                      fontSize: widget.large ? 15.5 : 13,
                      fontWeight: widget.hasActiveChild
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: widget.hasActiveChild
                          ? tokens.foreground
                          : tokens.foreground.withValues(alpha: 0.80),
                    )),
                  ),
                ),
                Icon(
                  widget.expanded
                      ? LucideIcons.chevronDown
                      : LucideIcons.chevronRight,
                  size: widget.large ? 16 : 13.5,
                  color: box.ink(tokens.railMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailSearchPill extends StatefulWidget {
  const _RailSearchPill({
    required this.placeholder,
    required this.shortcut,
    required this.onTap,
    this.large = false,
  });

  final String placeholder;
  final String shortcut;
  final VoidCallback onTap;
  final bool large;

  @override
  State<_RailSearchPill> createState() => _RailSearchPillState();
}

class _RailSearchPillState extends State<_RailSearchPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: studioControlHeight,
          padding: EdgeInsets.symmetric(horizontal: widget.large ? 12 : 10),
          decoration: tokens.skinned(
            'input',
            BoxDecoration(
              color: _hovered ? tokens.tonalHover : tokens.card.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(tokens.r(widget.large ? 10 : 8)),
              border: Border.all(color: tokens.border),
            ),
            states: {if (_hovered) SkinState.hover},
          ),
          child: Row(
            children: [
              Icon(LucideIcons.search,
                  size: widget.large ? 16 : 13.5, color: tokens.mutedForeground),
              SizedBox(width: widget.large ? 9 : 7),
              Expanded(
                child: Text(
                  widget.placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.large ? 14 : 12.5,
                    color: tokens.mutedForeground,
                  ),
                ),
              ),
              if (widget.shortcut.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  widget.shortcut,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: tokens.mutedForeground.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RailNavRow extends StatefulWidget {
  const _RailNavRow({
    required this.item,
    required this.selected,
    required this.collapsed,
    required this.isDark,
    required this.onTap,
    this.indent = false,
    this.large = false,
  });

  final _NavItem item;
  final bool selected;
  final bool collapsed;
  final bool isDark;
  final VoidCallback onTap;
  final bool indent;
  final bool large;

  @override
  State<_RailNavRow> createState() => _RailNavRowState();
}

class _RailNavRowState extends State<_RailNavRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final label = l10n.t(widget.item.labelKey);

    final Color bg = widget.selected
        ? tokens.railActive
        : (_hovered ? tokens.railHover : tokens.railHover.withValues(alpha: 0));

    final states = _navStates(hovered: _hovered, selected: widget.selected);
    final box = tokens.skinBox('nav.item', states);

    final row = Padding(
      padding: EdgeInsets.symmetric(
        vertical: widget.collapsed ? 2.5 : (widget.large ? 2.5 : 1.5),
      ),
      child: widget.collapsed
          ? Center(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: GestureDetector(
                  onTap: widget.onTap,
                  child: SkinContainer(
                    'nav.item',
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                    ),
                    states: states,
                    child: Icon(
                      widget.item.icon,
                      size: 17.5,
                      color: box.ink(widget.selected
                          ? tokens.primary
                          : tokens.mutedForeground),
                    ),
                  ),
                ),
              ),
            )
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                onTap: widget.onTap,
                child: SkinContainer(
                  'nav.item',
                  height: widget.large ? 44 : 34,
                  padding: EdgeInsets.only(
                    left: widget.indent
                        ? (widget.large ? 32 : 26)
                        : (widget.large ? 12 : 10),
                    right: widget.large ? 12 : 10,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius:
                        BorderRadius.circular(tokens.r(widget.large ? 10 : 8)),
                  ),
                  states: states,
                  child: Row(
                    children: [
                      Icon(
                        widget.item.icon,
                        size: widget.large
                            ? (widget.indent ? 17 : 19)
                            : (widget.indent ? 14.5 : 16),
                        color: box.ink(widget.selected
                            ? tokens.primary
                            : tokens.mutedForeground),
                      ),
                      SizedBox(width: widget.large ? 12 : 9),
                      Expanded(
                        child: OverflowText(
                          box.label(label),
                          style: box.style(TextStyle(
                            fontSize: widget.large
                                ? (widget.indent ? 14.5 : 15.5)
                                : (widget.indent ? 12.5 : 13.5),
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: widget.selected
                                ? tokens.foreground
                                : tokens.foreground.withValues(alpha: 0.84),
                          )),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );

    return widget.collapsed ? Tooltip(message: label, child: row) : row;
  }
}

/// The floating bar with the primary tabs. Only the blurred background is
/// clipped: a skin may draw the selected tab beyond the rounded ends.
class _MobileNavBar extends StatelessWidget {
  const _MobileNavBar({required this.activePath, required this.onSelect});

  final String activePath;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(tokens.r(24));
    return SizedBox(
      height: 60,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.navBarFill,
                  borderRadius: radius,
                  border: Border.all(color: tokens.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: isDark ? 0.45 : 0.10),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            // The border takes one pixel on every side.
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            child: Row(
              children: [
                for (final item in _primaryNavItems)
                  Expanded(
                    child: _MobileTabItem(
                      icon: item.icon,
                      label: l10n.t(item.shortKey ?? item.labelKey),
                      selected: activePath == item.path,
                      onTap: () => onSelect(item.path),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileTabItem extends StatelessWidget {
  const _MobileTabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final states = _navStates(selected: selected);
    final box = tokens.skinBox('nav.item', states);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SkinContainer(
        'nav.item',
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
        decoration: BoxDecoration(
          color: selected
              ? tokens.primary.withValues(alpha: 0.12)
              : tokens.primary.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(tokens.r(18)),
        ),
        states: states,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 19,
              color: box
                  .ink(selected ? tokens.primary : tokens.mutedForeground),
            ),
            const SizedBox(height: 2),
            OverflowText(
              box.label(label),
              style: box.style(TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? tokens.primary : tokens.mutedForeground,
              )),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisconnectedStrip extends StatelessWidget {
  const _DisconnectedStrip({
    required this.app,
    required this.l10n,
    this.topInset = 0,
  });

  final AppState app;
  final AppLocalizations l10n;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    if (app.restartingCore) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 8 + topInset, 16, 8),
        decoration: BoxDecoration(
          color: tokens.primary.withValues(alpha: 0.10),
          border: Border(bottom: BorderSide(color: tokens.hairline)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: tokens.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10n.t(app.activeLocalCore?.task == LocalCoreTask.starting
                    ? 'app_native.startup.wait'
                    : 'banner.restarting_core'),
                style: TextStyle(fontSize: 12.5, color: tokens.foreground),
              ),
            ),
          ],
        ),
      );
    }

    final local = app.isConnectedToBundledCore ? app.activeLocalCore : null;
    final bundledStopped = local?.running == false;
    final closed = local?.closed == true;
    final tint = bundledStopped ? tokens.destructive : tokens.warning;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, 7 + topInset, 16, 7),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: Row(
        children: [
          if (bundledStopped)
            SkinSign('alert', size: 14, child: Icon(LucideIcons.triangleAlert, size: 14, color: tint))
          else
            Icon(LucideIcons.wifiOff, size: 14, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              closed
                  ? l10n.t('app_native.local_core.closed_banner',
                      {'name': app.localCoreName(local!)})
                  : l10n.t(
                      bundledStopped
                          ? 'banner.bundled_core_stopped'
                          : 'banner.disconnected',
                    ),
              style: TextStyle(fontSize: 12.5, color: tokens.foreground),
            ),
          ),
          if (bundledStopped)
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.sm,
              label: l10n.t(closed
                  ? 'app_native.local_core.start'
                  : 'core.bundled_restart_action'),
              onPressed: () => app.startLocalCore(local!.id),
            )
          else
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.sm,
              label: l10n.t('common.retry'),
              onPressed: () => app.probeCore(),
            ),
        ],
      ),
    );
  }
}

/// Asks for an App or core update when the two do not fully work together.
class _CompatStrip extends StatelessWidget {
  const _CompatStrip({
    required this.app,
    required this.l10n,
    required this.onOpenUpdates,
    this.topInset = 0,
  });

  final AppState app;
  final AppLocalizations l10n;
  final VoidCallback onOpenUpdates;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final updateApp = app.compat == CompatNotice.updateApp;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, 5 + topInset, 6, 5),
      decoration: BoxDecoration(
        color: tokens.warning.withValues(alpha: 0.12),
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleArrowUp, size: 14, color: tokens.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.t(updateApp ? 'app_native.compat.update_app' : 'app_native.compat.update_core'),
              style: TextStyle(fontSize: 12.5, color: tokens.foreground),
            ),
          ),
          V2Button(
            variant: V2ButtonVariant.ghost,
            size: V2ButtonSize.sm,
            label: l10n.t(updateApp
                ? 'app_native.compat.update_app_action'
                : 'app_native.compat.update_core_action'),
            onPressed: onOpenUpdates,
          ),
          IconButton(
            tooltip: l10n.t('app_native.compat.dismiss'),
            iconSize: 14,
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.x, color: tokens.mutedForeground),
            onPressed: app.dismissCompatNotice,
          ),
        ],
      ),
    );
  }
}

class _RailIconButton extends StatefulWidget {
  const _RailIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 16,
    this.boxSize = 30,
    this.radius = 7,
    this.onRail = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final double boxSize;
  final double radius;
  final bool onRail;

  @override
  State<_RailIconButton> createState() => _RailIconButtonState();
}

class _RailIconButtonState extends State<_RailIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Container(
            width: widget.boxSize,
            height: widget.boxSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered
                  ? tokens.railHover
                  : tokens.railHover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(tokens.r(widget.radius)),
            ),
            child: Icon(
              widget.icon,
              size: widget.size,
              color: widget.onRail ? tokens.railMuted : tokens.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceSwitcherButton extends StatefulWidget {
  const _WorkspaceSwitcherButton({
    required this.app,
    required this.collapsed,
    this.inCaption = false,
    required this.versionText,
    required this.showLogout,
    required this.onExpand,
    required this.onSwitchCore,
    required this.onOpenBrowser,
  });

  final AppState app;
  final bool collapsed;
  final bool inCaption;
  final String versionText;
  final bool showLogout;
  final VoidCallback onExpand;
  final VoidCallback onSwitchCore;
  final VoidCallback onOpenBrowser;

  @override
  State<_WorkspaceSwitcherButton> createState() =>
      _WorkspaceSwitcherButtonState();
}

class _WorkspaceSwitcherButtonState extends State<_WorkspaceSwitcherButton> {
  bool _hovered = false;
  bool _open = false;

  Future<void> _openMenu() async {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final app = widget.app;
    setState(() => _open = true);
    final activeConn = app.activeConnection;
    final headerTitle = (activeConn != null && activeConn.name.isNotEmpty)
        ? '${activeConn.name} · ${app.coreUrl}'
        : app.coreUrl;
    final action = await showStudioPopoverMenu<String>(
      context: context,
      width: 244,
      entries: [
        StudioPopoverHeader<String>(
          title: headerTitle,
          monoTitle: activeConn == null || activeConn.name.isEmpty,
          subtitle: app.coreDisconnected
              ? l10n.t('header.disconnected')
              : '${l10n.t('header.connected')}${widget.versionText.isNotEmpty ? ' · ${widget.versionText}' : ''}',
          subtitleColor: app.coreDisconnected ? tokens.warning : tokens.success,
        ),
        const StudioPopoverDivider<String>(),
        StudioPopoverItem<String>(
          value: 'core',
          icon: LucideIcons.link2,
          label: l10n.t('header.switch_core'),
        ),
        StudioPopoverItem<String>(
          value: 'browser',
          icon: LucideIcons.externalLink,
          label: l10n.t('header.open_browser'),
        ),
        if (widget.showLogout) ...[
          const StudioPopoverDivider<String>(),
          StudioPopoverItem<String>(
            value: 'logout',
            icon: LucideIcons.logOut,
            label: l10n.t('header.logout'),
            destructive: true,
          ),
        ],
      ],
    );
    if (mounted) setState(() => _open = false);
    if (action == 'core') {
      widget.onSwitchCore();
    } else if (action == 'browser') {
      widget.onOpenBrowser();
    } else if (action == 'logout') {
      await app.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final app = widget.app;
    final hoverColor =
        widget.inCaption && Theme.of(context).brightness == Brightness.light
            ? Color.alphaBlend(
                Colors.black.withValues(alpha: 0.055),
                tokens.railHover,
              )
            : tokens.railHover;

    // Collapsed mode: clicking Logo expands the sidebar (no popover menu!)
    // rendered as a crisp centered 40x40 rounded square matching collapsed nav items.
    if (widget.collapsed) {
      return Center(
        child: Tooltip(
          message: l10n.t('header.expand_sidebar'),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onExpand,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: 40,
                height: widget.inCaption ? 30 : 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hoverColor.withValues(alpha: _hovered ? 1 : 0),
                  borderRadius: BorderRadius.circular(tokens.r(10)),
                ),
                child: const NavigationLogo(size: 24),
              ),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: app.coreUrl,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openMenu,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            height: widget.inCaption ? 30 : studioControlHeight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: hoverColor.withValues(alpha: _hovered || _open ? 1 : 0),
              borderRadius: BorderRadius.circular(tokens.r(8)),
            ),
            child: Row(
              children: [
                const NavigationLogo(size: 23),
                const SizedBox(width: 9),
                Expanded(
                  child: SkinBarText(
                    part: widget.inCaption ? 'topbar' : 'sidebar',
                    child: const BrandWordmark(fontSize: 16, navigation: true),
                  ),
                ),
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: app.coreDisconnected
                        ? tokens.warning
                        : tokens.success,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronDown,
                  size: 13.5,
                  color: tokens.railMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailLanguageMenu extends StatefulWidget {
  const _RailLanguageMenu({required this.app, this.large = false});

  final AppState app;
  final bool large;

  @override
  State<_RailLanguageMenu> createState() => _RailLanguageMenuState();
}

class _RailLanguageMenuState extends State<_RailLanguageMenu> {
  bool _hovered = false;
  bool _open = false;

  Future<void> _openMenu() async {
    setState(() => _open = true);
    final code = await showStudioPopoverMenu<String>(
      context: context,
      width: 152,
      preferAbove: true,
      alignRight: true,
      entries: [
        for (final lang in supportedAppLanguages)
          StudioPopoverItem<String>(
            value: lang.code,
            label: lang.label,
            selected: widget.app.languageCode == lang.code,
          ),
      ],
    );
    if (mounted) setState(() => _open = false);
    if (code != null) {
      await widget.app.setLanguageCode(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.t('header.language'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _openMenu,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: widget.large ? 44 : 30,
            height: widget.large ? 44 : 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (_hovered || _open)
                  ? tokens.railHover
                  : tokens.railHover.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(tokens.r(widget.large ? 10 : 7)),
            ),
            child: Icon(
              LucideIcons.languages,
              size: widget.large ? 21 : 15,
              color: tokens.railMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({required this.app});

  final AppState app;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final TextEditingController _queryController = TextEditingController();
  bool _rolling = false;
  String? _rollResult;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _runQuickRoll(String cmd) async {
    setState(() {
      _rolling = true;
      _rollResult = null;
    });
    try {
      final res = await widget.app.api.sendPlaygroundMessage(
        text: cmd,
        platform: 'onebot_v11',
        messageType: 'group',
        nickname: 'Tester',
        locale: widget.app.languageCode == 'en' ? 'en-US' : 'zh-CN',
      );
      if (!mounted) return;
      setState(() {
        _rollResult = res.reply.isNotEmpty
            ? res.reply
            : (res.error ?? 'No reply');
        _rolling = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _rollResult = e.toString();
          _rolling = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final raw = _queryController.text.trim();
    final q = raw.toLowerCase();
    final isDiceCommand = raw.startsWith('.') || raw.startsWith('。');

    final filteredNav = q.isEmpty
        ? _allSearchableItems
        : _allSearchableItems.where((item) {
            final label = l10n.t(item.labelKey).toLowerCase();
            if (label.contains(q) || item.path.contains(q)) return true;
            return item.keywords.any((k) => k.toLowerCase().contains(q));
          }).toList();

    final quickActions = <(String, String, IconData)>[
      ('action:theme', l10n.t('header.toggle_theme'), LucideIcons.sunMoon),
      ('action:core', l10n.t('header.switch_core'), LucideIcons.link2),
      ('action:browser', l10n.t('header.open_browser'), LucideIcons.externalLink),
    ];
    final filteredActions = q.isEmpty
        ? quickActions
        : quickActions.where((a) => a.$2.toLowerCase().contains(q)).toList();

    return StudioDialog(
      insetPadding: const EdgeInsets.fromLTRB(20, 48, 20, 16),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              child: Row(
                children: [
                  Icon(
                    isDiceCommand ? LucideIcons.dices : LucideIcons.search,
                    size: 17,
                    color: isDiceCommand
                        ? tokens.primary
                        : tokens.mutedForeground,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      autofocus: true,
                      style: TextStyle(fontSize: 14.5, color: tokens.foreground),
                      decoration: InputDecoration(
                        hintText: l10n.t('header.search_placeholder'),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (_) => setState(() => _rollResult = null),
                      onSubmitted: (_) {
                        if (isDiceCommand) {
                          _runQuickRoll(raw);
                        } else if (filteredNav.isNotEmpty) {
                          Navigator.of(context).pop(filteredNav.first.path);
                        } else if (filteredActions.isNotEmpty) {
                          Navigator.of(context).pop(filteredActions.first.$1);
                        }
                      },
                    ),
                  ),
                  V2Button(
                    variant: V2ButtonVariant.ghost,
                    size: V2ButtonSize.icon,
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.hairline),
            if (isDiceCommand)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(tokens.r(8)),
                        onTap: _rolling ? null : () => _runQuickRoll(raw),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(tokens.r(8)),
                          ),
                          child: Row(
                            children: [
                              Icon(LucideIcons.dices,
                                  size: 16, color: tokens.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  raw,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                              Text('↵', style: TextStyle(color: tokens.primary)),
                            ],
                          ),
                        ),
                      ),
                      if (_rolling)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Center(
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else if (_rollResult != null)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: tokens.surface,
                            borderRadius: BorderRadius.circular(tokens.r(8)),
                            border: Border.all(color: tokens.hairline),
                          ),
                          child: SelectableText(
                            _rollResult!,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: tokens.foreground,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else if (filteredNav.isEmpty && filteredActions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    l10n.t('header.search_empty'),
                    style:
                        TextStyle(fontSize: 13, color: tokens.mutedForeground),
                  ),
                ),
              )
            else
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final item in filteredNav)
                        _PaletteRow(
                          icon: item.icon,
                          label: l10n.t(item.labelKey),
                          trailing: item.path,
                          onTap: () => Navigator.of(context).pop(item.path),
                        ),
                      if (filteredNav.isNotEmpty && filteredActions.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Divider(height: 1, color: tokens.hairline),
                        ),
                      for (final act in filteredActions)
                        _PaletteRow(
                          icon: act.$3,
                          label: act.$2,
                          onTap: () => Navigator.of(context).pop(act.$1),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({
    required this.icon,
    required this.label,
    this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(tokens.r(8)),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 15.5, color: tokens.mutedForeground),
            const SizedBox(width: 10),
            Expanded(
              child: OverflowText(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.foreground,
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: OverflowText(
                    trailing!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: tokens.mutedForeground,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Per-route mobile chrome wrapper (complete no-op on desktop `width >= 860`).
/// Living INSIDE each route guarantees that interactive 1:1 swipe-back never
/// flashes the Home Logo early, never squishes/resizes the underlying route,
/// and extends each page's own background color cleanly all the way to `y = 0`.
class StudioMobileRouteChrome extends StatelessWidget {
  const StudioMobileRouteChrome({
    super.key,
    required this.path,
    required this.isPrimaryTabRoot,
    required this.isFullBleedTop,
    required this.child,
  });

  final String path;
  final bool isPrimaryTabRoot;
  final bool isFullBleedTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 860 && !isFullBleedTop) {
      return StudioRouteChromeScope(showInlineBack: false, child: child);
    }

    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final shell = StudioShellScope.maybeOf(context);
    final topSafe = MediaQuery.paddingOf(context).top;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final routeShowBack = !isPrimaryTabRoot;

    if (isFullBleedTop) {
      // Preserve the page element and its draft stores when changing layout.
      final mobile = width < 860;
      return StudioRouteChromeScope(
        showInlineBack: mobile && routeShowBack,
        child: SkinSurface(
          decoration: AppTokens.of(context).page(mobile
              ? StudioGroupedStyleScope.canvasColor(context)
              : Colors.transparent),
          child: Padding(
            padding: EdgeInsets.only(bottom: mobile ? keyboardInset : 0),
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: mobile,
              child: child,
            ),
          ),
        ),
      );
    }

    final topSpacer = topSafe + (isMac ? 30.0 : 0.0);

    if (!isPrimaryTabRoot) {
      return StudioRouteChromeScope(
        showInlineBack: true,
        child: StudioCanvas(
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: true,
              child: Column(
                children: [
                  if (topSpacer > 0) SizedBox(height: topSpacer),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final activeTab = _effectivePrimaryTab(path);
    final Widget tabContent = StudioCanvas(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              if (path == '/')
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    topSafe + (isMac ? 44 : 14),
                    12,
                    4,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: InkWell(
                          key: const ValueKey('mobile-drawer-trigger'),
                          borderRadius: BorderRadius.circular(tokens.r(10)),
                          onTap: () => shell?.openDrawer(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                NavigationLogo(size: 28),
                                SizedBox(width: 9),
                                Flexible(child: BrandWordmark(fontSize: 20, navigation: true)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      _RailIconButton(
                        icon: LucideIcons.search,
                        tooltip: l10n.t('header.search_placeholder'),
                        onPressed: () => shell?.openCommandPalette(),
                      ),
                    ],
                  ),
                )
              else if (topSpacer > 0)
                SizedBox(height: topSpacer),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 74),
                  child: child,
                ),
              ),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomSafe + 10,
            child: _MobileNavBar(
              activePath: activeTab,
              onSelect: (path) => shell?.selectBottomTab(path),
            ),
          ),
        ],
      ),
    );

    if (shell == null) {
      return StudioRouteChromeScope(showInlineBack: false, child: tabContent);
    }

    return StudioRouteChromeScope(
      showInlineBack: false,
      child: _MobilePersistentDrawerHost(
        drawerOpen: shell.drawerOpenNotifier,
        canSwipeOpen: !shell.hasLocalBack,
        drawerBuilder: shell.mobileDrawerBuilder,
        child: tabContent,
      ),
    );
  }
}

/// Per-tab mobile top header / safe-area wrapper placed INSIDE each primary tab
/// body so that the Overview logo header cross-dissolves cleanly with its tab
/// while [StudioMobilePrimaryShell]'s floating 4-tab bottom bar stays 100%
/// stationary and untouched.
class StudioMobilePrimaryTabFrame extends StatelessWidget {
  const StudioMobilePrimaryTabFrame({
    super.key,
    required this.path,
    required this.child,
  });

  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 860) {
      return child;
    }
    final tokens = AppTokens.of(context);
    final hasWallpaper = !kIsWeb && context.select<AppState, bool>(
      (app) => app.personalization.hasWallpaper,
    );
    final l10n = AppLocalizations.of(context);
    final shell = StudioShellScope.maybeOf(context);
    final topSafe = MediaQuery.paddingOf(context).top;
    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final topSpacer = topSafe + (isMac ? 30.0 : 0.0);

    return StudioCanvas(
      color: hasWallpaper ? Colors.transparent : null,
      child: Column(
        children: [
          if (path == '/')
            Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                topSafe + (isMac ? 44 : 14),
                12,
                4,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: InkWell(
                      key: const ValueKey('mobile-drawer-trigger'),
                      borderRadius: BorderRadius.circular(tokens.r(10)),
                      onTap: () => shell?.openDrawer(),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NavigationLogo(size: 28),
                            SizedBox(width: 9),
                            Flexible(child: BrandWordmark(fontSize: 20, navigation: true)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _RailIconButton(
                    icon: LucideIcons.search,
                    tooltip: l10n.t('header.search_placeholder'),
                    onPressed: () => shell?.openCommandPalette(),
                  ),
                ],
              ),
            )
          else if (topSpacer > 0)
            SizedBox(height: topSpacer),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Persistent mobile shell for the 4 primary bottom-tab destinations (`/`,
/// `/control`, `/chat`, `/runtime-logs`).
///
/// Keeping the floating 4-tab bottom bar and [_MobilePersistentDrawerHost]
/// mounted across all 4 tabs guarantees:
/// 1. Switching between the 4 main tabs NEVER hides, blinks, or blanks the
///    bottom tab bar.
/// 2. Pushed secondary routes (`/settings`, `/decks`, `/adapters`, etc.) still
///    slide 100% opaquely OVER both the bottom bar and any open Drawer.
/// 3. Route-level [PopScope] intercepts Android system edge-swipe (`<-`) so
///    in-page N+2 views (like Chat room / settings) and an open Drawer are
///    always popped first instead of exiting the app or skipping levels.
class StudioMobilePrimaryShell extends StatelessWidget {
  const StudioMobilePrimaryShell({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 860) {
      return StudioRouteChromeScope(showInlineBack: false, child: child);
    }

    final tokens = AppTokens.of(context);
    final shell = StudioShellScope.maybeOf(context);
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final hasWallpaper = !kIsWeb && context.select<AppState, bool>(
      (app) => app.personalization.hasWallpaper,
    );
    final pageBg = hasWallpaper
        ? tokens.canvasGrouped.withValues(alpha: _wallpaperCanvasAlpha)
        : tokens.canvasGrouped;
    final activeTab = _effectivePrimaryTab(currentPath);
    final showBottomBar = activeTab != '/chat' || shell?.hideBottomBar != true;

    final Widget tabContent = SkinSurface(
      decoration: tokens.page(pageBg, covered: showBottomBar),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: showBottomBar ? 74 : 0),
            child: child,
          ),
          // Persistent floating 4-tab bar: stays rock-steady across tab switches!
          if (showBottomBar) Positioned(
            key: const ValueKey('mobile-persistent-bottom-bar'),
            left: 16,
            right: 16,
            bottom: bottomSafe + 10,
            child: _MobileNavBar(
              activePath: activeTab,
              onSelect: (path) => shell?.selectBottomTab(path),
            ),
          ),
        ],
      ),
    );

    if (shell == null) {
      return StudioRouteChromeScope(showInlineBack: false, child: tabContent);
    }

    return StudioRouteChromeScope(
      showInlineBack: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          shell.backRevision,
          shell.drawerOpenNotifier,
        ]),
        builder: (ctx, c) {
          final hasLocal = shell.checkHasLocalBack();
          final drawerIsOpen = shell.drawerOpenNotifier.value;
          return PopScope(
            canPop: !hasLocal && !drawerIsOpen,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop &&
                  (shell.checkHasLocalBack() ||
                      shell.drawerOpenNotifier.value)) {
                shell.goBack();
              }
            },
            child: _MobilePersistentDrawerHost(
              drawerOpen: shell.drawerOpenNotifier,
              canSwipeOpen: !hasLocal,
              drawerBuilder: shell.mobileDrawerBuilder,
              child: c!,
            ),
          );
        },
        child: tabContent,
      ),
    );
  }
}

/// Hosts the mobile side Drawer INSIDE the primary tabs shell (UNDER pushed
/// routes!), so opening Settings/Adapters/etc. from the Drawer keeps the Drawer
/// open underneath: swiping right to return directly uncovers the ALREADY-OPEN
/// Drawer with zero flash, and opening the Drawer NEVER scales or lifts the
/// bottom bar!
class _MobilePersistentDrawerHost extends StatefulWidget {
  const _MobilePersistentDrawerHost({
    required this.drawerOpen,
    required this.canSwipeOpen,
    required this.drawerBuilder,
    required this.child,
  });

  final ValueNotifier<bool> drawerOpen;
  final bool canSwipeOpen;
  final WidgetBuilder drawerBuilder;
  final Widget child;

  @override
  State<_MobilePersistentDrawerHost> createState() =>
      _MobilePersistentDrawerHostState();
}

class _MobilePersistentDrawerHostState extends State<_MobilePersistentDrawerHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _dragging = false;
  bool _dragEligible = false;
  bool _startedOpen = false;
  double _hostWidth = 390.0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
      value: widget.drawerOpen.value ? 1.0 : 0.0,
    );
    widget.drawerOpen.addListener(_syncFromNotifier);
  }

  @override
  void didUpdateWidget(covariant _MobilePersistentDrawerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.drawerOpen != widget.drawerOpen) {
      oldWidget.drawerOpen.removeListener(_syncFromNotifier);
      widget.drawerOpen.addListener(_syncFromNotifier);
      _syncFromNotifier();
    }
  }

  void _syncFromNotifier() {
    if (!mounted || _dragging) return;
    if (widget.drawerOpen.value) {
      _ctrl.animateTo(1.0, curve: Curves.easeOutCubic);
    } else {
      _ctrl.animateTo(0.0, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    widget.drawerOpen.removeListener(_syncFromNotifier);
    _ctrl.dispose();
    super.dispose();
  }

  double get _drawerWidth => (_hostWidth - 48.0).clamp(240.0, 320.0);

  void _onDragStart(DragStartDetails details) {
    final isOpen = _ctrl.value > 0.5;
    _startedOpen = isOpen;
    if (isOpen) {
      _dragEligible = true;
    } else if (widget.canSwipeOpen &&
        details.localPosition.dx <= _hostWidth * 0.50) {
      _dragEligible = true;
    } else {
      _dragEligible = false;
    }
    if (_dragEligible) {
      _dragging = true;
      _ctrl.stop();
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragEligible || !_dragging) return;
    _ctrl.value =
        (_ctrl.value + details.delta.dx / _drawerWidth).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragEligible || !_dragging) return;
    _dragging = false;
    _dragEligible = false;
    final vx = details.velocity.pixelsPerSecond.dx;
    // Symmetric tactile thresholds:
    // - Opening: drag >= 25% right OR gentle rightward flick (vx >= 260)
    // - Closing: drag >= 22% left (_ctrl.value <= 0.78) OR gentle leftward flick (vx <= -240)
    final bool shouldOpen;
    if (_startedOpen) {
      shouldOpen = !(_ctrl.value <= 0.78 || vx <= -240);
    } else {
      shouldOpen = _ctrl.value >= 0.25 || vx >= 260;
    }
    widget.drawerOpen.value = shouldOpen;
    _ctrl.animateTo(
      shouldOpen ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
    );
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _dragEligible = false;
    final shouldOpen = _ctrl.value >= 0.5;
    widget.drawerOpen.value = shouldOpen;
    _ctrl.animateTo(
      shouldOpen ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, box) {
        if (box.maxWidth.isFinite && box.maxWidth > 0) {
          _hostWidth = box.maxWidth;
        }
        final drawerW = _drawerWidth;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart:
              (widget.canSwipeOpen || _ctrl.value > 0.01) ? _onDragStart : null,
          onHorizontalDragUpdate:
              (widget.canSwipeOpen || _ctrl.value > 0.01) ? _onDragUpdate : null,
          onHorizontalDragEnd:
              (widget.canSwipeOpen || _ctrl.value > 0.01) ? _onDragEnd : null,
          onHorizontalDragCancel:
              (widget.canSwipeOpen || _ctrl.value > 0.01) ? _onDragCancel : null,
          child: AnimatedBuilder(
            animation: _ctrl,
            child: widget.child,
            builder: (context, tabChild) {
              final v = _ctrl.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  // Keep underlying page & 4-tab bottom bar 100% anchored (ZERO scale/lift!)
                  IgnorePointer(
                    ignoring: v > 0.1,
                    child: tabChild,
                  ),
                  if (v > 0.001)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.drawerOpen.value = false,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.42 * v),
                      ),
                    ),
                  if (v > 0.001)
                    Positioned(
                      left: -drawerW * (1.0 - v),
                      top: 0,
                      bottom: 0,
                      width: drawerW,
                      child: widget.drawerBuilder(context),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
