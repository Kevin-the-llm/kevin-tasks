// Lists and tasks, and what happens to them with each change. The rules are those
// of the service. FakeTasksApi is one, and TasksData draws the changes that home
// doesn't have yet into one.
import 'days.dart';
import 'demo_repeats.dart';
import 'models.dart';
import 'repeat_rule.dart';
import 'tasks_api.dart';

const _step = 1024;

const _missing = TasksRefused('not found', isMissing: true);

/// The words are those of the service.
TasksRefused _refuse(String code) => TasksRefused(switch (code) {
  'default_list' => "Your default list can't be deleted.",
  'needs_date' => 'A time or a repeat needs a date.',
  'repeats_with_deadline' => "A repeating task can't have a deadline.",
  'subtask_repeats' => "A subtask can't repeat.",
  _ => "A subtask can't have subtasks.",
}, code: code);

/// A deleted task. Those that were deleted together share [batch].
typedef _Deleted = ({Task task, int batch});

/// What the finished copy of a repeating task came from. Without a next date the
/// task had moved past that date already.
typedef _Origin = ({String seriesId, DateTime? nextDate});

class TaskBook {
  TaskBook();

  /// A book to try changes in, while [other] stays as it is.
  TaskBook.copyOf(TaskBook other) {
    _lists.addAll(other._lists);
    _tasks.addAll(other._tasks);
    _deleted.addAll(other._deleted);
    _origins.addAll(other._origins);
    _repeatStarts.addAll(other._repeatStarts);
    _batch = other._batch;
  }

  final _lists = <String, TaskList>{};
  final _tasks = <String, Task>{};
  final _deleted = <String, _Deleted>{};
  final _origins = <String, _Origin>{};

  /// The date that the rule of a repeating task counts from.
  final _repeatStarts = <String, DateTime>{};
  int _batch = 0;

  /// The lists in their order.
  List<TaskList> get lists =>
      _lists.values.toList()..sort((one, other) => one.position.compareTo(other.position));

  Iterable<Task> get tasks => _tasks.values;

  TaskList? findList(String listId) => _lists[listId];

  Task? findTask(String taskId) => _tasks[taskId];

  /// The tasks with the same list and parent in their order, finished ones too.
  List<Task> group(String listId, String? parentId) {
    final group = [
      for (final task in _tasks.values)
        if (task.listId == listId && task.parentId == parentId) task,
    ];
    return group..sort(comparePositions);
  }

  List<Task> subtasks(String taskId) {
    final subtasks = [
      for (final task in _tasks.values)
        if (task.parentId == taskId) task,
    ];
    return subtasks..sort(comparePositions);
  }

  /// Puts in all lists that home has. The tasks of any other go.
  void replaceLists(List<TaskList> lists) {
    _lists.clear();
    lists.forEach(putList);
    _tasks.removeWhere((_, task) => !_lists.containsKey(task.listId));
  }

  void putList(TaskList list) => _lists[list.id] = list;

  /// Puts in the tasks that changed at home. Of [taskIds], those that are not in
  /// [tasks] were deleted, and can be brought back.
  void replaceTasks(Set<String> taskIds, Iterable<Task> tasks) {
    _batch++;
    for (final taskId in taskIds) {
      final task = _tasks.remove(taskId);
      if (task != null) _deleted[taskId] = (task: task, batch: _batch);
    }
    for (final task in tasks) {
      put(task);
    }
  }

  void put(Task task) {
    _deleted.remove(task.id);
    _tasks[task.id] = task;
  }

  void forgetTasks() => _tasks.clear();

  Task _get(String taskId) => _tasks[taskId] ?? (throw _missing);

  TaskList _getList(String listId) => _lists[listId] ?? (throw _missing);

  /// Changes some [fields] of a task by their API names.
  Task _save(Task task, Map<String, Object?> fields) =>
      _tasks[task.id] = task.changed({...fields, 'revision': task.revision + 1});

