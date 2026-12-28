import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/task_moves.dart';
import '../data/tasks_api.dart';
import '../data/tasks_data.dart';

/// What can be done to a task from its row: all that dragging does, for people who
/// use a keyboard or a screen reader, and deleting.
List<Widget> buildTaskMenu(
  TasksData data,
  Task task, {
  required bool isInOwnOrder,
  required VoidCallback onDelete,
}) {
  final moves = TaskMoves(data);
  return [
    if (isInOwnOrder) ...[
      _buildMove(data, task, Icons.arrow_upward, 'Move up', moves.up(task)),
      _buildMove(data, task, Icons.arrow_downward, 'Move down', moves.down(task)),
      if (task.parentId == null)
        _buildMove(
          data,
          task,
          Icons.subdirectory_arrow_right,
          'Make subtask',
          moves.underTheOneAbove(task),
        )
      else
        _buildMove(
          data,
          task,
          Icons.subdirectory_arrow_left,
          'Make a task of its own',
          moves.outOfItsParent(task),
        ),
    ],
    SubmenuButton(
      leadingIcon: const Icon(Icons.drive_file_move_outline),
      menuChildren: [
        for (final list in data.lists)
          if (list.id != task.listId)
            MenuItemButton(
              onPressed: () => data.moveTask(task.id, TaskPlace(listId: list.id)),
              child: Text(list.title),
            ),
      ],
      child: const Text('Move to list'),
    ),
    MenuItemButton(
      leadingIcon: const Icon(Icons.delete_outline),
      onPressed: onDelete,
      child: const Text('Delete'),
    ),
  ];
}

/// An item that moves the task to [place]. It is grey when there is no such place.
Widget _buildMove(TasksData data, Task task, IconData icon, String words, TaskPlace? place) =>
    MenuItemButton(
      leadingIcon: Icon(icon),
      onPressed: place == null ? null : () => data.moveTask(task.id, place),
      child: Text(words),
    );
