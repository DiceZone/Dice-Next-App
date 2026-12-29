import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_models.dart';
import '../auth/auth_gate.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../platform/android_bridge.dart';
import '../platform/bundled_core_host.dart';
import '../platform/core_discovery.dart';
import '../platform/desktop_windows.dart';
import '../skin/skin_theme.dart';
import '../state/app_state.dart';
import '../theme/app_tokens.dart';
import '../utils/client_error_logs.dart';
import '../widgets/about_badge.dart';
import '../widgets/draggable_panel.dart';
import '../widgets/overflow_text.dart';
import '../widgets/secret_text_field.dart';
import '../widgets/v2_ui.dart';
import '../widgets/theme_switch.dart';
import '../widgets/windows_frame_style.dart';
import 'about_page.dart';
import 'bot_basic_settings_view.dart';
import 'client_error_logs_view.dart';
import 'performance_view.dart';
import 'sso_settings_page.dart';
import 'storage_view.dart';
import 'feedback_view.dart';
import 'personalization_settings_view.dart';
import 'system_sub_settings_views.dart';

enum _SysSection {
  webui,
  basic,
  features,
  cloud,
  mcp,
  notice,
  schedules,
  backup,
  appearance,
  connection,
  android,
  performance,
  storage,
  errorLogs,
  feedback,
  updates,
  about,
  quit,
}

/// Opens floating System Settings on desktop, or navigates to `/settings`
/// on phones, tablets, and other touch shells.
Future<void> showSettingsModal(
  BuildContext context, {
  String? section,
  String? scope,
  String? target,
}) async {
  final host = context.findAncestorStateOfType<_DesktopSettingsHostState>();
  if (MediaQuery.sizeOf(context).width >= 860 &&
      host != null &&
      !isTouchShell(context)) {
    return host.open(section: section, scope: scope, target: target);
  }
  host?._close();

  final params = <String, String>{
    if (section != null && section.isNotEmpty) 'section': section,
    if (scope != null && scope.isNotEmpty) 'scope': scope,
    if (target != null && target.isNotEmpty) 'target': target,
  };
  final uri = Uri(
    path: '/settings',
    queryParameters: params.isEmpty ? null : params,
  );
  StudioShellScope.navigate(context, uri.toString());
}

/// Keeps the settings panel mounted across page changes inside [AuthGate].
class DesktopSettingsHost extends StatefulWidget {
  const DesktopSettingsHost({super.key, required this.child});

  final Widget child;

  @override
  State<DesktopSettingsHost> createState() => _DesktopSettingsHostState();
}

class _DesktopSettingsHostState extends State<DesktopSettingsHost> {
  final _portal = OverlayPortalController();
  Completer<void>? _closed;
  bool _settingsInFront = false;
  DesktopWindows? _desktopWindows;
  ({String? section, String? scope, String? target}) _request =
      (section: null, scope: null, target: null);
  int _requestRevision = 0;

  Future<void> open({String? section, String? scope, String? target}) async {
    final windows = _desktopWindows = context.read<DesktopWindows?>();
    final targeted = section != null || scope != null || target != null;
    if (targeted || (_closed == null && windows?.settingsViewId == null)) {
      setState(() {
        _request = (section: section, scope: scope, target: target);
        _requestRevision++;
      });
    }
    if (windows != null) {
      final opened = await windows.showSettings(
        title: context.tr('nav.system'),
        page: _buildPage(
          onClose: () => unawaited(windows.closeSettings()),
          onNativeDrag: windows.dragSettings,
        ),
        replacePage: targeted,
      );
      if (!mounted) {
        if (opened) await windows.closeSettings();
        return;
      }
      if (opened) return windows.whenSettingsClosed;
    }
    _closed ??= Completer<void>();
    setState(() => _settingsInFront = true);
    _portal.show();
    return _closed!.future;
  }

  void _raiseMain() {
    if (_settingsInFront) setState(() => _settingsInFront = false);
  }

  void _close() {
    if (!_portal.isShowing) return;
    _portal.hide();
    _settingsInFront = false;
    _closed?.complete();
    _closed = null;
  }

  @override
  void dispose() {
    _closed?.complete();
    final windows = _desktopWindows;
    if (windows?.settingsViewId != null) unawaited(windows!.closeSettings());
    super.dispose();
  }

  Widget _buildPage({
    VoidCallback? onClose,
    ValueChanged<PointerEvent>? onNativeDrag,
  }) => SettingsPage(
    key: ValueKey(_requestRevision),
    initialSection: _request.section,
    initialScope: _request.scope,
    initialTarget: _request.target,
    inModal: true,
    onCloseModal: onClose,
    onNativeDrag: onNativeDrag,
  );

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (context) {
        final size = MediaQuery.sizeOf(context);
        final settings = StudioDraggablePanel(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: (size.width * 0.84).clamp(720.0, 960.0),
            height: (size.height * 0.84).clamp(520.0, 680.0),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: StudioDialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                insetPadding: EdgeInsets.zero,
                child: SettingsWindowSurface(
                  elevation: 20,
                  child: AboutBadgeHost(child: _buildPage(onClose: _close)),
                ),
              ),
            ),
          ),
        );
        return Visibility(
          visible: _settingsInFront,
          maintainState: true,
          child: settings,
        );
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent) _raiseMain();
          return KeyEventResult.ignored;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _raiseMain(),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Multi-level hierarchical System Settings preserving ALL official WebUI major
/// categories (`WebUI 设置`, `基础设置` with Scope, `云服务`, `MCP 服务`,
/// `通知设置`, `定时任务`, `备份恢复`) plus client appearance, core connection,
/// Android keep-alive, and `关于项目` (statistics, storage, logs, feedback, updates).
class SettingsWindowSurface extends StatelessWidget {
  const SettingsWindowSurface({
    super.key,
    this.nativeFrame = false,
    this.elevation = 0,
    required this.child,
  });

