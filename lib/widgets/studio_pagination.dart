import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import 'v2_ui.dart';

/// Page sizes offered by [StudioPaginationBar].
const studioPageSizes = [10, 20, 50, 100];

/// Phones load the next page when the list nears its end instead of showing
/// page controls (DESIGN_GUIDELINES §6 分页).
bool get studioInfiniteScroll =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

int studioPageCount(int itemCount, int pageSize) =>
    itemCount <= 0 ? 1 : (itemCount - 1) ~/ pageSize + 1;

/// Previous / page input / next and the page size. Typing a page number and
/// pressing Enter (or leaving the field) jumps there.
class StudioPaginationBar extends StatefulWidget {
  const StudioPaginationBar({
    super.key,
    required this.page,
    required this.pageCount,
    required this.onPageChanged,
    required this.pageSize,
    required this.onPageSizeChanged,
    this.pageSizes = studioPageSizes,
    this.total,
  });

  /// Item count shown after the page size when known.
  final int? total;
  final int page;
  final int pageCount;
  final ValueChanged<int> onPageChanged;
  final int pageSize;
  final ValueChanged<int> onPageSizeChanged;
  final List<int> pageSizes;

  @override
  State<StudioPaginationBar> createState() => _StudioPaginationBarState();
}

class _StudioPaginationBarState extends State<StudioPaginationBar> {
  late final TextEditingController _ctrl =
      TextEditingController(text: '${widget.page}');
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _jump();
    });
  }

  @override
  void didUpdateWidget(covariant StudioPaginationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && _ctrl.text != '${widget.page}') {
      _ctrl.text = '${widget.page}';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _jump() {
    final n = int.tryParse(_ctrl.text.trim());
    if (n == null) {
      _ctrl.text = '${widget.page}';
      return;
    }
    final target = n.clamp(1, widget.pageCount);
    _ctrl.text = '$target';
    if (target != widget.page) widget.onPageChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final label = TextStyle(fontSize: 13, color: tokens.mutedForeground);
    final sizes = {...widget.pageSizes, widget.pageSize}.toList()..sort();
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.sm,
          label: context.tr('app_native.ui.groups_players.previous_page'),
          onPressed: widget.page > 1
              ? () => widget.onPageChanged(widget.page - 1)
              : null,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('app_native.pagination.page_before'), style: label),
            const SizedBox(width: 6),
            SizedBox(
              width: 56,
              child: TextField(
                key: const ValueKey('studio-pagination-input'),
                controller: _ctrl,
                focusNode: _focus,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: studioCompactInputStyle(fontFamily: null),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '${widget.page}',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                ),
                onSubmitted: (_) => _jump(),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              context.tr('app_native.pagination.page_after',
                  {'p0': '${widget.pageCount}'}),
              style: label,
            ),
          ],
        ),
        V2Button(
          variant: V2ButtonVariant.outline,
          size: V2ButtonSize.sm,
          label: context.tr('app_native.ui.groups_players.next_page'),
          onPressed: widget.page < widget.pageCount
              ? () => widget.onPageChanged(widget.page + 1)
              : null,
        ),
        V2Select<int>(
          value: widget.pageSize,
          width: 116,
          tonal: true,
          options: [
            for (final n in sizes)
              V2SelectOption(
                value: n,
                label: context.tr('app_native.pagination.per_page', {'p0': '$n'}),
              ),
          ],
          onChanged: widget.onPageSizeChanged,
        ),
        if (widget.total != null)
          Text(
            context.tr('app_native.pagination.total', {'p0': '${widget.total}'}),
            style: label,
          ),
      ],
    );
  }
}

/// Calls [onLoadMore] when the scrollable below nears its end, or when the
/// loaded items do not fill it yet.
class StudioLoadMore extends StatefulWidget {
  const StudioLoadMore({
    super.key,
    required this.hasMore,
    required this.onLoadMore,
    required this.child,
    this.loading = false,
  });

  final bool hasMore;
  final bool loading;
  final VoidCallback onLoadMore;
  final Widget child;

  @override
  State<StudioLoadMore> createState() => _StudioLoadMoreState();
}

class _StudioLoadMoreState extends State<StudioLoadMore> {
  bool _scheduled = false;

  bool _check(ScrollMetrics m) {
    if (_scheduled || !widget.hasMore || widget.loading ||
        m.axis != Axis.vertical || m.extentAfter >= 480) {
      return false;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted && widget.hasMore && !widget.loading) widget.onLoadMore();
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => n.depth == 0 && _check(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => n.depth == 0 && _check(n.metrics),
        child: widget.child,
      ),
    );
  }
}

/// Spinner row at the end of an infinitely scrolling list. After each
/// build it asks for the next page when it sits near the visible area, so a
/// first page too short to scroll still continues.
class StudioLoadMoreIndicator extends StatefulWidget {
  const StudioLoadMoreIndicator({
    super.key,
    required this.onLoadMore,
    this.loading = false,
  });

  final VoidCallback onLoadMore;
  final bool loading;

  @override
  State<StudioLoadMoreIndicator> createState() =>
      _StudioLoadMoreIndicatorState();
}

class _StudioLoadMoreIndicatorState extends State<StudioLoadMoreIndicator> {
  void _checkAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.loading) return;
      final position = Scrollable.maybeOf(context)?.position;
      if (position == null ||
          !position.hasContentDimensions ||
          position.extentAfter < 480) {
        widget.onLoadMore();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _checkAfterFrame();
  }

  @override
  void didUpdateWidget(covariant StudioLoadMoreIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.loading) _checkAfterFrame();
  }

  // Spins only while a page is on its way; otherwise holds the space.
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: widget.loading
                ? CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTokens.of(context).primary,
                  )
                : null,
          ),
        ),
      );
}
