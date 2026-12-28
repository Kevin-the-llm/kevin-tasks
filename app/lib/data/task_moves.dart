// Where a task can go: up, down, under another task, or into another list. Null
// means that it can't.
import 'models.dart';
import 'tasks_api.dart';
import 'tasks_data.dart';

/// Where a task lands on the row of another one.
enum DropPlace { above, below, under }

class TaskMoves {
  const TaskMoves(this.data);

  final TasksData data;

  /// The open tasks with the same list and parent.
  List<Task> _group(Task task) {
    final parent = _parentOf(task);
    return parent == null ? data.openTasks(task.listId) : data.openSubtasks(parent);
  }

  Task? _parentOf(Task task) => task.parentId == null ? null : data.findTask(task.parentId!);

  TaskPlace _placeAfter(Task task, Task? previous) =>
      TaskPlace(listId: task.listId, parentId: task.parentId, previousId: previous?.id);

  TaskPlace? up(Task task) {
    final group = _group(task);
    final index = group.indexWhere((other) => other.id == task.id);
    if (index < 1) return null;
    return _placeAfter(task, index == 1 ? null : group[index - 2]);
  }

  TaskPlace? down(Task task) {
    final group = _group(task);
    final index = group.indexWhere((other) => other.id == task.id);
    if (index < 0 || index == group.length - 1) return null;
    return _placeAfter(task, group[index + 1]);
  }

  /// The place under the task above.
  TaskPlace? underTheOneAbove(Task task) {
    if (task.parentId != null) return null;
    final group = _group(task);
    final index = group.indexWhere((other) => other.id == task.id);
    return index < 1 ? null : _under(task, group[index - 1]);
  }

  /// The place right after its parent, as a task of its own.
  TaskPlace? outOfItsParent(Task task) {
    final parent = _parentOf(task);
    return parent == null ? null : TaskPlace(listId: parent.listId, previousId: parent.id);
  }

  TaskPlace? onList(Task task, String listId) =>
      task.listId == listId ? null : TaskPlace(listId: listId);

  /// The place for [task] when it is dropped on the row of [target].
  TaskPlace? onRow(Task task, Task target, DropPlace dropPlace) {
    if (task.id == target.id || target.parentId == task.id) return null;
    final parent = _parentOf(target);
    if (parent != null && !_fitsUnder(task, parent)) return null;
    if (dropPlace == DropPlace.under && parent == null) return _under(task, target);
    if (dropPlace != DropPlace.above) return _below(task, target);
    final others = _group(target).where((other) => other.id != task.id).toList();
    final index = others.indexWhere((other) => other.id == target.id);
    return _placeAfter(target, index < 1 ? null : others[index - 1]);
  }

  /// The place that comes next on the screen. Below a task that shows subtasks, that
  /// is the place of its first one.
  TaskPlace? _below(Task task, Task target) {
    final shownSubtasks = data.openSubtasks(target).where((other) => other.id != task.id);
    if (shownSubtasks.isEmpty) return _placeAfter(target, target);
    if (!_fitsUnder(task, target)) return null;
    return TaskPlace(listId: target.listId, parentId: target.id);
  }

  /// The place after the other subtasks of [parent].
  TaskPlace? _under(Task task, Task parent) {
    if (!_fitsUnder(task, parent)) return null;
    final others = data.subtasks(parent).where((other) => other.id != task.id);
    return TaskPlace(listId: parent.listId, parentId: parent.id, previousId: others.lastOrNull?.id);
  }

  /// A subtask has no subtasks, and nothing that repeats is or has one.
  bool _fitsUnder(Task task, Task parent) =>
      parent.parentId == null &&
      !parent.isRepeating &&
      !task.isRepeating &&
      data.subtasks(task).isEmpty;
}
