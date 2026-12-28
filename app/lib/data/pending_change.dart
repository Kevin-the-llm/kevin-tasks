import 'days.dart';
import 'models.dart';
import 'task_book.dart';
import 'tasks_api.dart';

/// One for each call that changes something.
enum PendingKind {
  addTask,
  changeTask,
  moveTask,
  completeTask,
  skipTask,
  reopenTask,
  deleteTask,
  restoreTask,
  addList,
  changeList,
  moveList,
  deleteList,
  clearCompleted;

  bool get isAboutList => index >= addList.index;
}

/// Something that a person did and that home doesn't have yet.
class PendingChange {
  PendingChange(
    this.kind,
    this.targetId, {
    this.fields = const {},
    required this.madeAt,
    String? key,
    this.wasSent = false,
    this.isDone = false,
  }) : key = key ?? newId();

  factory PendingChange.fromJson(Map<String, Object?> json) => PendingChange(
    PendingKind.values.byName(json['kind'] as String),
    json['target_id'] as String,
    fields: json['fields'] as Map<String, Object?>,
    madeAt: DateTime.parse(json['made_at'] as String),
    key: json['key'] as String,
    wasSent: json['was_sent'] as bool,
    isDone: json['is_done'] as bool,
  );

  final PendingKind kind;

  /// The task or the list to change.
  String targetId;

  /// What goes along, by the names of the API.
  final Map<String, Object?> fields;
  final DateTime madeAt;

  /// Home does each key once, however often it is sent.
  final String key;

  /// True once it went out. Home may have it although no answer came.
  bool wasSent;

  /// True when home has it, and the app only waits to see it come back.
  bool isDone;

  /// The tasks that changed at home, as it answered.
  List<Task> answer = const [];

  /// The task that this finished. For a repeating task that is its copy, whose id
  /// only home knows.
  String get finishedId {
    for (final task in answer) {
      if (task.isCompleted && task.parentId == null && task.id != targetId) return task.id;
    }
    return targetId;
  }

  /// True when this opens again what [change] finished.
  bool undoes(PendingChange change) => fields['undoes'] == change.key;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'target_id': targetId,
    'fields': fields,
    'made_at': writeMoment(madeAt),
    'key': key,
    'was_sent': wasSent,
    'is_done': isDone,
  };

  /// True when this is about a task or a list that [change] makes.
  bool needs(PendingChange change) {
    if (change.kind != PendingKind.addTask && change.kind != PendingKind.addList) return false;
    final neededIds = [targetId, fields['list_id'], fields['parent_id']];
    return neededIds.contains(change.targetId);
  }

  DateTime? get _date {
    final date = fields['date'] as String?;
    return date == null ? null : readDay(date);
  }

  /// Makes the change in [book], for the screens until home answers. A repeating
  /// task stays as it is, because only home works out its next date.
  void drawIn(TaskBook book) {
    switch (kind) {
      case PendingKind.addTask:
        book.addTask(fields, madeAt);
      case PendingKind.changeTask:
        book.changeTask(targetId, fields, madeAt);
      case PendingKind.moveTask:
        book.moveTask(targetId, TaskPlace.fromJson(fields));
      case PendingKind.completeTask:
        final isRepeating = book.findTask(targetId)?.isRepeating ?? false;
        if (!isRepeating) book.completeTask(targetId, _date, now: madeAt);
      case PendingKind.skipTask:
        break;
      case PendingKind.reopenTask:
        book.reopenTask(targetId);
      case PendingKind.deleteTask:
        book.deleteTask(targetId);
      case PendingKind.restoreTask:
        book.restoreTask(targetId);
      case PendingKind.addList:
        book.addList(fields);
      case PendingKind.changeList:
        book.changeList(targetId, fields);
      case PendingKind.moveList:
        book.moveList(targetId, fields['previous_id'] as String?);
      case PendingKind.deleteList:
        book.deleteList(targetId);
      case PendingKind.clearCompleted:
        book.clearCompleted(targetId);
    }
  }

  /// Makes the call for the change, and keeps the tasks of its [answer].
  Future<void> sendTo(TasksApi api) async {
    switch (kind) {
      case PendingKind.addTask:
        answer = [await api.addTask(fields, key: key)];
      case PendingKind.changeTask:
        answer = [await api.changeTask(targetId, fields, key: key)];
      case PendingKind.moveTask:
        answer = [await api.moveTask(targetId, TaskPlace.fromJson(fields), key: key)];
      case PendingKind.completeTask:
        answer = await api.completeTask(targetId, _date, finishedAt: madeAt, key: key);
      case PendingKind.skipTask:
        answer = await api.skipTask(targetId, _date!, key: key);
      case PendingKind.reopenTask:
        answer = await api.reopenTask(targetId, key: key);
      case PendingKind.deleteTask:
        await api.deleteTask(targetId, key: key);
      case PendingKind.restoreTask:
        answer = await api.restoreTask(targetId, key: key);
      case PendingKind.addList:
        await api.addList(fields, key: key);
      case PendingKind.changeList:
        await api.changeList(targetId, fields, key: key);
      case PendingKind.moveList:
        await api.moveList(targetId, fields['previous_id'] as String?, key: key);
      case PendingKind.deleteList:
        await api.deleteList(targetId, key: key);
      case PendingKind.clearCompleted:
        await api.clearCompleted(targetId, key: key);
    }
  }
}
