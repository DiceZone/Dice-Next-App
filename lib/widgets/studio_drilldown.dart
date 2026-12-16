import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/app_shell.dart';
import '../theme/app_tokens.dart';
import 'v2_ui.dart';

/// A pushed page in a multi-level drill-down stack.
class StudioSubPage {
  StudioSubPage({
    required this.id,
    required this.title,
    required this.builder,
    this.trailingBuilder,
    this.scrollable = true,
    this.confirmPop,
    this.tag,
  });

  // Each stack entry owns its editor across desktop and mobile shells.
  final _editorKey = GlobalKey();
  Widget buildEditor(BuildContext context) =>
      KeyedSubtree(key: _editorKey, child: builder(context));

  final String id;
  final String title;
  final WidgetBuilder builder;
  final WidgetBuilder? trailingBuilder;
  final bool scrollable;
  final Future<bool> Function(BuildContext context)? confirmPop;
  final String? tag;
}

/// Controller for pushing & popping multi-level drill-down pages inside
/// [StudioDrillDownScaffold] or [StudioSettingsPageShell].
class StudioDrillController extends ChangeNotifier {
  final List<StudioSubPage> _stack = [];
  bool _forward = true;
  int _seq = 0;

  List<StudioSubPage> get stack => List.unmodifiable(_stack);
  bool get isEmpty => _stack.isEmpty;
  bool get isNotEmpty => _stack.isNotEmpty;
  bool get forward => _forward;
  int get depth => _stack.length;
  String? get topTag => _stack.isEmpty ? null : _stack.last.tag;

  void push({
    required String title,
    required WidgetBuilder builder,
    WidgetBuilder? trailingBuilder,
    bool scrollable = true,
    Future<bool> Function(BuildContext context)? confirmPop,
    String? tag,
  }) {
    _forward = true;
    _stack.add(StudioSubPage(
      id: 'sub-${++_seq}',
      title: title,
      builder: builder,
      trailingBuilder: trailingBuilder,
      scrollable: scrollable,
      confirmPop: confirmPop,
      tag: tag,
    ));
    notifyListeners();
  }

  /// Replaces any open top-level editor after honoring dirty-state confirmation,
  /// avoiding duplicate stacked editors when switching items in side-by-side mode.
  Future<bool> replaceRoot(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    WidgetBuilder? trailingBuilder,
    bool scrollable = true,
    Future<bool> Function(BuildContext context)? confirmPop,
    String? tag,
  }) async {
    if (_stack.isNotEmpty) {
      if (tag != null && _stack.length == 1 && _stack.last.tag == tag) {
        return true;
      }
      final ok = await maybeClear(context);
      if (!ok) return false;
    }
    push(
      title: title,
      builder: builder,
      trailingBuilder: trailingBuilder,
      scrollable: scrollable,
      confirmPop: confirmPop,
      tag: tag,
    );
    return true;
  }

  Future<bool> maybePop(BuildContext context) async {
    if (_stack.isEmpty) return false;
    final guard = _stack.last.confirmPop;
    if (guard != null) {
      final allowed = await guard(context);
      if (!allowed) return false;
    }
    return pop();
  }

  Future<bool> maybeClear(BuildContext context) async {
    while (_stack.isNotEmpty) {
      final popped = await maybePop(context);
      if (!popped) return false;
    }
    return true;
  }

  bool pop() {
    if (_stack.isEmpty) return false;
    _forward = false;
    _stack.removeLast();
    notifyListeners();
    return true;
  }

  void clear() {
    if (_stack.isEmpty) return;
    _forward = false;
    _stack.clear();
    notifyListeners();
  }
}

