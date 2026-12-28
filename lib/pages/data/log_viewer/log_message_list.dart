import 'package:material_ui/material_ui.dart';

/// Rows of a long log, built only where they are visible. Moving to the end
/// does not lay out everything in between.
class LogMessageList extends StatefulWidget {
  const LogMessageList({
    super.key,
    required this.ids,
    required this.itemBuilder,
  });

  /// Message id of each row, in order.
  final List<int> ids;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<LogMessageList> createState() => LogMessageListState();
}

class LogMessageListState extends State<LogMessageList> {
  final _scroll = ScrollController(keepScrollOffset: false);

  /// Rows up to this message grow upwards from the bottom of the view, later
  /// ones downwards. Null while the list simply starts at its first row.
  int? _lastAbove;

  /// Changes when the scroll position has to start over.
  int _epoch = 0;

  @override
  void didUpdateWidget(LogMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lastAbove == null || widget.ids.length >= oldWidget.ids.length) return;
    // What is left may no longer fill the view: start at the top again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _lastAbove == null) return;
      final position = _scroll.position;
      if (position.maxScrollExtent > position.minScrollExtent) return;
      setState(() {
        _lastAbove = null;
        _epoch++;
      });
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void scrollToEnd() {
    if (widget.ids.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final left = position.maxScrollExtent - position.pixels;
      if (left > position.viewportDimension * 3) {
        setState(() {
          _lastAbove = widget.ids.last;
          _epoch++;
        });
      } else {
        _settleAtEnd(4);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The end is an estimate until the last rows are laid out.
  void _settleAtEnd(int rounds) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (rounds == 0 || position.pixels >= position.maxScrollExtent) return;
    position.jumpTo(position.maxScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _settleAtEnd(rounds - 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.ids;
    final last = _lastAbove;
    // Hidden rows leave the list, so look for the last one not after it.
    final above = last == null ? 0 : ids.lastIndexOf(last) + 1;
    final center = last != null && above == 0 ? ids.length : above;
    const bottom = ValueKey('log-messages-below');
    return SelectionArea(
      child: Scrollbar(
        controller: _scroll,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: CustomScrollView(
            key: ValueKey(_epoch),
            controller: _scroll,
            center: bottom,
            anchor: center == 0 ? 0 : 1,
            slivers: [
              if (center > 0)
                SliverList.builder(
                  itemCount: center,
                  itemBuilder: (context, index) =>
                      widget.itemBuilder(context, center - 1 - index),
                ),
              SliverList.builder(
                key: bottom,
                itemCount: ids.length - center,
                itemBuilder: (context, index) =>
                    widget.itemBuilder(context, center + index),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
