// Dragging a task to another place: a row picks it up, and rows and the names of
// lists take it.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/task_moves.dart';
import '../data/tasks_data.dart';
import 'look.dart';

/// True where people have a mouse. A finger must not drag at once, because it
/// scrolls.
bool get dragsAtOnce => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => false,
  TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows => true,
};

/// Lets the person pick up a task: with the mouse at once, with a finger after a
/// long press.
class DraggableTask extends StatefulWidget {
  const DraggableTask({
    super.key,
    required this.task,
    required this.onHeldStill,
    required this.child,
  });

  final Task task;

  /// Called for a long press that didn't move.
  final VoidCallback onHeldStill;
  final Widget child;

  @override
  State<DraggableTask> createState() => _DraggableTaskState();
}

class _DraggableTaskState extends State<DraggableTask> with AutomaticKeepAliveClientMixin {
  /// Scrolls the page while the task is held at its top or bottom.
  EdgeDraggingAutoScroller? _scroller;
  bool _isDragging = false;
  bool _hasMoved = false;

  /// A long page drops the rows out of sight, but not the one that is held.
  @override
  bool get wantKeepAlive => _isDragging;

  void _setDragging(bool isDragging) {
    _isDragging = isDragging;
    _hasMoved = false;
    updateKeepAlive();
  }

  void _start() {
    _setDragging(true);
    final page = Scrollable.maybeOf(context, axis: Axis.vertical);
    if (page != null) _scroller = EdgeDraggingAutoScroller(page, velocityScalar: 30);
  }

  void _update(DragUpdateDetails details) {
    if (details.delta != Offset.zero) _hasMoved = true;
    final around = Rect.fromCenter(center: details.globalPosition, width: 40, height: 80);
    _scroller?.startAutoScrollIfNecessary(around);
  }

  void _end(DraggableDetails details) {
    _scroller?.stopAutoScroll();
    final wasHeldStill = !_hasMoved;
    if (mounted) _setDragging(false);
    // The row is still the faded one. The usual one comes back in the next frame.
    if (wasHeldStill) WidgetsBinding.instance.addPostFrameCallback((_) => _tellHeldStill());
  }

  void _tellHeldStill() {
    if (mounted) widget.onHeldStill();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final feedback = _HeldTask(title: widget.task.title);
    final faded = Opacity(opacity: 0.4, child: widget.child);
    if (dragsAtOnce) {
      return Draggable<Task>(
        data: widget.task,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: feedback,
        childWhenDragging: faded,
        onDragStarted: _start,
        onDragUpdate: _update,
        onDragEnd: _end,
        child: widget.child,
      );
    }
    return LongPressDraggable<Task>(
      data: widget.task,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: feedback,
      childWhenDragging: faded,
      onDragStarted: _start,
      onDragUpdate: _update,
      onDragEnd: _end,
      child: widget.child,
    );
  }
}

/// What the person sees under the finger.
class _HeldTask extends StatelessWidget {
  const _HeldTask({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Material(
    color: context.palette.card,
    elevation: 6,
    borderRadius: BorderRadius.circular(14),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

/// A row that takes a task: above or below itself, or under itself on its right
/// half.
class TaskDropTarget extends StatefulWidget {
  const TaskDropTarget({super.key, required this.data, required this.task, required this.child});

  final TasksData data;
  final Task task;
  final Widget child;

  @override
  State<TaskDropTarget> createState() => _TaskDropTargetState();
}

class _TaskDropTargetState extends State<TaskDropTarget> {
  /// Where the held task would land. Null when it can't be here.
  DropPlace? _dropPlace;

  /// The offset of the details is where the finger is, because the drag is anchored
  /// to it.
  DropPlace _findDropPlace(DragTargetDetails<Task> details) {
    final box = context.findRenderObject()! as RenderBox;
    final finger = box.globalToLocal(details.offset);
    if (finger.dx > box.size.width / 2) return DropPlace.under;
    return finger.dy < box.size.height / 2 ? DropPlace.above : DropPlace.below;
  }

  void _follow(DragTargetDetails<Task> details) {
    final dropPlace = _findDropPlace(details);
    final place = TaskMoves(widget.data).onRow(details.data, widget.task, dropPlace);
    final newDropPlace = place == null ? null : dropPlace;
    if (newDropPlace != _dropPlace) setState(() => _dropPlace = newDropPlace);
  }

  void _drop(DragTargetDetails<Task> details) {
    final dropPlace = _findDropPlace(details);
    final place = TaskMoves(widget.data).onRow(details.data, widget.task, dropPlace);
    setState(() => _dropPlace = null);
    if (place != null) widget.data.moveTask(details.data.id, place);
  }

  @override
  Widget build(BuildContext context) => DragTarget<Task>(
    onMove: _follow,
    onLeave: (_) => setState(() => _dropPlace = null),
    onAcceptWithDetails: _drop,
    builder: (context, _, _) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: _markPlace(context),
      child: widget.child,
    ),
  );

  /// A line where the task would go, or an edge around the task that would get it.
  BoxDecoration _markPlace(BuildContext context) {
    final line = BorderSide(color: context.palette.accent, width: 2);
    // A subtask takes others only above or below itself.
    final isSubtask = widget.task.parentId != null;
    return switch (_dropPlace) {
      null => const BoxDecoration(),
      DropPlace.above => BoxDecoration(border: Border(top: line)),
      DropPlace.below => BoxDecoration(border: Border(bottom: line)),
      DropPlace.under when isSubtask => BoxDecoration(border: Border(bottom: line)),
      DropPlace.under => BoxDecoration(
        border: Border.fromBorderSide(line),
        borderRadius: BorderRadius.circular(12),
      ),
    };
  }
}

/// The name of a list, which takes a task from another list.
class ListDropTarget extends StatelessWidget {
  const ListDropTarget({super.key, required this.data, required this.listId, required this.child});

  final TasksData data;
  final String listId;
  final Widget child;

  @override
  Widget build(BuildContext context) => DragTarget<Task>(
    onWillAcceptWithDetails: (details) => details.data.listId != listId,
    onAcceptWithDetails: (details) =>
        data.moveTask(details.data.id, TaskMoves(data).onList(details.data, listId)!),
    builder: (context, held, _) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: held.isEmpty ? null : Border.all(color: context.palette.accent, width: 2),
      ),
      child: child,
    ),
  );
}