/// Unified QQ-NT / Settings-style centered title header bar with crisp `<`
/// back button and optional trailing action button.
class StudioSubPageBar extends StatelessWidget {
  const StudioSubPageBar({
    super.key,
    required this.title,
    required this.onBack,
    this.trailing,
    this.showBack = true,
    this.centered = true,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool showBack;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          if (showBack && onBack != null) ...[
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
            SizedBox(width: centered ? 48 : 20),
          Expanded(
            child: Text(
              title,
              textAlign: centered ? TextAlign.center : TextAlign.start,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: tokens.foreground,
              ),
            ),
          ),
          if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: trailing!,
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// Multi-level drill-down container for Extension & Data pages:
/// - Level 0: caller's root list/overview (`rootBuilder`)
/// - Level 1..N: QQ-NT grouped-sheet detail & editor sub-pages with centered
///   max-width container, `<` back bar, 1:1 finger swipe-back, and automatic
///   [StudioShellScope] / Android system `PopScope` registration!
class StudioDrillDownScaffold extends StatefulWidget {
  const StudioDrillDownScaffold({
    super.key,
    required this.controller,
    required this.rootBuilder,
    this.detailMaxWidth = 760,
    this.surfaceColor,
    this.fullBleedTop = false,
  });

  final StudioDrillController controller;
  final WidgetBuilder rootBuilder;
  final double detailMaxWidth;
  final Color? surfaceColor;
  final bool fullBleedTop;

  @override
  State<StudioDrillDownScaffold> createState() =>
      _StudioDrillDownScaffoldState();
}

class _StudioDrillDownScaffoldState extends State<StudioDrillDownScaffold> {
  StudioShellScope? _shell;

  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () => mounted && widget.controller.isNotEmpty,
    onBack: () {
      widget.controller.maybePop(context).then((popped) {
        if (popped && mounted) _shell?.notifyBackStateChanged();
      });
    },
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onStackChanged);
  }

  @override
  void didUpdateWidget(covariant StudioDrillDownScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onStackChanged);
      widget.controller.addListener(_onStackChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = StudioShellScope.maybeOf(context);
    if (next != _shell) {
      _shell?.unregisterBackHandler(_backReg);
      _shell = next;
      _shell?.registerBackHandler(_backReg);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStackChanged);
    _shell?.unregisterBackHandler(_backReg);
    super.dispose();
  }

  void _onStackChanged() {
    if (!mounted) return;
    setState(() {});
    _shell?.notifyBackStateChanged();
  }

  Widget _buildSubPageView(
    BuildContext context,
    StudioSubPage page,
    Color canvasBg,
  ) {
    final isMobile = MediaQuery.sizeOf(context).width < 860;
    final topSafe = widget.fullBleedTop && isMobile
        ? MediaQuery.paddingOf(context).top +
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
                ? 30.0
                : 0.0)
        : 0.0;
    final hPad = isMobile ? 16.0 : 28.0;

    return StudioGroupedStyleScope(
      groupedSheet: true,
      child: ColoredBox(
        color: canvasBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (topSafe > 0) SizedBox(height: topSafe),
            StudioSubPageBar(
              title: page.title,
              onBack: () => widget.controller.maybePop(context),
              trailing: page.trailingBuilder?.call(context),
            ),
            Expanded(
              child: page.scrollable
                  ? SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(maxWidth: widget.detailMaxWidth),
                          child: page.builder(context),
                        ),
                      ),
                    )
                  : Center(
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(maxWidth: widget.detailMaxWidth),
                        child: page.builder(context),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final desktop = MediaQuery.sizeOf(context).width >= 860;
    final canvasBg = widget.surfaceColor ??
        (desktop ? Colors.transparent : tokens.canvasGrouped.withValues(alpha: 1));
    final stack = widget.controller.stack;

    final Widget activeChild;
    Widget? underlying;
    if (stack.isEmpty) {
      activeChild = KeyedSubtree(
        key: const ValueKey('drill-root'),
        child: widget.rootBuilder(context),
      );
    } else {
      final top = stack.last;
      activeChild = KeyedSubtree(
        key: ValueKey('drill-${top.id}'),
        child: _buildSubPageView(context, top, canvasBg),
      );
      if (stack.length >= 2) {
        final prev = stack[stack.length - 2];
        underlying = _buildSubPageView(context, prev, canvasBg);
      } else {
        underlying = widget.rootBuilder(context);
      }
    }

    return StudioDirectionalSwitcher(
      forward: widget.controller.forward,
      surfaceColor: canvasBg,
      canSwipeBack: !desktop && stack.isNotEmpty,
      underlyingChild: underlying,
      onSwipeBack: () => widget.controller.maybePop(context),
      child: activeChild,
    );
  }
}

class StudioSettingsAction {
  const StudioSettingsAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.variant = V2ButtonVariant.primary,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final V2ButtonVariant variant;
}

/// Settings-style category metadata for [StudioSettingsPageShell].
class StudioSettingsCategory {
  const StudioSettingsCategory({
    required this.id,
    this.group = '',
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.badgeDot = false,
    this.actions = const [],
  });

