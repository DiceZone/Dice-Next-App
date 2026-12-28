import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin_theme.dart';
import '../l10n/app_localizations.dart';
import '../layout/app_shell.dart';
import '../theme/app_tokens.dart';
import 'studio_drilldown.dart';
import 'v2_ui.dart';

/// Implemented by the body of a [showStudioFormSheet] form.
///
/// [submit] does the whole save (request, toast on failure) and returns
/// true when the form may close. Call [formChanged] whenever [canSubmit]
/// may have changed so the save control updates.
mixin StudioFormBodyState<W extends StatefulWidget> on State<W> {
  bool get canSubmit => true;

  Future<bool> submit();

  @protected
  void formChanged() => _StudioFormScope.maybeOf(context)?.refresh();
}

/// Opens an add/edit form the way the spec asks for:
/// wide screens get a right-hand split panel next to the page (as in
/// 添加连接), narrow screens get a sub-page whose top-right icon saves.
///
/// Resolves to true once [StudioFormBodyState.submit] succeeded.
Future<bool> showStudioFormSheet(
  BuildContext context, {
  required String title,
  IconData? icon,
  required Widget Function(GlobalKey<StudioFormBodyState> formKey) body,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final host = StudioSidePanelHost.maybeOf(context);
  if (host != null && host.wide) {
    return await host.open(
          // Choice rows push their option lists inside the panel, as the
          // adapters inspector does.
          (close) => HeroControllerScope.none(
            child: Navigator(
              onDidRemovePage: (_) {},
              pages: [
                MaterialPage<void>(
                  child: _StudioFormChrome(
                    title: title,
                    icon: icon,
                    body: body,
                    onClose: close,
                    sidePanel: true,
                  ),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }
  final saved = await pushStudioSubPage<bool>(
    context,
    (ctx) => _StudioFormChrome(
      title: title,
      icon: icon,
      body: body,
      onClose: (saved) => Navigator.of(ctx).pop(saved),
      sidePanel: false,
    ),
  );
  return saved ?? false;
}

/// Slides a sub-page in over the page and the bottom navigation.
Future<T?> pushStudioSubPage<T>(BuildContext context, WidgetBuilder builder) =>
    _shellNavigator(context).push<T>(
      PageRouteBuilder<T>(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 230),
        pageBuilder: (ctx, _, _) => builder(ctx),
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero)
              .chain(CurveTween(curve: Curves.easeOutCubic))
              .animate(animation),
          child: child,
        ),
      ),
    );

/// The outermost navigator still inside the app shell: the form covers the
/// bottom navigation (§5) but leaves the window caption bar, whose native
/// drag area would otherwise swallow taps on the form's own bar.
NavigatorState _shellNavigator(BuildContext context) {
  var nav = Navigator.of(context);
  while (true) {
    // Not Navigator.maybeOf: given a navigator's own context it returns
    // that navigator again.
    final parent = nav.context.findAncestorStateOfType<NavigatorState>();
    if (parent == null ||
        parent.context.getInheritedWidgetOfExactType<StudioShellScope>() ==
            null) {
      return nav;
    }
    nav = parent;
  }
}

class _StudioFormScope extends InheritedWidget {
  const _StudioFormScope({required this.refresh, required super.child});

  final VoidCallback refresh;

  static _StudioFormScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_StudioFormScope>();

  @override
  bool updateShouldNotify(_StudioFormScope oldWidget) => false;
}

class _StudioFormChrome extends StatefulWidget {
  const _StudioFormChrome({
    required this.title,
    required this.icon,
    required this.body,
    required this.onClose,
    required this.sidePanel,
  });

  final String title;
  final IconData? icon;
  final Widget Function(GlobalKey<StudioFormBodyState> formKey) body;
  final void Function(bool saved) onClose;
  final bool sidePanel;

  @override
  State<_StudioFormChrome> createState() => _StudioFormChromeState();
}

class _StudioFormChromeState extends State<_StudioFormChrome> {
  final GlobalKey<StudioFormBodyState> _formKey =
      GlobalKey<StudioFormBodyState>();
  bool _saving = false;

  bool get _canSave =>
      !_saving && (_formKey.currentState?.canSubmit ?? false);

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final form = _formKey.currentState;
    if (form == null || !_canSave) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    var ok = false;
    try {
      ok = await form.submit();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (ok && mounted) widget.onClose(true);
  }

  @override
  void initState() {
    super.initState();
    // canSubmit is read from the body, which only exists after first build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final body = _StudioFormScope(
      refresh: _refresh,
      child: StudioGroupedStyleScope(
        groupedSheet: true,
        child: widget.body(_formKey),
      ),
    );

    if (widget.sidePanel) {
      return StudioInspectorPanel(
        width: StudioSidePanelHost.panelWidth,
        title: widget.title,
        leading: widget.icon == null
            ? null
            : Icon(widget.icon, size: 16, color: tokens.primary),
        onClose: () => widget.onClose(false),
        footer: Row(
          children: [
            Expanded(
              child: V2Button(
                variant: V2ButtonVariant.outline,
                fullWidth: true,
                label: context.tr('common.cancel'),
                onPressed: _saving ? null : () => widget.onClose(false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: V2Button(
                fullWidth: true,
                label: context.tr('common.save'),
                onPressed: _canSave ? _save : null,
              ),
            ),
          ],
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: body,
        ),
      );
    }

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: tokens.canvasGrouped,
        body: SafeArea(
          child: StudioSurface(
            onCanvas: true,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioSubPageBar(
                      title: widget.title,
                      onBack: () => Navigator.of(context).maybePop(false),
                      trailing: _saving
                          ? _savingIndicator(tokens)
                          : StudioBarIconButton(
                              icon: LucideIcons.check,
                              tooltip: context.tr('common.save'),
                              color: tokens.primary,
                              onPressed: _canSave ? _save : null,
                            ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        child: body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hosts the right-hand split panel for [showStudioFormSheet] beside the
/// page area of the desktop shell. The page keeps its layout and narrows
/// while the panel is open, as the adapters inspector does.
class StudioSidePanelHost extends StatefulWidget {
  const StudioSidePanelHost({super.key, required this.child});

  final Widget child;

  static const double panelWidth = 420;

  /// Below this page width the form opens as a sub-page instead.
  static const double minWidth = 860;

  static StudioSidePanelHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<StudioSidePanelHostState>();

  @override
  State<StudioSidePanelHost> createState() => StudioSidePanelHostState();
}

class StudioSidePanelHostState extends State<StudioSidePanelHost> {
  Widget Function(void Function(bool saved) close)? _builder;
  Completer<bool?>? _pending;
  int _serial = 0;
  double _width = 0;

  bool get wide => _width >= StudioSidePanelHost.minWidth;

  bool get isOpen => _builder != null;

  Future<bool?> open(
    Widget Function(void Function(bool saved) close) builder,
  ) {
    _pending?.complete(null);
    final completer = Completer<bool?>();
    final serial = ++_serial;
    setState(() {
      _pending = completer;
      _builder = (close) => KeyedSubtree(
            key: ValueKey('studio-side-panel:$serial'),
            child: builder(close),
          );
    });
    return completer.future;
  }

  /// Closes the panel, e.g. when the shell navigates to another page.
  void close([bool saved = false]) {
    if (_builder == null) return;
    final pending = _pending;
    setState(() {
      _builder = null;
      _pending = null;
    });
    if (pending != null && !pending.isCompleted) pending.complete(saved);
  }

  @override
  void dispose() {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        final builder = _builder;
        final show = builder != null && wide;
        if (builder != null && !wide) {
          // Too narrow for a split panel now: drop the draft rather than
          // keep an invisible form waiting.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !wide) close();
          });
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: widget.child),
            StudioAnimatedSidePanel(
              visible: show,
              width: StudioSidePanelHost.panelWidth,
              child: show ? builder(close) : null,
            ),
          ],
        );
      },
    );
  }
}

/// Save state for a form whose page bar is drawn by someone else (settings
/// sub-pages): put [StudioFormBodyScope] around the body and
/// [StudioFormSaveIcon] in the bar.
class StudioFormController extends ChangeNotifier {
  final GlobalKey<StudioFormBodyState> formKey =
      GlobalKey<StudioFormBodyState>();
  bool _saving = false;

  bool get saving => _saving;

  bool get canSave => !_saving && (formKey.currentState?.canSubmit ?? false);

  void refresh() => notifyListeners();

  /// Runs the body's submit; true when it succeeded.
  Future<bool> save() async {
    final form = formKey.currentState;
    if (form == null || !canSave) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    _saving = true;
    notifyListeners();
    try {
      return await form.submit();
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}

/// Lets a body built with [StudioFormController.formKey] report changes.
class StudioFormBodyScope extends StatefulWidget {
  const StudioFormBodyScope({
    super.key,
    required this.controller,
    required this.child,
  });

  final StudioFormController controller;
  final Widget child;

  @override
  State<StudioFormBodyScope> createState() => _StudioFormBodyScopeState();
}

class _StudioFormBodyScopeState extends State<StudioFormBodyScope> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.refresh();
    });
  }

  @override
  Widget build(BuildContext context) => _StudioFormScope(
        refresh: widget.controller.refresh,
        child: widget.child,
      );
}

/// The text-less save icon for a page bar; a spinner while saving.
class StudioFormSaveIcon extends StatelessWidget {
  const StudioFormSaveIcon({
    super.key,
    required this.controller,
    required this.onSaved,
  });

  final StudioFormController controller;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => controller.saving
          ? _savingIndicator(tokens)
          : StudioBarIconButton(
              icon: LucideIcons.check,
              tooltip: context.tr('common.save'),
              color: tokens.primary,
              onPressed: controller.canSave
                  ? () async {
                      if (await controller.save()) onSaved();
                    }
                  : null,
            ),
    );
  }
}