  Task addTask(Map<String, Object?> fields, DateTime now) {
    final taskId = fields['id']! as String;
    final existing = _tasks[taskId];
    if (existing != null) return existing;
    var listId = _getList(fields['list_id']! as String).id;
    final parentId = fields['parent_id'] as String?;
    if (parentId != null) listId = _checkParent(parentId).listId;
    final others = group(listId, parentId);
    final empty = Task(
      id: taskId,
      listId: listId,
      title: '',
      position: others.isEmpty ? _step : others.first.position - _step,
    );
    final task = empty.changed(_withStar(empty, {...fields, 'list_id': listId}, now));
    _checkFits(task);
    if (parentId != null) _openParent(parentId);
    _noteRepeatStart(task);
    return _tasks[taskId] = task;
  }

  Task changeTask(String taskId, Map<String, Object?> fields, DateTime now) {
    final task = _get(taskId);
    final changed = task.changed(_withStar(task, fields, now));
    _checkFits(changed);
    if (changed.rrule != task.rrule || changed.date != task.date) _noteRepeatStart(changed);
    return _save(changed, {});
  }

  /// The fields with starred_at in place of starred. A star keeps its moment.
  Map<String, Object?> _withStar(Task task, Map<String, Object?> fields, DateTime now) {
    final isStarred = fields['starred'] as bool?;
    if (isStarred == null) return fields;
    final starredAt = isStarred ? task.starredAt ?? now : null;
    return {...fields, 'starred_at': starredAt == null ? null : writeMoment(starredAt)};
  }

  void _noteRepeatStart(Task task) {
    if (task.rrule == null) {
      _repeatStarts.remove(task.id);
    } else {
      _repeatStarts[task.id] = task.date!;
    }
  }

  void _checkFits(Task task) {
    if (task.date == null && (task.time != null || task.rrule != null)) throw _refuse('needs_date');
    if (task.rrule == null) return;
    if (task.deadline != null) throw _refuse('repeats_with_deadline');
    if (task.parentId != null) throw _refuse('subtask_repeats');
  }

  /// A finished parent opens when it gets an open subtask.
  Task _openParent(String parentId) {
    final parent = _checkParent(parentId);
    return parent.isCompleted ? _open(parent) : parent;
  }

  Task _checkParent(String parentId) {
    final parent = _get(parentId);
    if (parent.parentId != null) throw _refuse('too_deep');
    return parent;
  }

  Task _open(Task task) {
    _origins.remove(task.id);
    return _save(task, {'completed_at': null});
  }

  Task moveTask(String taskId, TaskPlace place) {
    final task = _get(taskId);
    final ownSubtasks = subtasks(taskId);
    var listId = _getList(place.listId).id;
    final parentId = place.parentId;
    if (parentId != null) {
      if (ownSubtasks.isNotEmpty || parentId == taskId) throw _refuse('too_deep');
      listId = _checkParent(parentId).listId;
    }
    final moved = task.changed({'list_id': listId, 'parent_id': parentId});
    _checkFits(moved);
    final others = group(listId, parentId).where((other) => other.id != taskId).toList();
    final ids = _insertAfter([for (final other in others) other.id], taskId, place.previousId);
    if (parentId != null && !task.isCompleted) _openParent(parentId);
    for (final subtask in ownSubtasks) {
      _tasks[subtask.id] = subtask.changed({'list_id': listId});
    }
    _save(moved, {});
    for (final (index, id) in ids.indexed) {
      _tasks[id] = _tasks[id]!.changed({'position': (index + 1) * _step});
    }
    return _tasks[taskId]!;
  }

  List<String> _insertAfter(List<String> ids, String id, String? previousId) {
    if (previousId == null) return [id, ...ids];
    final index = ids.indexOf(previousId);
    if (index < 0) throw _missing;
    return [...ids]..insert(index + 1, id);
  }

  /// Finishes a task. This and the next ones return every task that changed.
  List<Task> completeTask(String taskId, DateTime? date, {required DateTime now, DateTime? today}) {
    final task = _get(taskId);
    if (task.isCompleted) return [task];
    if (!task.isRepeating) return _finish(task, now);
    if (task.date != date) return _finishPastDate(task, date, now);
    final following = _followingDate(task, today ?? dayOf(now));
    if (following == null) return _finish(task, now);
    return [
      ..._leaveCopies(task, date!, now, nextDate: following),
      ..._startNextDate(task, following),
    ];
  }