  final String id;
  final String group;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final bool badgeDot;
  final List<StudioSettingsAction> actions;
}

/// Authentic QQ-NT / Settings-style two-pane (Desktop) & multi-level grouped
/// sheet (Mobile) shell for settings-heavy modules like `/ai` and `/replies`.
///
/// - Desktop (`width >= 860`): a neutral left sidebar with grouped
///   categories + right centered (`maxWidth: 660`) grouped-sheet pane with
///   full N-level push stack (`StudioDrillController`).
/// - Mobile (`width < 860`): clean QQ-NT grouped menu index (optional top
///   header section + categorized rows with `>`) -> pushes level-1 section ->
///   level-2..N sub-pages with `<` back bar, 1:1 finger swipe-back, and
///   automatic Android system back (`PopScope`)!
class StudioSettingsPageShell extends StatefulWidget {
  static const compactBreakpoint = 760.0;
  static const compactControlHeight = 50.0;
  static const compactControlPadding =
      EdgeInsets.symmetric(horizontal: 16, vertical: 10);

  const StudioSettingsPageShell({
    super.key,
    required this.pageTitle,
    required this.categories,
    required this.activeCategoryId,
    required this.onSelectCategory,
    required this.drillController,
    required this.sectionBuilder,
    this.mobileIndexTopBuilder,
    this.headerTrailing,
    this.onRefresh,
    this.fullBleedTop = true,
    this.hideDesktopSidebar = false,
    this.showListWithEditor = false,
    this.contentWidth = 660,
    this.bodyOwnsScroll = false,
    this.detailOpen = false,
    this.onIndexBack,
    this.startInMobileDetail = false,
  });

  final String pageTitle;
  final List<StudioSettingsCategory> categories;
  final String activeCategoryId;
  final ValueChanged<String> onSelectCategory;
  final StudioDrillController drillController;
  final Widget Function(BuildContext context, String categoryId) sectionBuilder;
  final WidgetBuilder? mobileIndexTopBuilder;
  final Widget? headerTrailing;
  final RefreshCallback? onRefresh;
  final bool fullBleedTop;
  final bool hideDesktopSidebar;
  /// Swap the category column for the current list while editing on wide screens.
  final bool showListWithEditor;
  final double contentWidth;
  /// Data workspaces already own a toolbar, scrolling and refresh behavior.
  final bool bodyOwnsScroll;
  /// A workspace with its own detail header processes back before its index.
  final bool detailOpen;
  final VoidCallback? onIndexBack;
  final bool startInMobileDetail;

  @override
  State<StudioSettingsPageShell> createState() =>
      _StudioSettingsPageShellState();
}

class _StudioSettingsPageShellState extends State<StudioSettingsPageShell> {
  final PageStorageBucket _scrollBucket = PageStorageBucket();
  late bool _mobileInDetail;
  bool _navForward = true;
  bool? _wasDesktop;
  StudioShellScope? _shell;

  late final StudioBackRegistration _backReg = StudioBackRegistration(
    canBack: () =>
        mounted &&
        (widget.drillController.isNotEmpty ||
            (_mobileInDetail && !widget.detailOpen && !widget.startInMobileDetail)),
    onBack: _handleBack,
  );

  @override
  void initState() {
    super.initState();
    _mobileInDetail = widget.startInMobileDetail;
    widget.drillController.addListener(_onDrillChanged);
  }

  @override
  void didUpdateWidget(covariant StudioSettingsPageShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.drillController != widget.drillController) {
      oldWidget.drillController.removeListener(_onDrillChanged);
      widget.drillController.addListener(_onDrillChanged);
    }
    if (widget.startInMobileDetail && !oldWidget.startInMobileDetail) {
      _mobileInDetail = true;
    }
  }