  final bool nativeFrame;
  final double elevation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (nativeFrame) {
      final sidebar = _settingsSidebarColor(tokens, isDark);
      return WindowsFrameStyle(
        settings: true,
        radius: tokens.windowRadius,
        colors: [
          sidebar,
          tokens.canvasGrouped,
          sidebar,
          tokens.canvasGrouped,
          tokens.border,
        ],
        child: ColoredBox(color: tokens.background, child: child),
      );
    }
    return Material(
      color: tokens.background,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.55 : 0.25),
      elevation: elevation,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.r(12)),
        side: BorderSide(
          color: tokens.border,
          width: 1 / MediaQuery.devicePixelRatioOf(context),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

Color _settingsSidebarColor(AppTokens tokens, bool isDark) =>
    tokens.skin != null
        ? tokens.rail
        : isDark
            ? const Color(0xFF181A20)
            : Colors.white;

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.initialSection,
    this.initialScope,
    this.initialTarget,
    this.inModal = false,
    this.onCloseModal,
    this.onNativeDrag,
  });

  final String? initialSection;
  final String? initialScope;
  final String? initialTarget;
  final bool inModal;
  final VoidCallback? onCloseModal;
  final ValueChanged<PointerEvent>? onNativeDrag;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsSubRoute {
  const _SettingsSubRoute({
    required this.id,
    required this.title,
    required this.builder,
    this.trailingBuilder,
  });

  final String id;
  final String title;
  final WidgetBuilder builder;
  final WidgetBuilder? trailingBuilder;
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final ObscuringTextEditingController _panelPasswordController =
      ObscuringTextEditingController();

  late _SysSection _activeSection;
  _SysSection _lastNonQuitSection = _SysSection.basic;
  bool _mobileInDetail = false;
  bool _openedDirectlyToSection = false;
  bool _quittingApp = false;
  final List<_SettingsSubRoute> _subPages = [];
  final PageStorageBucket _scrollBucket = PageStorageBucket();
  bool _navForward = true;
  int _subSeq = 0;

  StudioShellScope? _shell;
  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () =>
        !widget.inModal &&
        (_subPages.isNotEmpty ||
            (_mobileInDetail && !_openedDirectlyToSection)),
    onBack: _popSubPage,
  );

  void _pushSubPage({
    required String title,
    required WidgetBuilder builder,
    WidgetBuilder? trailingBuilder,
  }) {
    setState(() {
      _navForward = true;
      _subPages.add(_SettingsSubRoute(
        id: 'sub-${++_subSeq}',
        title: title,
        builder: builder,
        trailingBuilder: trailingBuilder,
      ));
    });
    _shell?.notifyBackStateChanged();
  }

  void _popSubPage() {
    if (_subPages.isEmpty) {
      if (_mobileInDetail && !_openedDirectlyToSection) {
        setState(() {
          _navForward = false;
          _mobileInDetail = false;
        });
        _shell?.notifyBackStateChanged();
      } else if (!widget.inModal) {
        _shell?.goBack();
      }
      return;
    }
    setState(() {
      _navForward = false;
      _subPages.removeLast();
    });
    _shell?.notifyBackStateChanged();
  }

  void _popSubCount(int count) {
    if (count <= 0) return;
    setState(() {
      _navForward = false;
      for (var i = 0; i < count && _subPages.isNotEmpty; i++) {
        _subPages.removeLast();
      }
    });
    _shell?.notifyBackStateChanged();
  }

  void _selectDesktopSection(_SysSection sec) {
    if (_activeSection != sec) {
      if (sec != _SysSection.quit) {
        _lastNonQuitSection = sec;
      } else if (_activeSection != _SysSection.quit) {
        _lastNonQuitSection = _activeSection;
      }
      _scrollBucket.writeState(
        context,
        0.0,
        identifier: PageStorageKey<String>(
          sec == _SysSection.about
              ? 'settings-about:d'
              : 'settings-desktop-detail:${sec.name}',
        ),
      );
    }
    setState(() {
      _activeSection = sec;
      _subPages.clear();
    });
    _shell?.notifyBackStateChanged();
  }

  void _openMobileSection(_SysSection sec) {
    _scrollBucket.writeState(
      context,
      0.0,
      identifier: PageStorageKey<String>(
        sec == _SysSection.about
            ? 'settings-about:m'
            : 'settings-mobile-detail:${sec.name}',
      ),
    );
    setState(() {
      _navForward = true;
      _activeSection = sec;
      _subPages.clear();
      _mobileInDetail = true;
    });
    _shell?.notifyBackStateChanged();
  }

  ServerConfig? _serverConfig;
  NetworkInfo? _networkInfo;
  AndroidCoreInfo? _androidInfo;

  bool _loadingServer = true;
  bool _savingServer = false;
  bool _togglingExternal = false;
  bool _savingPassword = false;
  bool _restartingCore = false;
  bool _restartRequired = false;

  _SysSection _parseSection(String? raw) => switch (raw) {
        'webui' => _SysSection.webui,
        'features' => _SysSection.features,
        'basic' => (widget.initialScope != null &&
                widget.initialScope!.isNotEmpty)
            ? _SysSection.features
            : _SysSection.basic,
        'cloud' => _SysSection.cloud,
        'mcp' => _SysSection.mcp,
        'notice' => _SysSection.notice,
        'schedules' => _SysSection.schedules,
        'backup' => _SysSection.backup,
        'appearance' => _SysSection.appearance,
        'connection' => _SysSection.connection,
        'android' => _SysSection.android,
        'performance' => _SysSection.performance,
        'storage' => _SysSection.storage,
        'feedback' => _SysSection.feedback,
        'error-logs' => _SysSection.errorLogs,
        'updates' => _SysSection.updates,
        'about' => _SysSection.about,
        'quit' => _SysSection.quit,
        _ => (widget.initialScope != null && widget.initialScope!.isNotEmpty)
            ? _SysSection.features
            : _SysSection.basic,
      };

  @override
  void initState() {
    super.initState();
    _activeSection = _parseSection(widget.initialSection);
    if (_activeSection != _SysSection.quit) {
      _lastNonQuitSection = _activeSection;
    }
    if (widget.initialSection != null) {
      _mobileInDetail = true;
      _openedDirectlyToSection = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShell = StudioShellScope.maybeOf(context);
    if (nextShell != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = nextShell;
      _shell?.registerBackHandler(_backReg);
    }
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection &&
        widget.initialSection != null) {
      setState(() {
        _activeSection = _parseSection(widget.initialSection);
        _subPages.clear();
        if (_activeSection != _SysSection.quit) {
          _lastNonQuitSection = _activeSection;
        }
        _mobileInDetail = true;
        _openedDirectlyToSection = true;
      });
    }
  }

  @override
  void dispose() {
    _shell?.unregisterBackHandler(_backReg);
    _hostController.dispose();
    _portController.dispose();
    _panelPasswordController.dispose();
    super.dispose();
  }

  Future<void> _loadAll({bool refreshNetwork = false}) async {
    if (!mounted) return;
    final app = context.read<AppState>();
    setState(() => _loadingServer = true);
    try {
      final results = await Future.wait<dynamic>([
        app.api
            .fetchServerConfig()
            .then<ServerConfig?>((v) => v)
            .catchError((_) => null),
        app.api
            .fetchNetworkInfo(refresh: refreshNetwork)
            .then<NetworkInfo?>((v) => v)
            .catchError((_) => null),
        AndroidBridge.getCoreInfo().catchError((_) => null),
        if (app.hasBundledCore)
          app.refreshBundledCoreStatus(probeVersion: true).catchError((_) {}),
      ]);
      if (!mounted) return;
      final cfg = results[0] as ServerConfig?;
      final net = results[1] as NetworkInfo?;
      final android = results[2] as AndroidCoreInfo?;

      setState(() {
        _serverConfig = cfg;
        _networkInfo = net;
        _androidInfo = android;
        if (cfg != null) {
          _hostController.text = cfg.host;
          _portController.text = cfg.port.toString();
          _restartRequired = cfg.restartRequired;
        }
        _loadingServer = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingServer = false);
    }
  }

  void _toast(String text, {Duration duration = const Duration(seconds: 2)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: duration),
    );
  }

  Future<void> _toggleExternalWebui(bool nextValue) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    setState(() => _togglingExternal = true);
    try {
      final updated = await app.api.setExternalWebui(
        nextValue,
        port: _serverConfig?.port ?? 18088,
      );
      if (!mounted) return;
      _restartRequired = _restartRequired || updated.restartRequired;
      if (updated.restartRequired) _toast(l10n.t('settings.server_restart_note'));
      setState(() {
        _serverConfig = ServerConfig(
          host: updated.host,
          port: updated.port,
          allowExternal: updated.allowExternal,
          loopbackOnly: updated.loopbackOnly ?? _serverConfig?.loopbackOnly,
          hasPassword: updated.hasPassword ?? _serverConfig?.hasPassword,
          restartRequired: _restartRequired,
        );
      });
    } catch (e) {
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _togglingExternal = false);
    }
  }

  Future<void> _saveServerConfig() async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      _toast(l10n.t('common.operation_fail'));
      return;
    }
    setState(() => _savingServer = true);
    try {
      final updated = await app.api.updateServerConfig(
        host: host,
        port: port,
        allowExternal: _serverConfig?.allowExternal,
      );
      if (!mounted) return;
      setState(() {
        _serverConfig = updated;
        _restartRequired = updated.restartRequired;
      });
      _toast(
        updated.restartRequired
            ? l10n.t('settings.server_restart_note')
            : l10n.t('common.save_success'),
      );
    } catch (e) {
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _savingServer = false);
    }
  }

  Future<bool> _confirmRestartDialog(
    BuildContext dialogCtx,
    AppLocalizations l10n, {
    required bool bundled,
  }) async {
    final confirmed = await showDialog<bool>(
      context: dialogCtx,
      builder: (ctx) {
        final tokens = AppTokens.of(ctx);
        return StudioAlertDialog(
          backgroundColor: tokens.card,
          title: Text(
            l10n.t(
              bundled
                  ? 'core.bundled_restart_confirm_title'
                  : 'settings.restart_confirm_title',
            ),
            style: TextStyle(fontSize: 16, color: tokens.foreground),
          ),
          content: Text(
            l10n.t(
              bundled
                  ? 'core.bundled_restart_confirm_desc'
                  : 'core.restart_confirm_desc',
            ),
            style: TextStyle(fontSize: 13.5, color: tokens.mutedForeground),
          ),
          actions: [
            V2Button(
              variant: V2ButtonVariant.ghost,
              size: V2ButtonSize.sm,
              label: l10n.t('common.cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            V2Button(
              size: V2ButtonSize.sm,
              label: l10n.t(
                bundled ? 'core.bundled_restart_action' : 'core.restart_action',
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  Future<void> _restartCore({bool requireConfirm = false, BuildContext? dialogCtx}) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    if (_restartingCore || app.restartingCore) return;
    if (requireConfirm) {
      final ok = await _confirmRestartDialog(
        dialogCtx ?? context,
        l10n,
        bundled: app.isConnectedToBundledCore,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _restartingCore = true);
    try {
      final res = await app.restartConnectedCore();
      if (!mounted) return;
      if (res.ok) {
        setState(() => _restartRequired = false);
        _toast(l10n.t('core.restart_done'));
        unawaited(_loadAll());
      } else if (res.error != null) {
        _toast('${l10n.t('common.operation_fail')}: ${res.error}');
      }
    } finally {
      if (mounted) setState(() => _restartingCore = false);
    }
  }

  Future<void> _restartBundledCore({
    required bool confirmIfRunning,
    BuildContext? dialogCtx,
  }) async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    if (_restartingCore || app.restartingCore) return;
    if (confirmIfRunning && app.bundledCoreRunning != false) {
      final ok = await _confirmRestartDialog(
        dialogCtx ?? context,
        l10n,
        bundled: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _restartingCore = true);
    try {
      final res = await app.restartBundledCore();
      if (!mounted) return;
      if (res.ok) {
        setState(() => _restartRequired = false);
        _toast(l10n.t('core.restart_done'));
        unawaited(_loadAll());
      } else if (res.error != null) {
        _toast('${l10n.t('common.operation_fail')}: ${res.error}');
      }
    } finally {
      if (mounted) setState(() => _restartingCore = false);
    }
  }

  Future<void> _savePanelPassword() async {
    final app = context.read<AppState>();
    final l10n = AppLocalizations.of(context);
    final pw = _panelPasswordController.text;
    if (pw.isNotEmpty && !isStrongPanelPassword(pw)) {
      _toast(l10n.t('auth.setup_short'));
      return;
    }
    setState(() => _savingPassword = true);
    try {
      final enabled = await app.api.updatePanelPassword(pw);
      await app.syncActiveConnectionPassword(pw);
      if (!mounted) return;
      _panelPasswordController.clear();
      if (_serverConfig != null) {
        setState(() {
          _serverConfig = ServerConfig(
            host: _serverConfig!.host,
            port: _serverConfig!.port,
            allowExternal: _serverConfig!.allowExternal,
            loopbackOnly: _serverConfig!.loopbackOnly,
            hasPassword: enabled,
            restartRequired: _restartRequired,
          );
        });
      }
      _toast(l10n.t('settings.password_updated'));
      await app.probeCore();
    } catch (e) {
      if (!mounted) return;
      _toast('${l10n.t('common.operation_fail')}: $e');
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  Future<void> _openInBrowser(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (AndroidBridge.isAndroid) {
      await AndroidBridge.openExternalUrl(url);
    } else {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _copyText(String text, AppLocalizations l10n) async {
    await Clipboard.setData(ClipboardData(text: text));
    _toast(l10n.t('common.copy_success'));
  }

  Future<void> _confirmQuitApp() async {
    if (_quittingApp) return;
    setState(() => _quittingApp = true);
    try {
      await BundledCoreHost.instance.quitApp();
    } finally {
      if (mounted) setState(() => _quittingApp = false);
    }
  }

  String _sectionTitle(_SysSection sec, AppLocalizations l10n) => switch (sec) {
        _SysSection.webui => l10n.t('nav.webui'),
        _SysSection.basic => l10n.t('nav.settings'),
        _SysSection.features => l10n.t('settings.features_title'),
        _SysSection.cloud => l10n.t('cloud.title'),
        _SysSection.mcp => l10n.t('mcp.title'),
        _SysSection.notice => l10n.t('nav.notice'),
        _SysSection.schedules => l10n.t('nav.schedules'),
        _SysSection.backup => l10n.t('nav.backup'),
        _SysSection.appearance => l10n.t('settings.app_section'),
        _SysSection.connection => l10n.t('settings.core_section'),
        _SysSection.android => l10n.t('settings.android_keepalive_section'),
        _SysSection.performance => l10n.t('performance.title'),
        _SysSection.storage => l10n.t('storage.title'),
        _SysSection.feedback => l10n.t('feedbackCenter.title'),
        _SysSection.errorLogs => l10n.t('app_native.error_logs.title'),
        _SysSection.updates => l10n.t('about.update_section'),
        _SysSection.about => l10n.t('nav.about'),
        _SysSection.quit => l10n.t('app_native.quit_app.title'),
      };

  /// Pages collected under 「关于项目」, in display order. Links to one of them
  /// (e.g. `section=performance`) open it directly.
  static const _aboutSections = <_SysSection, IconData>{
    _SysSection.updates: LucideIcons.refreshCw,
    _SysSection.performance: LucideIcons.activity,
    _SysSection.storage: LucideIcons.hardDrive,
    _SysSection.errorLogs: LucideIcons.fileWarning,
    _SysSection.feedback: LucideIcons.messagesSquare,
  };

  /// The page a section is listed on when it is not in the settings list itself.
  static _SysSection? _parentSection(_SysSection sec) =>
      sec == _SysSection.webui
          ? _SysSection.connection
          : _aboutSections.containsKey(sec)
              ? _SysSection.about
              : null;

  Widget _aboutSubPage(_SysSection sec, AppState app) => switch (sec) {
        _SysSection.performance => PerformanceView(
            key: ValueKey(app.coreUrl),
            api: app.api,
            bundled: app.isConnectedToBundledCore,
          ),
        _SysSection.storage =>
          StorageView(key: ValueKey(app.coreUrl), api: app.api),
        _SysSection.feedback =>
          FeedbackView(key: ValueKey(app.coreUrl), api: app.api),
        _SysSection.errorLogs =>
          ClientErrorLogsView(logs: ClientErrorLogs.instance),
        _ => const UpdateSettingsView(),
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canvasBg = StudioGroupedStyleScope.canvasColor(context);
    final iconInk = tokens.foreground.withValues(alpha: 0.84);

    final coreFeatureCategories = <(_SysSection, IconData, String)>[
      (_SysSection.basic, LucideIcons.slidersHorizontal, l10n.t('nav.settings')),
      (
        _SysSection.features,
        LucideIcons.bot,
        l10n.t('settings.features_title'),
      ),
      (_SysSection.cloud, LucideIcons.cloud, l10n.t('cloud.title')),
      (_SysSection.mcp, LucideIcons.plugZap, l10n.t('mcp.title')),
      (_SysSection.notice, LucideIcons.bell, l10n.t('nav.notice')),
      (_SysSection.schedules, LucideIcons.clock, l10n.t('nav.schedules')),
      (_SysSection.backup, LucideIcons.archive, l10n.t('nav.backup')),
      (
        _SysSection.appearance,
        LucideIcons.palette,
        l10n.t('settings.app_section'),
      ),
    ];
    final metaCategories = <(_SysSection, IconData, String)>[
      (
        _SysSection.connection,
        LucideIcons.link2,
        l10n.t('settings.core_section'),
      ),
      if (_androidInfo?.nativeAvailable == true)
        (
          _SysSection.android,
          LucideIcons.smartphone,
          l10n.t('settings.android_keepalive_section'),
        ),
      (_SysSection.about, LucideIcons.info, l10n.t('nav.about')),
    ];

    String themeShortLabel() => switch (app.themeMode) {
          ThemeMode.light => l10n.t('settings.theme_light'),
          ThemeMode.dark => l10n.t('settings.theme_dark'),
          ThemeMode.system => l10n.t('settings.theme_system'),
        };

    String langShortLabel() {
      for (final lang in supportedAppLanguages) {
        if (lang.code == app.languageCode) return lang.label;
      }
      return app.languageCode;
    }

    final isMac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    final topSafeInset = isMac
        ? 30.0
        : MediaQuery.paddingOf(context).top;

    Widget activeBody(BuildContext paneCtx, {required bool isTwoPane}) =>
        switch (_activeSection) {
          _SysSection.webui =>
            _buildWebuiAndNetworkPane(paneCtx, app, l10n, tokens),
          _SysSection.basic => const SystemBasicSettingsView(),
          _SysSection.features => BotFeatureSettingsView(
              key: ValueKey('${widget.initialScope}:${widget.initialTarget}'),
              initialScope: widget.initialScope,
              initialTarget: widget.initialTarget,
            ),
          _SysSection.cloud => const CloudSettingsView(),
          _SysSection.mcp => const McpSettingsView(),
          _SysSection.notice => const NoticeSettingsView(),
          _SysSection.schedules => const SchedulesSettingsView(),
          _SysSection.backup => const BackupSettingsView(),
          _SysSection.appearance => _buildAppearancePane(app, l10n, tokens),
          _SysSection.connection =>
            _buildConnectionPane(paneCtx, app, l10n, tokens),
          _SysSection.android => _buildAndroidPane(l10n, tokens),
          _ when _aboutSections.containsKey(_activeSection) =>
            _aboutSubPage(_activeSection, app),
          _SysSection.quit => _buildQuitAppPane(
              app,
              l10n,
              tokens,
              isTwoPane: isTwoPane,
            ),
          _ => const SizedBox.shrink(),
        };

    final aboutEntries = [
      for (final MapEntry(key: sec, value: icon) in _aboutSections.entries)
        StudioGroupedRow(
          leading: Icon(icon, size: 19, color: iconInk),
          title: _sectionTitle(sec, l10n),
          value: sec != _SysSection.updates
              ? null
              : app.updateAvailable
                  ? l10n.t('about.phase_available')
                  : l10n.t('about.phase_up_to_date'),
          isNew: sec == _SysSection.updates && app.updateAvailable,
          showChevron: true,
          onTap: () => _pushSubPage(
            title: _sectionTitle(sec, l10n),
            builder: (_) => _aboutSubPage(sec, app),
          ),
        ),
    ];

    String? indexValue(_SysSection sec) => switch (sec) {
          _SysSection.appearance => '${themeShortLabel()} · ${langShortLabel()}',
          _SysSection.connection when app.coreDisconnected =>
            l10n.t('header.disconnected'),
          _SysSection.connection
              when app.activeConnection?.name.isNotEmpty == true =>
            app.activeConnection!.name,
          _SysSection.connection => l10n.t('header.connected'),
          _SysSection.about => app.coreVersion?.formatted(),
          _ => null,
        };

    final showLogout =
        app.authStatus != null && !app.authStatus!.passwordless;

    return PageStorage(
      bucket: _scrollBucket,
      child: StudioGroupedStyleScope(
      groupedSheet: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTwoPane = !isTouchShell(context) &&
              (widget.inModal || constraints.maxWidth >= 700);

          return StudioSettingsNavScope(
            isDesktop: isTwoPane,
            pushPage: _pushSubPage,
            popPage: _popSubPage,
            popCount: _popSubCount,
            child: Builder(
              builder: (scopedCtx) {
                if (!isTwoPane) {
                  final isAbout = _activeSection == _SysSection.about;
                  final subSnapshot =
                      List<_SettingsSubRoute>.unmodifiable(_subPages);

                  Widget buildSettingsIndex() => Column(
                        key: const ValueKey('settings-index'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: topSafeInset),
                          _SettingsMobileBar(
                            title: l10n.t('nav.system'),
                            onBack: MediaQuery.sizeOf(context).width >= 860
                                ? null
                                : () {
                                    final shell =
                                        StudioShellScope.maybeOf(context);
                                    if (shell != null) {
                                      shell.goBack();
                                    } else {
                                      context.go('/');
                                    }
                                  },
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const PageStorageKey<String>(
                                'settings-mobile-index',
                              ),
                              primary: false,
                              padding:
                                  const EdgeInsets.fromLTRB(16, 6, 16, 36),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final (label, items) in [
                                    (l10n.t('nav.system'), coreFeatureCategories),
                                    (null, metaCategories),
                                  ]) ...[
                                    if (label == null) const SizedBox(height: 16),
                                    StudioGroupedSection(
                                      title: label,
                                      children: [
                                        for (final (sec, icon, title) in items)
                                          StudioGroupedRow(
                                            leading: Icon(
                                              icon,
                                              size: 19,
                                              color: iconInk,
                                            ),
                                            title: title,
                                            value: indexValue(sec),
                                            isNew: sec == _SysSection.about &&
                                                app.updateAvailable,
                                            showChevron: true,
                                            onTap: () => _openMobileSection(sec),
                                          ),
                                      ],
                                    ),
                                  ],
                                  if (!kIsWeb || showLogout) ...[
                                    const SizedBox(height: 16),
                                    StudioGroupedSection(
                                      children: [
                                        if (kIsWeb)
                                          StudioGroupedRow(
                                            leading: Icon(
                                              LucideIcons.logOut,
                                              size: 19,
                                              color: tokens.destructive,
                                            ),
                                            title: l10n.t('header.logout'),
                                            destructive: true,
                                            showChevron: true,
                                            onTap: app.logout,
                                          ),
                                        if (!kIsWeb)
                                          StudioGroupedRow(
                                            leading: Icon(
                                              LucideIcons.power,
                                              size: 19,
                                              color: tokens.destructive,
                                            ),
                                            title: l10n.t(
                                              'app_native.quit_app.title',
                                            ),
                                            destructive: true,
                                            showChevron: true,
                                            onTap: () => _openMobileSection(
                                              _SysSection.quit,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      );

                  final Widget indexWidget = KeyedSubtree(
                    key: const ValueKey('settings-index'),
                    child: buildSettingsIndex(),
                  );
                  final Widget mobileScreen;
                  if (_mobileInDetail) {
                    final Widget rootDetail = isAbout
                        ? AboutScrollHost(
                            mobileMode: true,
                            topSafeInset: topSafeInset,
                            onBack: _popSubPage,
                            entries: aboutEntries,
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(height: topSafeInset),
                              _SettingsMobileBar(
                                title: _sectionTitle(_activeSection, l10n),
                                onBack: _popSubPage,
                              ),
                              Expanded(
                                child: SingleChildScrollView(
                                  key: PageStorageKey<String>(
                                    'settings-mobile-detail:${_activeSection.name}',
                                  ),
                                  primary: false,
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 6, 16, 36),
                                  child: activeBody(scopedCtx, isTwoPane: false),
                                ),
                              ),
                            ],
                          );

                    mobileScreen = _SettingsSubRouteStack(
                      key: ValueKey('detail:${_activeSection.name}'),
                      root: rootDetail,
                      subPages: subSnapshot,
                      forward: _navForward,
                      surfaceColor: canvasBg,
                      onSwipeBack: _popSubPage,
                      subPageBuilder: (ctx, sub) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: topSafeInset),
                          _SettingsMobileBar(
                            title: sub.title,
                            onBack: _popSubPage,
                            trailing: sub.trailingBuilder?.call(ctx),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: PageStorageKey<String>(
                                'settings-mobile-sub:${sub.id}',
                              ),
                              primary: false,
                              padding:
                                  const EdgeInsets.fromLTRB(16, 6, 16, 36),
                              child: sub.builder(ctx),
                            ),
                          ),
                        ],
                      ),
                    );
                  } else {
                    mobileScreen = indexWidget;
                  }

                  return StudioCanvas(
                    color: canvasBg,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: StudioDirectionalSwitcher(
                          forward: _navForward,
                          surfaceColor: canvasBg,
                          canSwipeBack: _mobileInDetail &&
                              !_openedDirectlyToSection &&
                              subSnapshot.isEmpty,
                          underlyingChild:
                              _mobileInDetail ? indexWidget : null,
                          onSwipeBack: _popSubPage,
                          child: mobileScreen,
                        ),
                      ),
                    ),
                  );
                }

            // Desktop two-pane settings with full N-level drill-down support
            // in the right pane + neutral pure-white left sidebar!
            final skinned = tokens.skin != null;
            final sidebarBg = _settingsSidebarColor(tokens, isDark);
            final subSnapshot = List<_SettingsSubRoute>.unmodifiable(_subPages);
            final isAbout = _activeSection == _SysSection.about;
            final parentSection = _parentSection(_activeSection);

            Widget buildDesktopHeader({
              required String title,
              required bool showBack,
              Widget? trailing,
              VoidCallback? onBack,
            }) {
              return Container(
                height: 54,
                padding: EdgeInsets.fromLTRB(showBack ? 14 : 26, 0, 14, 0),
                decoration: tokens.skinned(
                  'topbar',
                  BoxDecoration(
                    color: skinned ? tokens.card : canvasBg,
                    border: Border(
                      bottom: BorderSide(
                        color: skinned
                            ? tokens.border
                            : isDark
                                ? const Color(0xFF22252F)
                                : const Color(0xFFE6E8EC),
                        width: 0.5,
                      ),
                    ),
                  ),
                  own: const {'border'},
                ),
                child: Row(
                  children: [
                    if (showBack) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(tokens.r(8)),
                        onTap: onBack ?? _popSubPage,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Icon(
                            LucideIcons.chevronLeft,
                            size: 20,
                            color: tokens.topbarInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: StudioPanelDragHandle(
                        key: const ValueKey('settings-title-drag'),
                        cursor: SystemMouseCursors.basic,
                        onNativeDrag: widget.onNativeDrag,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: OverflowText(
                            title,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0,
                              color: tokens.topbarInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (trailing != null)
                      SkinBarText(part: 'topbar', child: trailing),
                    if (widget.onCloseModal != null)
                      SkinBarText(
                        part: 'topbar',
                        child: V2Button(
                          variant: V2ButtonVariant.ghost,
                          size: V2ButtonSize.icon,
                          icon: LucideIcons.x,
                          tooltip: l10n.t('common.close'),
                          onPressed: widget.onCloseModal,
                        ),
                      ),
                  ],
                ),
              );
            }

            final Widget desktopRoot = isAbout
                ? AboutScrollHost(
                    mobileMode: false,
                    onCloseModal: widget.onCloseModal,
                    onNativeDrag: widget.onNativeDrag,
                    entries: aboutEntries,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      buildDesktopHeader(
                        title: _sectionTitle(_activeSection, l10n),
                        showBack: parentSection != null,
                        onBack: parentSection == null
                            ? null
                            : () => _selectDesktopSection(parentSection),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: PageStorageKey<String>(
                            'settings-desktop-detail:${_activeSection.name}',
                          ),
                          primary: false,
                          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 660),
                              child: activeBody(scopedCtx, isTwoPane: true),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );

            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 214,
                  decoration: tokens.skinned(
                    'sidebar',
                    BoxDecoration(
                      color: sidebarBg,
                      border: Border(
                        right: BorderSide(
                          color: skinned
                              ? tokens.border
                              : isDark
                                  ? const Color(0xFF262934)
                                  : const Color(0xFFEAECEF),
                        ),
                      ),
                    ),
                    own: const {'border'},
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StudioPanelDragHandle(
                        key: const ValueKey('settings-sidebar-drag'),
                        cursor: SystemMouseCursors.basic,
                        onNativeDrag: widget.onNativeDrag,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
                          child: _SettingsSidebarGroupLabel(l10n.t('nav.system')),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          key: const PageStorageKey<String>(
                            'settings-desktop-sidebar',
                          ),
                          primary: false,
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          children: [
                            for (final (sec, icon, title) in coreFeatureCategories)
                              _SettingsCategoryTile(
                                icon: icon,
                                label: title,
                                selected: _activeSection == sec,
                                onTap: () => _selectDesktopSection(sec),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 8,
                              ),
                              child: Divider(
                                height: 0.5,
                                thickness: 0.5,
                                color: tokens.hairline,
                              ),
                            ),
                            for (final (sec, icon, title) in metaCategories)
                              _SettingsCategoryTile(
                                icon: icon,
                                label: title,
                                selected: _activeSection == sec ||
                                    parentSection == sec,
                                badgeDot: sec == _SysSection.about &&
                                    app.updateAvailable,
                                onTap: () => _selectDesktopSection(sec),
                              ),
                            if (!kIsWeb) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 8,
                                ),
                                child: Divider(
                                  height: 0.5,
                                  thickness: 0.5,
                                  color: tokens.hairline,
                                ),
                              ),
                              _SettingsCategoryTile(
                                icon: LucideIcons.power,
                                label: l10n.t('app_native.quit_app.title'),
                                selected: _activeSection == _SysSection.quit,
                                destructive: true,
                                onTap: () =>
                                    _selectDesktopSection(_SysSection.quit),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: StudioCanvas(
                    color: canvasBg,
                    child: StudioFadeThroughSwitcher(
                      child: _SettingsSubRouteStack(
                        key: ValueKey('desk:${_activeSection.name}'),
                        root: desktopRoot,
                        subPages: subSnapshot,
                        forward: _navForward,
                        surfaceColor: canvasBg,
                        subPageBuilder: (ctx, sub) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            buildDesktopHeader(
                              title: sub.title,
                              showBack: true,
                              trailing: sub.trailingBuilder?.call(ctx),
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                key: PageStorageKey<String>(
                                  'settings-desktop-sub:${sub.id}',
                                ),
                                primary: false,
                                padding:
                                    const EdgeInsets.fromLTRB(24, 18, 24, 32),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 660),
                                    child: sub.builder(ctx),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
              },
            ),
          );
        },
      ),
    ),
    );
  }

  Widget _buildQuitAppPane(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens, {
    required bool isTwoPane,
  }) {
    final hasLocalCore =
        app.hasBundledCore || _androidInfo?.nativeAvailable == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('app_native.quit_app.confirm_title'),
          footer: l10n.t(
            hasLocalCore
                ? 'app_native.quit_app.desc_bundled'
                : 'app_native.quit_app.desc_remote',
          ),
          children: [
            StudioGroupedRow(
              leading: _quittingApp
                  ? SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.destructive,
                      ),
                    )
                  : Icon(
                      LucideIcons.power,
                      size: 19,
                      color: tokens.destructive,
                    ),
              title: l10n.t(
                _quittingApp
                    ? 'app_native.quit_app.quitting'
                    : 'app_native.quit_app.confirm_action',
              ),
              destructive: true,
              showChevron: !_quittingApp,
              onTap: _quittingApp ? null : _confirmQuitApp,
            ),
            StudioGroupedRow(
              leading: Icon(
                LucideIcons.cornerUpLeft,
                size: 19,
                color: tokens.foreground.withValues(alpha: 0.78),
              ),
              title: l10n.t('common.cancel'),
              onTap: _quittingApp
                  ? null
                  : () {
                      if (isTwoPane) {
                        _selectDesktopSection(_lastNonQuitSection);
                      } else {
                        _popSubPage();
                      }
                    },
            ),
          ],
        ),
        // Narrow screens reach logout here instead of on the settings list.
        if (!isTwoPane &&
            app.authStatus != null &&
            !app.authStatus!.passwordless) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            children: [
              StudioGroupedRow(
                leading:
                    Icon(LucideIcons.logOut, size: 19, color: tokens.destructive),
                title: l10n.t('header.logout'),
                destructive: true,
                showChevron: true,
                onTap: _quittingApp
                    ? null
                    : () {
                        widget.onCloseModal?.call();
                        app.logout();
                      },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildWebuiAndNetworkPane(
    BuildContext paneCtx,
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(paneCtx);
    final cfg = _serverConfig;
    final allowExternal = cfg?.allowExternal ?? true;
    final isLoopback = cfg?.isLoopbackOnly ?? false;
    final hasPassword =
        cfg?.hasPassword ?? (app.authStatus?.hasPassword ?? true);
    final showLogout = app.authStatus != null && !app.authStatus!.passwordless;
    final host = cfg?.host ??
        (_hostController.text.isNotEmpty ? _hostController.text : '0.0.0.0');
    final port = cfg?.port ?? 18088;
    final lanUrls = [
      for (final ip in _networkInfo?.lanAddresses ?? const <String>[])
        'http://$ip:$port',
    ];
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Card 1: Toggle ONLY inside white card; explanatory text sits cleanly in gray footer!
        StudioGroupedSection(
          title: l10n.t('settings.network_section'),
          footer: l10n.t('settings.allow_external_desc'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: l10n.t('settings.allow_external_webui'),
              trailing: V2Switch(
                key: const Key('external-webui-switch'),
                value: allowExternal,
                onChanged: (_loadingServer || _togglingExternal)
                    ? null
                    : _toggleExternalWebui,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Card 2: 1-tap copy LAN URL (never wraps title!) + 3rd-level Listen Address form!
        StudioGroupedSection(
          footer: !allowExternal
              ? l10n.t('settings.external_webui_off_note')
              : (isLoopback
                  ? l10n.t('settings.local_only_hint')
                  : l10n.t('settings.external_webui_note')),
          children: [
            if (allowExternal && !isLoopback)
              StudioGroupedRow(
                leading: Icon(LucideIcons.wifi, size: 19, color: iconInk),
                title: l10n.t('settings.lan_urls'),
                value: lanUrls.isEmpty ? l10n.t('common.empty') : lanUrls.first,
                valueMono: lanUrls.isNotEmpty,
                trailingIcon: lanUrls.isNotEmpty ? LucideIcons.copy : null,
                onTap: lanUrls.isEmpty
                    ? () => _loadAll(refreshNetwork: true)
                    : () => _copyText(lanUrls.first, l10n),
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.server, size: 19, color: iconInk),
              title: l10n.t('settings.server_host'),
              value: '$host:$port',
              valueMono: true,
              showChevron: true,
              onTap: (_savingServer || nav == null)
                  ? null
                  : () => nav.openFormEditor(
                        paneCtx,
                        title: l10n.t('settings.server_host'),
                        sectionTitle: l10n.t('settings.network_section'),
                        description: l10n.t('settings.server_restart_note'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'host',
                            label: l10n.t('settings.server_host'),
                            initialValue: host,
                            hintText: '0.0.0.0',
                            monospace: true,
                            autofocus: true,
                          ),
                          StudioFormFieldSpec(
                            key: 'port',
                            label: l10n.t('settings.server_port'),
                            initialValue: port.toString(),
                            hintText: '18088',
                            keyboardType: TextInputType.number,
                            monospace: true,
                          ),
                        ],
                        validator: (v) {
                          final h = v['host']?.trim() ?? '';
                          final p = int.tryParse(v['port']?.trim() ?? '');
                          if (h.isEmpty || p == null || p < 1 || p > 65535) {
                            return l10n.t('common.operation_fail');
                          }
                          return null;
                        },
                        onSave: (v) async {
                          _hostController.text = v['host']!;
                          _portController.text = v['port']!;
                          await _saveServerConfig();
                        },
                      ),
            ),
          ],
        ),
        if (_restartRequired) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.warning.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(tokens.r(12)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.rotateCw, size: 15, color: tokens.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.t('settings.server_restart_note'),
                    style: TextStyle(fontSize: 13, color: tokens.foreground),
                  ),
                ),
                V2Button(
                  size: V2ButtonSize.sm,
                  loading: _restartingCore || app.restartingCore,
                  label: (_restartingCore || app.restartingCore)
                      ? l10n.t('settings.restarting_short')
                      : l10n.t('settings.restart_now'),
                  onPressed: (_restartingCore || app.restartingCore)
                      ? null
                      : _restartCore,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),

        // Panel Password (3rd-level form page — zero dialog!)
        StudioGroupedSection(
          title: l10n.t('settings.panel_password_title'),
          footer: l10n.t('settings.panel_password_hint'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldCheck, size: 19, color: iconInk),
              title: l10n.t('settings.panel_password_title'),
              value: hasPassword
                  ? l10n.t('common.enabled')
                  : l10n.t('common.not_set'),
              valueColor: hasPassword ? tokens.success : null,
              showChevron: true,
              onTap: (_savingPassword || nav == null)
                  ? null
                  : () => nav.openFormEditor(
                        paneCtx,
                        title: l10n.t('settings.panel_password_title'),
                        description: l10n.t('settings.panel_password_hint'),
                        saveLabel: l10n.t('common.save'),
                        cancelLabel: l10n.t('common.cancel'),
                        fields: [
                          StudioFormFieldSpec(
                            key: 'pw',
                            label: l10n.t('settings.panel_password_title'),
                            hintText:
                                l10n.t('settings.panel_password_placeholder'),
                            isSecret: true,
                            maxLength: 64,
                          ),
                        ],
                        validator: (v) {
                          final pw = v['pw'] ?? '';
                          if (pw.isNotEmpty && !isStrongPanelPassword(pw)) {
                            return l10n.t('auth.setup_short');
                          }
                          return null;
                        },
                        onSave: (v) async {
                          _panelPasswordController.text = v['pw'] ?? '';
                          await _savePanelPassword();
                        },
                      ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.logIn, size: 19, color: iconInk),
              title: l10n.t('sso.title'),
              showChevron: true,
              onTap: () => _pushSubPage(
                title: l10n.t('sso.title'),
                builder: (_) => const SsoSettingsPage(),
              ),
            ),
            if (showLogout)
              StudioGroupedRow(
                leading:
                    Icon(LucideIcons.logOut, size: 19, color: tokens.destructive),
                title: l10n.t('header.logout'),
                destructive: true,
                showChevron: true,
                onTap: () {
                  widget.onCloseModal?.call();
                  app.logout();
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppearancePane(
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final followSystem = app.themeMode == ThemeMode.system;
    final skin = app.skin?.skin;
    final lockedMode = app.skin?.lockedMode;
    final fixedMode = followSystem || lockedMode != null;
    final platformDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;

    String currentLangLabel() {
      for (final lang in supportedAppLanguages) {
        if (lang.code == app.languageCode) return lang.label;
      }
      return app.languageCode;
    }

    // Standard ITU-R BT.709 grayscale color matrix used when Follow System is ON
    const grayscaleFilter = ColorFilter.matrix(<double>[
      0.2126, 0.7152, 0.0722, 0, 0,
      0.2126, 0.7152, 0.0722, 0, 0,
      0.2126, 0.7152, 0.0722, 0, 0,
      0, 0, 0, 1, 0,
    ]);

    final previewRow = Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: StudioThemePreviewCard(
                mode: ThemeMode.light,
                label: l10n.t('settings.theme_light'),
                skin: skin,
                selected: !(followSystem && lockedMode == null) && app.shownThemeMode == ThemeMode.light,
                onTap: () => app.setThemeMode(ThemeMode.light),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Center(
              child: StudioThemePreviewCard(
                mode: ThemeMode.dark,
                label: l10n.t('settings.theme_dark'),
                skin: skin,
                selected: !(followSystem && lockedMode == null) && app.shownThemeMode == ThemeMode.dark,
                onTap: () => app.setThemeMode(ThemeMode.dark),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('settings.theme'),
          footer: lockedThemeNote(context, app),
          children: [
            IgnorePointer(
              ignoring: fixedMode,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: fixedMode ? 0.38 : 1.0,
                child: fixedMode
                    ? ColorFiltered(
                        colorFilter: grayscaleFilter,
                        child: previewRow,
                      )
                    : previewRow,
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.monitor, size: 19, color: iconInk),
              title: l10n.t('settings.theme_system'),
              trailing: V2Switch(
                value: followSystem,
                onChanged: lockedMode != null ? null : (on) {
                  if (on) {
                    app.setThemeMode(ThemeMode.system);
                  } else {
                    app.setThemeMode(
                      platformDark ? ThemeMode.dark : ThemeMode.light,
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const PersonalizationSettingsView(),
        const SizedBox(height: 18),
        StudioGroupedSection(
          title: l10n.t('settings.language'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.languages, size: 19, color: iconInk),
              title: l10n.t('settings.language'),
              value: currentLangLabel(),
              showChevron: true,
              onTap: () => _pushSubPage(
                title: l10n.t('settings.language'),
                builder: (_) => StudioSettingsChoicePage<String>(
                  selectedValue: app.languageCode,
                  options: [
                    for (final lang in supportedAppLanguages)
                      StudioChoiceOption(value: lang.code, label: lang.label),
                  ],
                  onSelected: (code) => app.setLanguageCode(code),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConnectionPane(
    BuildContext paneCtx,
    AppState app,
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    final nav = StudioSettingsNavScope.maybeOf(paneCtx);
    final iconInk = tokens.foreground.withValues(alpha: 0.82);
    final active = app.activeConnection;
    final profiles = app.connections;

    void openAddConnection() {
      if (nav == null) return;
      nav.openFormEditor(
        paneCtx,
        title: l10n.t('core.add_connection'),
        description: l10n.t('core.connect_desc'),
        saveLabel: l10n.t('common.add'),
        cancelLabel: l10n.t('common.cancel'),
        fields: [
          StudioFormFieldSpec(
            key: 'name',
            label: l10n.t('core.remark_label'),
            hintText: l10n.t('core.remark_hint'),
            autofocus: true,
          ),
          StudioFormFieldSpec(
            key: 'url',
            label: l10n.t('core.url_label'),
            hintText: l10n.t('core.url_hint'),
            monospace: true,
          ),
          StudioFormFieldSpec(
            key: 'password',
            label: l10n.t('core.password_optional_label'),
            hintText: l10n.t('core.password_optional_hint'),
            isSecret: true,
            maxLength: 64,
          ),
        ],
        validator: (v) {
          final normalized = CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? '');
          return CoreDiscovery.isValidCoreUrl(normalized)
              ? null
              : l10n.t('core.url_invalid');
        },
        onSave: (v) async {
          await app.addConnection(
            name: v['name'] ?? '',
            url: CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? ''),
            password: v['password'] ?? '',
            activate: false,
          );
        },
      );
    }

    void openEditConnection(CoreConnectionProfile profile) {
      if (nav == null) return;
      nav.openFormEditor(
        paneCtx,
        title: l10n.t('core.edit_connection'),
        saveLabel: l10n.t('common.save'),
        saveInDialog: true,
        cancelLabel: l10n.t('common.cancel'),
        fields: [
          StudioFormFieldSpec(
            key: 'name',
            label: l10n.t('core.remark_label'),
            initialValue: profile.name,
            hintText: l10n.t('core.remark_hint'),
            autofocus: true,
          ),
          StudioFormFieldSpec(
            key: 'url',
            label: l10n.t('core.url_label'),
            initialValue: profile.url,
            hintText: l10n.t('core.url_hint'),
            monospace: true,
          ),
          StudioFormFieldSpec(
            key: 'password',
            label: l10n.t('core.password_optional_label'),
            initialValue: profile.password,
            hintText: l10n.t('core.password_optional_hint'),
            isSecret: true,
            maxLength: 64,
          ),
        ],
        validator: (v) {
          final normalized = CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? '');
          return CoreDiscovery.isValidCoreUrl(normalized)
              ? null
              : l10n.t('core.url_invalid');
        },
        onSave: (v) async {
          await app.updateConnection(
            profile.id,
            name: v['name'] ?? '',
            url: CoreDiscovery.normalizeUserCoreUrl(v['url'] ?? ''),
            password: v['password'] ?? '',
          );
          if (profile.id == app.activeConnectionId) {
            await _loadAll();
          }
        },
        destructiveActionLabel: profiles.length > 1
            ? l10n.t('core.delete_connection')
            : null,
        onDestructiveAction: profiles.length > 1
            ? () async {
                final wasActive = profile.id == app.activeConnectionId;
                await app.deleteConnection(profile.id);
                if (wasActive) {
                  await _loadAll();
                }
              }
            : null,
      );
    }

    final restartingAny = _restartingCore || app.restartingCore;
    final bundledRunning = app.bundledCoreRunning;
    final bundledStopped = bundledRunning == false;
    final disabledInk = tokens.mutedForeground.withValues(alpha: 0.45);

    Widget restartSpinner() => SizedBox(
          width: 17,
          height: 17,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: tokens.primary,
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Active Connection Summary
        StudioGroupedSection(
          title: l10n.t('settings.current_core'),
          children: [
            StudioGroupedRow(
              leading: restartingAny
                  ? restartSpinner()
                  : Icon(LucideIcons.activity, size: 19, color: iconInk),
              title: active?.name.isNotEmpty == true
                  ? active!.name
                  : l10n.t('settings.current_core'),
              value: restartingAny
                  ? l10n.t('settings.restarting_short')
                  : (app.coreDisconnected
                      ? l10n.t('header.disconnected')
                      : l10n.t('header.connected')),
              valueColor: restartingAny
                  ? tokens.primary
                  : (app.coreDisconnected ? tokens.warning : tokens.success),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.externalLink, size: 19, color: iconInk),
              title: l10n.t('header.open_browser'),
              value: app.coreUrl,
              valueMono: true,
              showChevron: true,
              onTap: () => _openInBrowser(app.coreUrl),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.globe, size: 19, color: iconInk),
              title: l10n.t('nav.webui'),
              value: l10n.t(
                (_serverConfig?.allowExternal ?? true)
                    ? 'settings.external_enabled_badge'
                    : 'settings.external_disabled_badge',
              ),
              showChevron: true,
              onTap: () => _pushSubPage(
                title: l10n.t('nav.webui'),
                builder: (ctx) => _buildWebuiAndNetworkPane(
                  ctx,
                  ctx.watch<AppState>(),
                  AppLocalizations.of(ctx),
                  AppTokens.of(ctx),
                ),
              ),
            ),
            if (app.isConnectedToRemoteCore)
              StudioGroupedRow(
                leading: restartingAny
                    ? restartSpinner()
                    : Icon(
                        LucideIcons.rotateCw,
                        size: 19,
                        color: tokens.primary,
                      ),
                title: restartingAny
                    ? l10n.t('settings.restarting_short')
                    : l10n.t('core.restart_action'),
                titleColor: restartingAny ? disabledInk : tokens.primary,
                showChevron: !restartingAny,
                onTap: restartingAny
                    ? null
                    : () => _restartCore(
                          requireConfirm: true,
                          dialogCtx: paneCtx,
                        ),
              ),
          ],
        ),
        if (app.hasBundledCore) ...[
          const SizedBox(height: 16),
          StudioGroupedSection(
            title: l10n.t('core.bundled_section'),
            footer: l10n.t('core.bundled_section_footer'),
            children: [
              StudioGroupedRow(
                leading: app.restartingBundledCore
                    ? restartSpinner()
                    : Icon(LucideIcons.cpu, size: 19, color: iconInk),
                title: l10n.t('core.bundled_process_status'),
                badge: app.restartingBundledCore
                    ? V2Badge(
                        label: l10n.t('settings.restarting_short'),
                        variant: V2BadgeVariant.info,
                        dot: true,
                      )
                    : V2Badge(
                        label: bundledRunning == true
                            ? l10n.t('core.status_running')
                            : (bundledStopped
                                ? l10n.t('core.status_stopped')
                                : l10n.t('core.status_unknown')),
                        variant: bundledRunning == true
                            ? V2BadgeVariant.success
                            : (bundledStopped
                                ? V2BadgeVariant.danger
                                : V2BadgeVariant.neutral),
                        dot: true,
                      ),
                value: app.bundledCoreVersion?.formatted() ?? '',
                valueMono: true,
                onTap: restartingAny
                    ? null
                    : () => app.refreshBundledCoreStatus(probeVersion: true),
              ),
              if (app.bundledCoreUrl != null)
                StudioGroupedRow(
                  leading: Icon(LucideIcons.link, size: 19, color: iconInk),
                  title: l10n.t('core.bundled_url'),
                  value: app.bundledCoreUrl!,
                  valueMono: true,
                ),
              StudioGroupedRow(
                leading: app.restartingBundledCore
                    ? restartSpinner()
                    : Icon(
                        bundledStopped ? LucideIcons.play : LucideIcons.rotateCw,
                        size: 19,
                        color: restartingAny
                            ? disabledInk
                            : (bundledStopped
                                ? tokens.success
                                : tokens.primary),
                      ),
                title: app.restartingBundledCore
                    ? l10n.t('settings.restarting_short')
                    : l10n.t(
                        bundledStopped
                            ? 'core.bundled_start_action'
                            : 'core.bundled_restart_action',
                      ),
                titleColor: restartingAny
                    ? disabledInk
                    : (bundledStopped ? tokens.success : tokens.primary),
                showChevron: !restartingAny,
                onTap: restartingAny
                    ? null
                    : () => _restartBundledCore(
                          confirmIfRunning: !bundledStopped,
                          dialogCtx: paneCtx,
                        ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),

        // Multi-Connection Switcher with Custom Remarks
        StudioGroupedSection(
          title: l10n.t('core.saved_connections'),
          footer: l10n.t('core.connections_footer'),
          children: [
            for (final profile in profiles)
              StudioGroupedRow(
                leading: Icon(
                  LucideIcons.server,
                  size: 19,
                  color: profile.id == app.activeConnectionId
                      ? tokens.primary
                      : iconInk,
                ),
                title: profile.name.isNotEmpty ? profile.name : profile.url,
                subtitle: profile.url,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (profile.id == app.activeConnectionId) ...[
                      Icon(LucideIcons.check, size: 18, color: tokens.primary),
                      const SizedBox(width: 6),
                    ],
                    V2Button(
                      variant: V2ButtonVariant.ghost,
                      size: V2ButtonSize.icon,
                      icon: LucideIcons.pencil,
                      tooltip: l10n.t('core.edit_connection'),
                      onPressed: app.changingCoreConnection
                          ? null
                          : () => openEditConnection(profile),
                    ),
                  ],
                ),
                onTap:
                    app.changingCoreConnection ||
                        profile.id == app.activeConnectionId
                    ? null
                    : () async {
                        try {
                          await app.selectConnection(profile.id);
                          if (mounted) await _loadAll();
                        } catch (e) {
                          _toast(
                            e.toString(),
                            duration: const Duration(seconds: 7),
                          );
                        }
                      },
              ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.plus, size: 19, color: tokens.primary),
              title: l10n.t('core.add_connection'),
              tintColor: tokens.primary,
              showChevron: true,
              onTap: app.changingCoreConnection ? null : openAddConnection,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAndroidPane(AppLocalizations l10n, AppTokens tokens) {
    final info = _androidInfo;
    final running = info?.coreRunning ?? false;
    final nativeOk = info?.nativeAvailable ?? false;
    final notifOk = info?.notificationsEnabled ?? true;
    final batteryOk = info?.ignoringBatteryOptimizations ?? false;
    final autostartOk = info?.autostart ?? false;
    final autostartDetectable = info?.autostartDetectable ?? false;
    final bgOk = info?.background ?? false;
    final bgDetectable = info?.backgroundDetectable ?? false;
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioGroupedSection(
          title: l10n.t('settings.android_keepalive_section'),
          footer: context.tr('app_native.ui.settings.s001'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.cpu, size: 19, color: iconInk),
              title: !nativeOk
                  ? l10n.t('settings.android_native_missing')
                  : (running
                      ? l10n.t('settings.android_core_running')
                      : l10n.t('settings.android_core_stopped')),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  V2Badge(
                    label: running
                        ? l10n.t('header.connected')
                        : l10n.t('header.disconnected'),
                    variant: running
                        ? V2BadgeVariant.success
                        : V2BadgeVariant.warning,
                    dot: true,
                  ),
                  if (nativeOk && !running) ...[
                    const SizedBox(width: 8),
                    V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      label: context.tr('app_native.ui.settings.s002'),
                      onPressed: () async {
                        await AndroidBridge.ensureCoreStarted();
                        await Future<void>.delayed(
                          const Duration(milliseconds: 500),
                        );
                        await _loadAll();
                      },
                    ),
                  ],
                ],
              ),
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.bellRing, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings.s003'),
              subtitle: notifOk
                  ? context.tr('app_native.ui.settings.s004')
                  : context.tr('app_native.ui.settings.s005'),
              trailing: notifOk
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.circleCheck,
                          size: 17,
                          color: tokens.success,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          context.tr('app_native.ui.settings.s006'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.mutedForeground,
                          ),
                        ),
                      ],
                    )
                  : V2Button(
                      variant: V2ButtonVariant.primary,
                      size: V2ButtonSize.sm,
                      label: context.tr('app_native.ui.settings.s007'),
                      onPressed: () async {
                        await AndroidBridge.requestNotificationPermission();
                        await AndroidBridge.ensureCoreStarted();
                        await _loadAll();
                      },
                    ),
              showChevron: notifOk,
              onTap: () async {
                if (notifOk) {
                  await AndroidBridge.openNotificationSettings();
                } else {
                  await AndroidBridge.requestNotificationPermission();
                }
                await AndroidBridge.ensureCoreStarted();
                await _loadAll();
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        StudioGroupedSection(
          title: context.tr('app_native.ui.settings.s008'),
          footer: context.tr('app_native.ui.settings.s009'),
          children: [
            StudioGroupedRow(
              leading: Icon(LucideIcons.batteryCharging, size: 19, color: iconInk),
              title: context.tr('about.keep_alive_battery'),
              subtitle: batteryOk
                  ? l10n.t('settings.android_battery_ignored')
                  : l10n.t('settings.android_battery_not_ignored'),
              trailing: batteryOk
                  ? Icon(LucideIcons.circleCheck, size: 18, color: tokens.success)
                  : V2Button(
                      variant: V2ButtonVariant.outline,
                      size: V2ButtonSize.sm,
                      label: l10n.t('settings.android_battery_btn'),
                      onPressed: () async {
                        await AndroidBridge.openKeepAliveItem('battery');
                        await _loadAll();
                      },
                    ),
              onTap: batteryOk
                  ? null
                  : () async {
                      await AndroidBridge.openKeepAliveItem('battery');
                      await _loadAll();
                    },
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.rocket, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings.s010'),
              subtitle: autostartOk
                  ? context.tr('app_native.ui.settings.s011')
                  : (autostartDetectable
                      ? context.tr('app_native.ui.settings.s012')
                      : context.tr('app_native.ui.settings.s013')),
              trailing: autostartOk
                  ? Icon(LucideIcons.circleCheck, size: 18, color: tokens.success)
                  : null,
              showChevron: !autostartOk,
              onTap: () async {
                await AndroidBridge.openKeepAliveItem('autostart');
                await _loadAll();
              },
            ),
            StudioGroupedRow(
              leading: Icon(LucideIcons.shieldCheck, size: 19, color: iconInk),
              title: context.tr('app_native.ui.settings.s014'),
              subtitle: bgOk
                  ? context.tr('app_native.ui.settings.s015')
                  : (bgDetectable
                      ? context.tr('app_native.ui.settings.s016')
                      : context.tr('app_native.ui.settings.s017')),
              trailing: bgOk
                  ? Icon(LucideIcons.circleCheck, size: 18, color: tokens.success)
                  : null,
              showChevron: !bgOk,
              onTap: () async {
                await AndroidBridge.openKeepAliveItem('background');
                await _loadAll();
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _SettingsMobileBar extends StatelessWidget {
  const _SettingsMobileBar({
    required this.title,
    this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          if (onBack != null) ...[
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(tokens.r(10)),
              onTap: onBack,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Icon(
                    LucideIcons.chevronLeft,
                    size: 22,
                    color: tokens.foreground,
                  ),
                ),
              ),
            ),
          ] else
            const SizedBox(width: 20),
          Expanded(
            child: OverflowText(
              title,
              textAlign: onBack != null ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
              ),
            ),
          ),
          if (trailing != null)
            SizedBox(width: 48, child: Center(child: trailing))
          else
            SizedBox(width: onBack != null ? 48 : 20),
        ],
      ),
    );
  }
}

class _SettingsSidebarGroupLabel extends StatelessWidget {
  const _SettingsSidebarGroupLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 5),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w400,
          color: tokens.railMuted,
        ),
      ),
    );
  }
}

class _SettingsCategoryTile extends StatefulWidget {
  const _SettingsCategoryTile({
    required this.icon,
    required this.label,
    required this.selected,
    this.badgeDot = false,
    this.destructive = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool badgeDot;
  final bool destructive;
  final VoidCallback onTap;

  @override
  State<_SettingsCategoryTile> createState() => _SettingsCategoryTileState();
}

class _SettingsCategoryTileState extends State<_SettingsCategoryTile> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = widget.selected
        ? tokens.railActive
        : (_hovered ? tokens.railHover : tokens.railHover.withValues(alpha: 0));
    final states = {
      if (_hovered) SkinState.hover,
      if (widget.selected) SkinState.selected,
      if (_pressed) SkinState.pressed,
      if (_focused) SkinState.focus,
    };
    // Older skins supply the navigation decoration, but never the quit label's ink.
    final custom = widget.destructive && tokens.skinBox('nav.destructive') != null;
    final part = custom ? 'nav.destructive' : 'nav.item';
    final box = widget.destructive && !custom ? null : tokens.skinBox(part, states);

    final tile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: custom ? (_) => setState(() => _pressed = true) : null,
          onTapUp: custom ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: custom ? () => setState(() => _pressed = false) : null,
          child: SkinContainer(
            part,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(tokens.r(8)),
            ),
            states: states,
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 16.5,
                  color: box.ink(widget.destructive
                      ? tokens.destructive
                      : widget.selected
                          ? tokens.foreground
                          : tokens.foreground.withValues(alpha: 0.72)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OverflowText(
                    box.label(widget.label),
                    style: box.style(TextStyle(
                      fontSize: 13.5,
                      fontWeight:
                          widget.selected ? FontWeight.w500 : FontWeight.w400,
                      color: widget.destructive
                          ? tokens.destructive
                          : (widget.selected
                              ? tokens.foreground
                              : tokens.foreground.withValues(alpha: 0.84)),
                    )),
                  ),
                ),
                if (widget.badgeDot)
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFF4D4F),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!custom) return tile;
    return FocusableActionDetector(
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          widget.onTap();
          return null;
        }),
      },
      child: tile,
    );
  }
}

/// Hosts a Settings section root widget while keeping its [State] mounted
/// (offstaged when covered) whenever 3rd/4th-level sub-pages are pushed on top.
/// Guarantees zero text overlap via opaque slide surfaces and zero premature
/// controller/notifier disposal during multi-level navigation.
class _SettingsSubRouteStack extends StatefulWidget {
  const _SettingsSubRouteStack({
    super.key,
    required this.root,
    required this.subPages,
    required this.forward,
    required this.surfaceColor,
    required this.subPageBuilder,
    this.onSwipeBack,
  });

  final Widget root;
  final List<_SettingsSubRoute> subPages;
  final bool forward;
  final Color surfaceColor;
  final Widget Function(BuildContext context, _SettingsSubRoute page)
      subPageBuilder;
  final VoidCallback? onSwipeBack;

  @override
  State<_SettingsSubRouteStack> createState() => _SettingsSubRouteStackState();
}

class _SettingsSubRouteStackState extends State<_SettingsSubRouteStack>
    with TickerProviderStateMixin {
  late final AnimationController _coverCtrl;
  late final AnimationController _innerCtrl;
  _SettingsSubRoute? _displayedSub;
  _SettingsSubRoute? _exitingInnerSub;
  bool _innerForward = true;
  bool _hadSubs = false;
  bool _draggingCover = false;
  bool _draggingInner = false;
  bool _skipNextInnerAnim = false;
  double _dragWidth = 390.0;

  @override
  void initState() {
    super.initState();
    _coverCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addStatusListener(_onCoverStatus);
    _innerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: 1.0,
    )..addStatusListener(_onInnerStatus);
    if (widget.subPages.isNotEmpty) {
      _coverCtrl.value = 1.0;
      _displayedSub = widget.subPages.last;
      _hadSubs = true;
    }
  }

  void _onCoverStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed && widget.subPages.isEmpty) {
      setState(() => _displayedSub = null);
    } else if (status == AnimationStatus.completed) {
      setState(() {});
    }
  }

  void _onInnerStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      if (_exitingInnerSub != null) {
        setState(() {
          _exitingInnerSub = null;
          _innerCtrl.value = 1.0;
        });
      } else {
        setState(() {});
      }
    }
  }

  @override
  void didUpdateWidget(covariant _SettingsSubRouteStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSubs = oldWidget.subPages;
    final newSubs = widget.subPages;
    final hasSubs = newSubs.isNotEmpty;
    if (hasSubs) {
      _displayedSub = newSubs.last;
    }
    if (!_hadSubs && hasSubs) {
      _exitingInnerSub = null;
      _innerCtrl.value = 1.0;
      _coverCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    } else if (_hadSubs && !hasSubs) {
      _exitingInnerSub = null;
      _innerCtrl.value = 1.0;
      if (_coverCtrl.value > 0.001) {
        _coverCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
      } else {
        _displayedSub = null;
      }
    } else if (_hadSubs &&
        hasSubs &&
        oldSubs.isNotEmpty &&
        oldSubs.last.id != newSubs.last.id) {
      if (_skipNextInnerAnim) {
        _skipNextInnerAnim = false;
        _exitingInnerSub = null;
        _innerCtrl.value = 1.0;
      } else {
        _innerForward = widget.forward;
        if (widget.forward) {
          _exitingInnerSub = null;
          _innerCtrl.forward(from: 0.0);
        } else {
          _exitingInnerSub = oldSubs.last;
          _innerCtrl.forward(from: 0.0);
        }
      }
    }
    _hadSubs = hasSubs;
  }

  @override
  void dispose() {
    _coverCtrl.removeStatusListener(_onCoverStatus);
    _innerCtrl.removeStatusListener(_onInnerStatus);
    _coverCtrl.dispose();
    _innerCtrl.dispose();
    super.dispose();
  }

  void _onCoverDragStart(DragStartDetails details) {
    _coverCtrl.stop();
    setState(() => _draggingCover = true);
  }

  void _onCoverDragUpdate(DragUpdateDetails details) {
    if (!_draggingCover) return;
    final next =
        (_coverCtrl.value - details.delta.dx / _dragWidth).clamp(0.0, 1.0);
    _coverCtrl.value = next;
  }

  Future<void> _onCoverDragEnd(DragEndDetails details) async {
    if (!_draggingCover) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    final progress = (1.0 - _coverCtrl.value).clamp(0.0, 1.0);
    final shouldPop = progress >= 0.28 || (progress > 0.05 && vx >= 360);
    setState(() => _draggingCover = false);

    if (shouldPop) {
      widget.onSwipeBack?.call();
    } else {
      final backMs = (progress * 220).round().clamp(120, 220);
      await _coverCtrl.animateTo(
        1.0,
        duration: Duration(milliseconds: backMs),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _onCoverDragCancel() async {
    if (!_draggingCover) return;
    setState(() => _draggingCover = false);
    await _coverCtrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  void _onInnerDragStart(DragStartDetails details) {
    _innerCtrl.stop();
    _exitingInnerSub = null;
    _innerForward = true;
    setState(() {
      _draggingInner = true;
      _innerCtrl.value = 1.0;
    });
  }

  void _onInnerDragUpdate(DragUpdateDetails details) {
    if (!_draggingInner) return;
    final next =
        (_innerCtrl.value - details.delta.dx / _dragWidth).clamp(0.0, 1.0);
    _innerCtrl.value = next;
  }

  Future<void> _onInnerDragEnd(DragEndDetails details) async {
    if (!_draggingInner) return;
    final vx = details.velocity.pixelsPerSecond.dx;
    final progress = (1.0 - _innerCtrl.value).clamp(0.0, 1.0);
    final shouldPop = progress >= 0.28 || (progress > 0.05 && vx >= 360);
    setState(() => _draggingInner = false);

    if (shouldPop) {
      final remainingMs = ((1.0 - progress) * 220).round().clamp(90, 220);
      await _innerCtrl.animateTo(
        0.0,
        duration: Duration(milliseconds: remainingMs),
        curve: Curves.easeOutCubic,
      );
      if (!mounted) return;
      _skipNextInnerAnim = true;
      _innerCtrl.value = 1.0;
      widget.onSwipeBack?.call();
    } else {
      final backMs = (progress * 220).round().clamp(110, 220);
      await _innerCtrl.animateTo(
        1.0,
        duration: Duration(milliseconds: backMs),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _onInnerDragCancel() async {
    if (!_draggingInner) return;
    setState(() => _draggingInner = false);
    await _innerCtrl.animateTo(
      1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildInnerStack(BuildContext context, bool isDark) {
    final subs = widget.subPages;
    if (subs.isEmpty) {
      final closing = _displayedSub;
      if (closing == null) return const SizedBox.shrink();
      return KeyedSubtree(
        key: ValueKey(closing.id),
        child: widget.subPageBuilder(context, closing),
      );
    }

    final animValue = Curves.easeOutCubic.transform(_innerCtrl.value);
    final isInnerAnimating =
        _draggingInner || _innerCtrl.isAnimating || _exitingInnerSub != null;
    final topIndex = subs.length - 1;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep EVERY pushed sub-page mounted (offstaged when covered) so deep
        // 3rd/4th-level choice & form pages can safely invoke callbacks on
        // their parent sub-page's State without deactivated-context errors!
        for (var i = 0; i < subs.length; i++)
          _buildMountedSubLayer(
            context: context,
            sub: subs[i],
            index: i,
            topIndex: topIndex,
            isDark: isDark,
            animValue: animValue,
            isInnerAnimating: isInnerAnimating,
          ),
        if (_exitingInnerSub != null)
          FractionalTranslation(
            translation: Offset(animValue, 0),
            child: SkinSurface(
              decoration: AppTokens.of(context).page(
                widget.surfaceColor,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (isDark ? 0.36 : 0.10) * (1.0 - animValue),
                    ),
                    blurRadius: 16,
                    offset: const Offset(-4, 0),
                  ),
                ],
              ),
              child: KeyedSubtree(
                key: ValueKey(_exitingInnerSub!.id),
                child: widget.subPageBuilder(context, _exitingInnerSub!),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMountedSubLayer({
    required BuildContext context,
    required _SettingsSubRoute sub,
    required int index,
    required int topIndex,
    required bool isDark,
    required double animValue,
    required bool isInnerAnimating,
  }) {
    final isTop = index == topIndex;
    final isUnderlying = index == topIndex - 1 &&
        isInnerAnimating &&
        (_draggingInner || (_innerForward && _exitingInnerSub == null));
    final offstage = !isTop && !isUnderlying;

    var dx = 0.0;
    var ignoring = false;
    var shadowAlpha = 0.0;

    if (isUnderlying) {
      final t = _draggingInner ? _innerCtrl.value : animValue;
      dx = -0.08 * t;
      ignoring = true;
    } else if (isTop &&
        (_draggingInner ||
            (_innerForward &&
                _exitingInnerSub == null &&
                _innerCtrl.isAnimating))) {
      final t = _draggingInner ? _innerCtrl.value : animValue;
      dx = 1.0 - t;
      shadowAlpha = (isDark ? 0.36 : 0.10) * t;
    } else if (isTop && _exitingInnerSub != null) {
      final t = 1.0 - animValue;
      dx = -0.08 * t;
      ignoring = true;
    }

    // Keep the exact same element tree shape across idle/push/pop/offstage so
    // Flutter preserves every sub-page's State and scroll position cleanly.
    return Offstage(
      key: ValueKey('sub-slot:${sub.id}'),
      offstage: offstage,
      child: IgnorePointer(
        ignoring: ignoring,
        child: FractionalTranslation(
          translation: Offset(dx, 0),
          child: SkinSurface(
            decoration: AppTokens.of(context).page(
              widget.surfaceColor,
              boxShadow: shadowAlpha > 0.001
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: shadowAlpha),
                        blurRadius: 16,
                        offset: const Offset(-4, 0),
                      ),
                    ]
                  : null,
            ),
            child: KeyedSubtree(
              key: ValueKey(sub.id),
              child: widget.subPageBuilder(context, sub),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeSub =
        widget.subPages.isNotEmpty ? widget.subPages.last : _displayedSub;
    final canDragCover = widget.onSwipeBack != null && widget.subPages.length == 1;
    final canDragInner = widget.onSwipeBack != null && widget.subPages.length >= 2;

    return LayoutBuilder(
      builder: (ctx, box) {
        if (box.maxWidth.isFinite && box.maxWidth > 0) {
          _dragWidth = box.maxWidth;
        }
        return AnimatedBuilder(
          animation: Listenable.merge([_coverCtrl, _innerCtrl]),
          child: widget.root,
          builder: (context, rootChild) {
            final v = _coverCtrl.value;
            final hideRoot = widget.subPages.isNotEmpty &&
                !_draggingCover &&
                _coverCtrl.status == AnimationStatus.completed;
            final parallax = -0.08 * v;
            final dim = v * (isDark ? 0.18 : 0.06);

            return ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: hideRoot,
                    child: IgnorePointer(
                      ignoring: widget.subPages.isNotEmpty,
                      child: FractionalTranslation(
                        translation: Offset(parallax, 0),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            rootChild!,
                            if (dim > 0.002)
                              ColoredBox(
                                color: Colors.black.withValues(alpha: dim),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (activeSub != null)
                    FractionalTranslation(
                      translation: Offset(1.0 - v, 0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragStart: canDragCover
                            ? _onCoverDragStart
                            : (canDragInner ? _onInnerDragStart : null),
                        onHorizontalDragUpdate: canDragCover
                            ? _onCoverDragUpdate
                            : (canDragInner ? _onInnerDragUpdate : null),
                        onHorizontalDragEnd: canDragCover
                            ? _onCoverDragEnd
                            : (canDragInner ? _onInnerDragEnd : null),
                        onHorizontalDragCancel: canDragCover
                            ? _onCoverDragCancel
                            : (canDragInner ? _onInnerDragCancel : null),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: widget.surfaceColor,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: (isDark ? 0.36 : 0.10) * v,
                                ),
                                blurRadius: 16,
                                offset: const Offset(-4, 0),
                              ),
                            ],
                          ),
                          child: _buildInnerStack(context, isDark),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
