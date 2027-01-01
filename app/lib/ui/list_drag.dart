// Dragging a list to another place among the names of the lists.
import 'package:material_ui/material_ui.dart';

import '../data/list_moves.dart';
import '../data/models.dart';
import '../data/tasks_data.dart';
import 'look.dart';
import 'task_drag.dart';

/// The name of a list. It can be dragged, and takes other lists before or after
/// itself, and tasks.
class DraggableList extends StatefulWidget {
  const DraggableList({
    super.key,
    required this.data,
    required this.list,
    required this.axis,
    required this.child,
  });

  final TasksData data;
  final TaskList list;

  /// Which way the names of the lists go on.
  final Axis axis;
  final Widget child;

  @override
  State<DraggableList> createState() => _DraggableListState();
}

class _DraggableListState extends State<DraggableList> {
  /// Whether the held list would land after this one. Null when it can't be here.
  bool? _landsAfter;

  bool get _isSideways => widget.axis == Axis.horizontal;

  bool _isInLastHalf(DragTargetDetails<TaskList> details) {
    final box = context.findRenderObject()! as RenderBox;
    final finger = box.globalToLocal(details.offset);
    if (_isSideways) return finger.dx > box.size.width / 2;
    return finger.dy > box.size.height / 2;
  }

  ListPlace? _findPlace(DragTargetDetails<TaskList> details) =>
      ListMoves(widget.data).beside(details.data, widget.list, isAfter: _isInLastHalf(details));

  void _follow(DragTargetDetails<TaskList> details) {
    final landsAfter = _findPlace(details) == null ? null : _isInLastHalf(details);
    if (landsAfter != _landsAfter) setState(() => _landsAfter = landsAfter);
  }

  void _drop(DragTargetDetails<TaskList> details) {
    final place = _findPlace(details);
    setState(() => _landsAfter = null);
    if (place != null) widget.data.moveList(details.data, place);
  }

  @override
  Widget build(BuildContext context) => DragTarget<TaskList>(
    onMove: _follow,
    onLeave: (_) => setState(() => _landsAfter = null),
    onAcceptWithDetails: _drop,
    builder: (context, _, _) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(border: _markPlace(context)),
      child: ListDropTarget(
        data: widget.data,
        listId: widget.list.id,
        child: HeldToDrag<TaskList>(
          item: widget.list,
          title: widget.list.title,
          scrollAxis: widget.axis,
          child: widget.child,
        ),
      ),
    ),
  );

  /// A line where the list would go.
  Border? _markPlace(BuildContext context) {
    final landsAfter = _landsAfter;
    if (landsAfter == null) return null;
    final line = BorderSide(color: context.palette.accent, width: 2);
    if (_isSideways) return landsAfter ? Border(right: line) : Border(left: line);
    return landsAfter ? Border(bottom: line) : Border(top: line);
  }
}