  Future<bool> _confirmLeave() async {
    if (!mounted || widget.drillController.isEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      return true;
    }
    return widget.drillController.maybeClear(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = StudioShellScope.maybeOf(context);
    if (next != _shell) {
      _shell?.leaveGuards?.remove(_confirmLeave);
      _shell?.unregisterBackHandler(_backReg);
      _shell = next;
      _shell?.registerBackHandler(_backReg);
      _shell?.leaveGuards?.add(_confirmLeave);
    }
  }

  @override
  void dispose() {
    widget.drillController.removeListener(_onDrillChanged);
    _shell?.leaveGuards?.remove(_confirmLeave);
    _shell?.unregisterBackHandler(_backReg);
    super.dispose();
  }

  void _onDrillChanged() {
    if (!mounted) return;
    setState(() {
      _navForward = widget.drillController.forward;
    });
    _shell?.notifyBackStateChanged();
  }

  void _openMobileCategory(String id) {
    widget.drillController.clear();
    widget.onSelectCategory(id);
    setState(() {
      _navForward = true;
      _mobileInDetail = true;
    });
    _shell?.notifyBackStateChanged();
  }

  Future<void> _handleBack() async {
    if (widget.drillController.isNotEmpty) {
      final popped = await widget.drillController.maybePop(context);
      if (popped && mounted) {
        setState(() => _navForward = false);
        _shell?.notifyBackStateChanged();
      }
      return;
    }
    if (_mobileInDetail && !widget.startInMobileDetail) {
      setState(() {
        _navForward = false;
        _mobileInDetail = false;
      });
      _shell?.notifyBackStateChanged();
      return;
    }
    _shell?.goBack();
  }

  StudioSettingsCategory get _activeCategory => widget.categories.firstWhere(
        (c) => c.id == widget.activeCategoryId,
        orElse: () => widget.categories.first,
      );

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final desktop = MediaQuery.sizeOf(context).width >= 860;
    if (_wasDesktop == true && !desktop) {
      // Preserve active category & draft when shrinking across the 860dp boundary.
      _mobileInDetail = true;
    }
    if (desktop) _mobileInDetail = false;
    _wasDesktop = desktop;
    final canvasBg = desktop
        ? Colors.transparent
        : tokens.canvasGrouped.withValues(alpha: 1);
    final sidebarBg = tokens.rail;
    final iconInk = tokens.foreground.withValues(alpha: 0.82);

    Widget actionButton(StudioSettingsAction action, {bool compact = false}) =>
        V2Button(
          variant: action.variant,
          size: compact ? V2ButtonSize.icon : V2ButtonSize.md,
          icon: action.icon,
          label: compact ? null : action.label,
          tooltip: compact ? action.label : null,
          onPressed: action.onPressed,
        );

    // Group categories in insertion order
    final groupOrder = <String>[];
    final grouped = <String, List<StudioSettingsCategory>>{};
    for (final c in widget.categories) {
      if (!grouped.containsKey(c.group)) {
        groupOrder.add(c.group);
        grouped[c.group] = [];
      }
      grouped[c.group]!.add(c);
    }

    return PageStorage(
      bucket: _scrollBucket,
      child: StudioGroupedStyleScope(
        groupedSheet: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = !desktop;
            final stack = widget.drillController.stack;

            Widget buildSectionScroll(
              Widget child,
              EdgeInsets padding, {
              Key? storageKey,
            }) {
              final onRefresh = widget.onRefresh;
              final scrollView = SingleChildScrollView(
                key: storageKey,
                primary: false,
                physics: onRefresh == null
                    ? null
                    : const AlwaysScrollableScrollPhysics(),
                padding: padding,
                child: child,
              );
              if (onRefresh == null) return scrollView;
              return RefreshIndicator(
                color: tokens.primary,
                onRefresh: onRefresh,
                child: scrollView,
              );
            }

          if (isNarrow) {
            final topSafe = widget.fullBleedTop
                ? MediaQuery.paddingOf(context).top +
                    (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
                        ? 30.0
                        : 0.0)
                : 0.0;

            Widget buildIndex() {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (topSafe > 0) SizedBox(height: topSafe),
                  StudioSubPageBar(
                    title: widget.pageTitle,
                    onBack: widget.onIndexBack ?? () => _shell?.goBack(),
                    trailing: widget.headerTrailing,
                  ),
                  Expanded(
                    child: buildSectionScroll(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.mobileIndexTopBuilder != null) ...[
                            widget.mobileIndexTopBuilder!(context),
                            const SizedBox(height: 16),
                          ],
                          for (var gi = 0; gi < groupOrder.length; gi++) ...[
                            if (gi > 0) const SizedBox(height: 16),
                            StudioGroupedSection(
                              title: groupOrder[gi],
                              children: [
                                for (final item in grouped[groupOrder[gi]]!)
                                  StudioGroupedRow(
                                    key: ValueKey('settings-category-${item.id}'),
                                    leading: Icon(
                                      item.icon,
                                      size: 19,
                                      color: iconInk,
                                    ),
                                    title: item.title,
                                    subtitle: item.subtitle,
                                    value: item.value,
                                    showChevron: true,
                                    onTap: () => _openMobileCategory(item.id),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                      const EdgeInsets.fromLTRB(16, 6, 16, 36),
                      storageKey:
                          const PageStorageKey<String>('settings-shell-index'),
                    ),
                  ),
                ],
              );
            }

            Widget buildSectionRoot(StudioSettingsCategory category) {
              final section = widget.sectionBuilder(context, category.id);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (topSafe > 0) SizedBox(height: topSafe),
                  if (!widget.detailOpen) StudioSubPageBar(
                    title: category.title,
                    onBack: _handleBack,
                  ),
                  Expanded(
                    child: widget.bodyOwnsScroll ? section : buildSectionScroll(
                      category.actions.isEmpty
                          ? section
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                StudioGroupedSection(
                                  children: [
                                    for (final action in category.actions)
                                      StudioGroupedRow(
                                        title: action.label,
                                        minHeight:
                                            StudioSettingsPageShell.compactControlHeight,
                                        padding:
                                            StudioSettingsPageShell.compactControlPadding,
                                        leading: Icon(
                                          action.icon,
                                          size: 19,
                                          color: action.onPressed == null
                                              ? tokens.mutedForeground
                                              : iconInk,
                                        ),
                                        titleColor: action.onPressed == null
                                            ? tokens.mutedForeground
                                            : null,
                                        showChevron: true,
                                        onTap: action.onPressed,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                section,
                              ],
                            ),
                      const EdgeInsets.fromLTRB(16, 6, 16, 36),
                      storageKey: PageStorageKey<String>(
                        'settings-shell-cat:${category.id}',
                      ),
                    ),
                  ),
                ],
              );
            }

            Widget buildSub(StudioSubPage sub) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (topSafe > 0) SizedBox(height: topSafe),
                  StudioSubPageBar(
                    title: sub.title,
                    onBack: _handleBack,
                    trailing: sub.trailingBuilder?.call(context),
                  ),
                  Expanded(
                    child: sub.scrollable
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
                            child: sub.buildEditor(context),
                          )
                        : sub.buildEditor(context),
                  ),
                ],
              );
            }

