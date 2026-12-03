import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Positions a desktop panel without intercepting clicks outside its bounds.
class StudioDraggablePanel extends StatefulWidget {
  const StudioDraggablePanel({
    super.key,
    this.alignment = Alignment.center,
    this.margin = const EdgeInsets.all(24),
    required this.child,
  });

  final Alignment alignment;
  final EdgeInsets margin;
  final Widget child;

  @override
  State<StudioDraggablePanel> createState() => _StudioDraggablePanelState();
}

class _StudioDraggablePanelState extends State<StudioDraggablePanel> {
  final _position = _PanelPosition();

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.margin,
      child: CustomSingleChildLayout(
        delegate: _PanelLayout(_position, widget.alignment),
        child: _PanelDragScope(onMove: _position.move, child: widget.child),
      ),
    );
  }
}

class _PanelPosition extends ValueNotifier<Offset?> {
  _PanelPosition() : super(null);

  Offset start = Offset.zero;
  Offset maxOffset = Offset.zero;

  Offset get current => _fit(value ?? start);

  // Several pointer events can arrive before the relayout they schedule.
  void move(Offset delta) => value = _fit(current + delta);

  Offset _fit(Offset offset) => Offset(
    offset.dx.clamp(0.0, maxOffset.dx),
    offset.dy.clamp(0.0, maxOffset.dy),
  );
}

class _PanelLayout extends SingleChildLayoutDelegate {
  _PanelLayout(this.position, this.alignment) : super(relayout: position);

  final _PanelPosition position;
  final Alignment alignment;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    position.start = alignment.inscribe(childSize, Offset.zero & size).topLeft;
    position.maxOffset = Offset(
      size.width - childSize.width,
      size.height - childSize.height,
    );
    return position.current;
  }

  @override
  bool shouldRelayout(_PanelLayout oldDelegate) =>
      alignment != oldDelegate.alignment;
}

class _PanelDragScope extends InheritedWidget {
  const _PanelDragScope({required this.onMove, required super.child});

  final ValueChanged<Offset> onMove;

  @override
  bool updateShouldNotify(_PanelDragScope oldWidget) =>
      onMove != oldWidget.onMove;
}

/// Use on the title area, leaving buttons and text inputs outside the handle.
class StudioPanelDragHandle extends StatefulWidget {
  const StudioPanelDragHandle({
    super.key,
    this.onNativeDrag,
    this.cursor = SystemMouseCursors.move,
    required this.child,
  });

  final ValueChanged<PointerEvent>? onNativeDrag;
  final MouseCursor cursor;
  final Widget child;

  @override
  State<StudioPanelDragHandle> createState() => _StudioPanelDragHandleState();
}

class _StudioPanelDragHandleState extends State<StudioPanelDragHandle> {
  int? _pointer;

  void _handleDrag(PointerEvent event) {
    if (event is PointerDownEvent && event.buttons == kPrimaryMouseButton) {
      _pointer ??= event.pointer;
    }
    if (_pointer != event.pointer) return;
    if (event is PointerUpEvent || event is PointerCancelEvent) _pointer = null;
    widget.onNativeDrag?.call(event);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onNativeDrag != null) {
      return MouseRegion(
        cursor: widget.cursor,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handleDrag,
          onPointerMove: _handleDrag,
          onPointerUp: _handleDrag,
          onPointerCancel: _handleDrag,
          child: widget.child,
        ),
      );
    }
    final drag = context.dependOnInheritedWidgetOfExactType<_PanelDragScope>();
    if (drag == null) return widget.child;
    return MouseRegion(
      cursor: widget.cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => drag.onMove(details.delta),
        child: widget.child,
      ),
    );
  }
}