  /// Leaves a finished copy for a date that a repeating task moved past without one.
  List<Task> _finishPastDate(Task task, DateTime? date, DateTime now) {
    if (date == null || !date.isBefore(task.date!)) return [task];
    // Before its first date, the person gave the task another date by hand.
    if (date.isBefore(_repeatStarts[task.id] ?? task.date!)) return [task];
    final copyId = _nameFirstCopy(task.id, date);
    if (_tasks.containsKey(copyId) || _deleted.containsKey(copyId)) return [task];
    return [..._leaveCopies(task, date, now), task];
  }

  /// Makes the finished copies of a task and its subtasks for [date]. A subtask that
  /// was ticked before keeps its moment.
  List<Task> _leaveCopies(Task task, DateTime date, DateTime now, {DateTime? nextDate}) {
    final completedAt = writeMoment(now);
    final copy = task.changed({
      'id': _nameCopy(task.id, date, null),
      'date': writeDay(date),
      'rrule': null,
      'completed_at': completedAt,
      'revision': 1,
    });
    _putCopy(copy, task.id, nextDate);
    final copies = [copy];
    for (final subtask in subtasks(task.id)) {
      final subtaskCopy = subtask.changed({
        'id': _nameCopy(subtask.id, date, copy.id),
        'parent_id': copy.id,
        if (!subtask.isCompleted) 'completed_at': completedAt,
        'revision': 1,
      });
      _putCopy(subtaskCopy, subtask.id, null);
      copies.add(subtaskCopy);
    }
    return copies;
  }

  void _putCopy(Task copy, String seriesId, DateTime? nextDate) {
    put(copy);
    _origins[copy.id] = (seriesId: seriesId, nextDate: nextDate);
  }

  /// Moves a repeating task along, and opens its subtasks for that date.
  List<Task> _startNextDate(Task task, DateTime date) => [
    _save(task, {'date': writeDay(date)}),
    for (final subtask in subtasks(task.id))
      if (subtask.isCompleted) _open(subtask),
  ];

  /// The id of the finished copy for [date]. It is the same each time, unless that
  /// copy was opened again or moved, and is a task of its own now.
  String _nameCopy(String seriesId, DateTime date, String? parentId) {
    var copyId = _nameFirstCopy(seriesId, date);
    while (_isTaskOfItsOwn(copyId, seriesId, parentId)) {
      copyId = '$copyId-again';
    }
    return copyId;
  }

  bool _isTaskOfItsOwn(String copyId, String seriesId, String? parentId) {
    final copy = _tasks[copyId];
    if (copy == null) return false;
    return _origins[copyId]?.seriesId != seriesId || copy.parentId != parentId;
  }

  String _nameFirstCopy(String seriesId, DateTime date) => '$seriesId-${writeDay(date)}';

  /// Moves a repeating task to its next date without finishing it.
  List<Task> skipTask(String taskId, DateTime date, {required DateTime now, DateTime? today}) {
    final task = _get(taskId);
    if (!task.isRepeating) throw const TasksRefused('this task does not repeat');
    if (task.isCompleted || task.date != date) return [task];
    final following = _followingDate(task, today ?? dayOf(now));
    if (following == null) return _finish(task, now);
    return _startNextDate(task, following);
  }

  DateTime? _followingDate(Task task, DateTime today) {
    final rule = RepeatRule.read(task.rrule!);
    if (rule == null) return null;
    final date = task.date!;
    return nextDate(rule, _repeatStarts[task.id] ?? date, date, today);
  }

  List<Task> _finish(Task task, DateTime now) {
    final completedAt = {'completed_at': writeMoment(now)};
    return [
      _save(task, completedAt),
      for (final subtask in subtasks(task.id))
        if (!subtask.isCompleted) _save(subtask, completedAt),
    ];
  }

  List<Task> reopenTask(String taskId) {
    final task = _get(taskId);
    if (!task.isCompleted) return [task];
    final ownSubtasks = subtasks(taskId);
    final origin = _origins[taskId];
    final series = _tasks[origin?.seriesId];
    final canGoBack = series != null && _hasNotMovedOn(series, origin!.nextDate);
    if (canGoBack && _cameWithSeries(series, ownSubtasks)) {
      return _takeCopiesBack(series, task, ownSubtasks);
    }
    final parentId = task.parentId;
    return [
      _open(task),
      for (final subtask in ownSubtasks)
        if (subtask.completedAt == task.completedAt) _open(subtask),
      if (parentId != null) _openParent(parentId),
    ];
  }