            final Widget activeChild;
            Widget? underlying;
            if (!_mobileInDetail) {
              activeChild = KeyedSubtree(
                key: const ValueKey('settings-shell-index'),
                child: buildIndex(),
              );
            } else if (stack.isEmpty) {
              final cat = _activeCategory;
              activeChild = KeyedSubtree(
                key: ValueKey('settings-shell-cat:${cat.id}'),
                child: buildSectionRoot(cat),
              );
              underlying = buildIndex();
            } else {
              final top = stack.last;
              activeChild = KeyedSubtree(
                key: ValueKey('settings-shell-sub:${top.id}'),
                child: buildSub(top),
              );
              if (stack.length >= 2) {
                underlying = buildSub(stack[stack.length - 2]);
              } else {
                underlying = buildSectionRoot(_activeCategory);
              }
            }

            return ColoredBox(
              color: canvasBg,
              child: StudioDirectionalSwitcher(
                forward: _navForward,
                surfaceColor: canvasBg,
                canSwipeBack: !widget.detailOpen && (_mobileInDetail || stack.isNotEmpty),
                underlyingChild: underlying,
                onSwipeBack: _handleBack,
                child: activeChild,
              ),
            );
          }

          // Desktop Two-Pane Settings Layout (100% consistent with SettingsPage!)
          final activeCat = _activeCategory;
          final beside = widget.showListWithEditor && stack.isNotEmpty &&
              constraints.maxWidth >= 860;
          final currentTitle =
              stack.isNotEmpty ? stack.last.title : activeCat.title;
          final currentTrailing = stack.isNotEmpty
              ? stack.last.trailingBuilder?.call(context)
              : widget.headerTrailing;

          Widget buildDesktopPane(
            Widget body, {
            bool scrollable = true,
            bool sectionRoot = false,
          }) {
            if (sectionRoot && widget.bodyOwnsScroll) return body;
            final content = Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: widget.contentWidth),
                child: body,
              ),
            );
            if (!scrollable) {
              return content;
            }
            final inset = constraints.maxWidth < 760 ? 16.0 : 24.0;
            final padding = EdgeInsets.fromLTRB(inset, 18, inset, 32);
            if (sectionRoot) {
              return buildSectionScroll(
                content,
                padding,
                storageKey: PageStorageKey<String>(
                  'settings-shell-cat:${activeCat.id}',
                ),
              );
            }
            return SingleChildScrollView(
              padding: padding,
              child: content,
            );
          }

          final Widget rightChild = stack.isEmpty
              ? KeyedSubtree(
                  key: ValueKey('desk-cat:${activeCat.id}'),
                  child: buildDesktopPane(
                    widget.sectionBuilder(context, activeCat.id),
                    sectionRoot: true,
                  ),
                )
              : KeyedSubtree(
                  key: ValueKey('desk-sub:${stack.last.id}'),
                  child: buildDesktopPane(
                    stack.last.buildEditor(context),
                    scrollable: stack.last.scrollable,
                  ),
                );

          return ColoredBox(
            color: canvasBg,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (beside)
                  Container(
                    key: const ValueKey('settings-editor-list'),
                    width: (constraints.maxWidth * .38).clamp(320.0, 440.0),
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: tokens.hairline)),
                    ),
                    child: buildDesktopPane(
                      widget.sectionBuilder(context, activeCat.id),
                      sectionRoot: true,
                    ),
                  )
                else if (!widget.hideDesktopSidebar)
                // Left neutral category rail
                Container(
                  width: constraints.maxWidth < 760 ? 184 : 214,
                  decoration: BoxDecoration(
                    color: sidebarBg,
                    border: Border(
                      right: BorderSide(
                        color: isDark
                            ? const Color(0xFF22252F)
                            : const Color(0xFFE6E8EC),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 18, 16, 10),
                        child: Text(
                          widget.pageTitle,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: tokens.foreground,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final group in groupOrder) ...[
                                if (group.isNotEmpty)
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(10, 12, 10, 5),
                                    child: Text(
                                      group,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: tokens.mutedForeground,
                                      ),
                                    ),
                                  ),
                                for (final item in grouped[group]!)
                                  _DesktopCategoryItem(
                                    key: ValueKey('settings-category-${item.id}'),
                                    icon: item.icon,
                                    label: item.title,
                                    selected:
                                        item.id == widget.activeCategoryId,
                                    badgeText: item.value,
                                    onTap: () async {
                                      if (!await widget.drillController.maybeClear(context)) {
                                        return;
                                      }
                                      if (!mounted) return;
                                      widget.onSelectCategory(item.id);
                                    },
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Right N-level grouped-sheet content area
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!widget.bodyOwnsScroll || stack.isNotEmpty)
                      LayoutBuilder(
                        builder: (headerCtx, headerBox) {
                          final compactActions = headerBox.maxWidth < 540 &&
                              activeCat.actions.length >= 2;
                          return Container(
                            height: 54,
                            padding: EdgeInsets.fromLTRB(
                              stack.isNotEmpty ? 12 : 24,
                              0,
                              16,
                              0,
                            ),
                            decoration: BoxDecoration(
                              color: canvasBg,
                              border: Border(
                                bottom: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF22252F)
                                      : const Color(0xFFE6E8EC),
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                if (stack.isNotEmpty) ...[
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: _handleBack,
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        LucideIcons.chevronLeft,
                                        size: 19,
                                        color: tokens.foreground,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: Text(
                                    currentTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.foreground,
                                    ),
                                  ),
                                ),
                                if (stack.isEmpty)
                                  for (final action in activeCat.actions) ...[
                                    const SizedBox(width: 8),
                                    actionButton(
                                      action,
                                      compact: compactActions,
                                    ),
                                  ],
                                ?currentTrailing,
                              ],
                            ),
                          );
                        },
                      ),
                      Expanded(
                        child: StudioDirectionalSwitcher(
                          forward: _navForward,
                          surfaceColor: canvasBg,
                          child: rightChild,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
    );
  }
}