Widget _savingIndicator(AppTokens tokens) => SizedBox(
      width: 44,
      height: 44,
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: tokens.primary,
          ),
        ),
      ),
    );

/// Forms inside system settings. On desktop the settings window is already
/// a small floating window, so the form opens as a dialog over it (a side
/// split would be cramped, a full cover would look like the phone layout).
/// On mobile it is a settings sub-page whose bar icon saves.
///
/// Resolves to true once [StudioFormBodyState.submit] succeeded.
Future<bool> showStudioSettingsForm(
  BuildContext context, {
  required String title,
  String? saveLabel,
  required Widget Function(GlobalKey<StudioFormBodyState> formKey) body,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final nav = context.getInheritedWidgetOfExactType<StudioSettingsNavScope>();
  if (nav == null || nav.isDesktop) {
    return await showDialog<bool>(
          context: context,
          builder: (_) => _StudioFormDialogShell(
            title: title,
            saveLabel: saveLabel,
            body: body,
          ),
        ) ??
        false;
  }
  final form = StudioFormController();
  final done = Completer<bool>();
  nav.pushPage(
    title: title,
    trailingBuilder: (_) => StudioFormSaveIcon(
      controller: form,
      onSaved: () {
        if (!done.isCompleted) done.complete(true);
        nav.popPage();
      },
    ),
    builder: (_) => _CompleteOnDispose(
      done: done,
      child: StudioFormBodyScope(controller: form, child: body(form.formKey)),
    ),
  );
  return done.future;
}

class _CompleteOnDispose extends StatefulWidget {
  const _CompleteOnDispose({required this.done, required this.child});

  final Completer<bool> done;
  final Widget child;

  @override
  State<_CompleteOnDispose> createState() => _CompleteOnDisposeState();
}

class _CompleteOnDisposeState extends State<_CompleteOnDispose> {
  @override
  void dispose() {
    if (!widget.done.isCompleted) widget.done.complete(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Desktop dialog for [showStudioSettingsForm]. It keeps its own navigator
/// so pickers (choice rows, account lists) open inside the dialog.
class _StudioFormDialogShell extends StatefulWidget {
  const _StudioFormDialogShell({
    required this.title,
    required this.saveLabel,
    required this.body,
  });

  final String title;
  final String? saveLabel;
  final Widget Function(GlobalKey<StudioFormBodyState> formKey) body;

  @override
  State<_StudioFormDialogShell> createState() => _StudioFormDialogShellState();
}

class _StudioFormDialogShellState extends State<_StudioFormDialogShell> {
  final StudioFormController _form = StudioFormController();

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final outer = context;
    final height = (MediaQuery.sizeOf(context).height - 96).clamp(320.0, 600.0);

    final page = Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: tokens.foreground,
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _form,
                builder: (_, _) => V2Button(
                  variant: V2ButtonVariant.ghost,
                  size: V2ButtonSize.icon,
                  icon: LucideIcons.x,
                  tooltip: context.tr('common.close'),
                  onPressed: _form.saving
                      ? null
                      : () => Navigator.of(outer).pop(false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SkinDialogBody(
              child: SingleChildScrollView(
                child: StudioFormBodyScope(
                  controller: _form,
                  child: StudioGroupedStyleScope(
                    groupedSheet: true,
                    child: widget.body(_form.formKey),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: _form,
            builder: (_, _) => Row(
              children: [
                Expanded(
                  child: V2Button(
                    variant: V2ButtonVariant.outline,
                    fullWidth: true,
                    label: context.tr('common.cancel'),
                    onPressed: _form.saving
                        ? null
                        : () => Navigator.of(outer).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: V2Button(
                    fullWidth: true,
                    label: widget.saveLabel ?? context.tr('common.save'),
                    onPressed: _form.canSave
                        ? () async {
                            if (await _form.save() && outer.mounted) {
                              Navigator.of(outer).pop(true);
                            }
                          }
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return StudioDialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 480),
        child: SkinPanel(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: tokens.skinned(
            'dialog',
            BoxDecoration(
              color: tokens.surface,
              borderRadius: BorderRadius.circular(tokens.r(16)),
              border: Border.all(color: tokens.hairline),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.14),
                  blurRadius: 36,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
          ),
          child: HeroControllerScope.none(
            child: Navigator(
              onDidRemovePage: (_) {},
              pages: [MaterialPage<void>(child: Material(
                type: MaterialType.transparency,
                child: page,
              ))],
            ),
          ),
        ),
      ),
    );
  }
}