  /// True when a repeating task is still where it went when it left its last copy. The
  /// copy of a subtask never brings its subtask back, because that doesn't repeat.
  bool _hasNotMovedOn(Task series, DateTime? nextDate) =>
      series.isRepeating && !series.isCompleted && series.date == nextDate;

  /// True when all subtasks of a copy are copies too, of subtasks that the repeating
  /// task still has. Any other would get lost.
  bool _cameWithSeries(Task series, List<Task> copiedSubtasks) => copiedSubtasks.every(
    (copied) => _tasks[_origins[copied.id]?.seriesId]?.parentId == series.id,
  );

  /// Moves a repeating task back to the date of its copy, with the ticks of that
  /// date. The copies go for good.
  List<Task> _takeCopiesBack(Task series, Task copy, List<Task> copiedSubtasks) {
    final changed = [
      _save(series, {'date': writeDay(copy.date!)}),
    ];
    for (final copied in copiedSubtasks) {
      final wasTicked = copied.completedAt != copy.completedAt;
      final subtask = _tasks[_origins[copied.id]!.seriesId]!;
      changed.add(
        _save(subtask, {'completed_at': wasTicked ? writeMoment(copied.completedAt!) : null}),
      );
      _forget(copied.id);
    }
    _forget(copy.id);
    return changed;
  }

  void _forget(String taskId) {
    _tasks.remove(taskId);
    _origins.remove(taskId);
  }

  void deleteTask(String taskId) {
    _batch++;
    for (final task in [_get(taskId), ...subtasks(taskId)]) {
      _tasks.remove(task.id);
      _deleted[task.id] = (task: task, batch: _batch);
    }
  }

  List<Task> restoreTask(String taskId) {
    final existing = _tasks[taskId];
    if (existing != null) return [existing];
    final deleted = _deleted[taskId];
    if (deleted == null) throw _missing;
    var task = deleted.task;
    final parentId = task.parentId;
    if (parentId != null) {
      // The parent can have moved to another list in the meantime.
      final parent = task.isCompleted ? _get(parentId) : _openParent(parentId);
      task = task.changed({'list_id': parent.listId});
    }
    final together = [
      for (final other in _deleted.values)
        if (other.batch == deleted.batch && other.task.parentId == taskId) other.task,
    ];
    final restored = [task, ...together];
    restored.forEach(put);
    return restored;
  }

  int clearCompleted(String listId) {
    _getList(listId);
    final finished = [
      for (final task in _tasks.values)
        if (task.listId == listId && task.isCompleted) task.id,
    ];
    replaceTasks(finished.toSet(), const []);
    return finished.length;
  }

  TaskList addList(Map<String, Object?> fields) {
    final listId = fields['id']! as String;
    final existing = _lists[listId];
    if (existing != null) return existing;
    return _lists[listId] = TaskList(
      id: listId,
      title: fields['title']! as String,
      position: lists.isEmpty ? _step : lists.last.position + _step,
    );
  }

  TaskList changeList(String listId, Map<String, Object?> fields) {
    final list = _getList(listId);
    return _lists[listId] = list.changed({...fields, 'revision': list.revision + 1});
  }

  TaskList moveList(String listId, String? previousId) {
    _getList(listId);
    final others = [
      for (final list in lists)
        if (list.id != listId) list.id,
    ];
    for (final (index, id) in _insertAfter(others, listId, previousId).indexed) {
      _lists[id] = _lists[id]!.changed({'position': (index + 1) * _step});
    }
    return _lists[listId]!;
  }

  void deleteList(String listId) {
    if (_getList(listId).isDefault) throw _refuse('default_list');
    _lists.remove(listId);
    _tasks.removeWhere((_, task) => task.listId == listId);
  }
}

/// The order that the person gave. The id decides when two are the same.
int comparePositions(Task one, Task other) {
  final byPosition = one.position.compareTo(other.position);
  return byPosition != 0 ? byPosition : one.id.compareTo(other.id);
}