class _DesktopCategoryItem extends StatefulWidget {
  const _DesktopCategoryItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    this.badgeText,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final String? badgeText;
  final VoidCallback onTap;

  @override
  State<_DesktopCategoryItem> createState() => _DesktopCategoryItemState();
}

class _DesktopCategoryItemState extends State<_DesktopCategoryItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final bg = widget.selected
        ? tokens.accent
        : (_hovered ? tokens.surfaceHover : tokens.card.withValues(alpha: 0));
    final fg = widget.selected ? tokens.primary : tokens.foreground;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 36,
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(tokens.r(8)),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 16,
                color: widget.selected
                    ? tokens.primary
                    : tokens.foreground.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
              if (widget.badgeText != null && widget.badgeText!.isNotEmpty) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 78),
                  child: Text(
                    widget.badgeText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: widget.selected
                          ? tokens.primary
                          : tokens.mutedForeground,
                    ),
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

/// Grow editors into the available workspace: side-by-side edit & live preview
/// on wide screens, and either stacked result or a dedicated mobile preview view
/// (keeping the editor mounted so drafts are never lost!) on compact screens.
class StudioEditorPreview extends StatelessWidget {
  const StudioEditorPreview({
    super.key,
    required this.editor,
    required this.preview,
    this.compactPreview,
    this.minWidth = 700,
    this.separatePreviewOnCompact = false,
    this.previewTitle = 'Preview',
  });

  final Widget editor;
  final Widget preview;
  final Widget? compactPreview;
  final double minWidth;
  final bool separatePreviewOnCompact;
  final String previewTitle;

  void _openPreviewSheet(BuildContext context) {
    final tokens = AppTokens.of(context);
    final canvasBg = tokens.canvasGrouped.withValues(alpha: 1);
    final topSafe = MediaQuery.paddingOf(context).top;
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: previewTitle,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogCtx, _, _) {
        return Material(
          color: canvasBg,
          child: StudioGroupedStyleScope(
            groupedSheet: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (topSafe > 0) SizedBox(height: topSafe),
                StudioSubPageBar(
                  title: previewTitle,
                  onBack: () => Navigator.of(dialogCtx).pop(),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                    child: preview,
                  ),
                ),
              ],
            ),
          ),
        );
      },
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1.0, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < minWidth) {
          if (separatePreviewOnCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                editor,
                const SizedBox(height: 14),
                StudioGroupedSection(
                  children: [
                    StudioGroupedRow(
                      key: const ValueKey('editor-open-preview'),
                      leading: Icon(
                        LucideIcons.eye,
                        size: 18,
                        color: tokens.primary,
                      ),
                      title: previewTitle,
                      titleColor: tokens.primary,
                      showChevron: true,
                      onTap: () => _openPreviewSheet(context),
                    ),
                  ],
                ),
              ],
            );
          }
          final inlinePreview = compactPreview;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              editor,
              if (inlinePreview != null) ...[
                const SizedBox(height: 16),
                inlinePreview,
              ],
            ],
          );
        }
        return Row(
          key: const ValueKey('editor-preview-split'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: editor),
            const SizedBox(width: 20),
            Expanded(flex: 5, child: preview),
          ],
        );
      },
    );
  }
}
