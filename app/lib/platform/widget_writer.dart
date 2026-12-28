// Gives the widget on the home screen of a phone something to show.
import 'dart:convert';

import '../data/days.dart';
import '../data/models.dart';
import '../data/task_order.dart';
import '../data/tasks_data.dart';
import 'channel.dart';

const _mostTasksPerList = 20;

/// What the widget calls the page with every star.
const starredWidgetList = 'starred';

/// Writes what the widget shows after each change. TasksWidget.kt draws it.
class WidgetWriter {
  WidgetWriter(this.data, {this.write = _writeOnAndroid}) {
    data.addListener(_writeNews);
    _writeNews();
  }

  final TasksData data;
  final Future<void> Function(String text) write;
  String? _lastText;

  void stop() => data.removeListener(_writeNews);

  Future<void> _writeNews() async {
    if (!data.hasLoaded) return;
    final text = jsonEncode({
      'lists': [
        for (final list in data.lists) _describe(list.id, list.title, _tasksOf(list)),
        _describe(starredWidgetList, 'Starred', data.starredTasks),
      ],
    });
    if (text == _lastText) return;
    _lastText = text;
    try {
      await write(text);
    } on Exception {
      // As on a full phone. The next change tries again.
      _lastText = null;
    }
  }

  /// The open tasks in the order of the list, each with its subtasks after it.
  List<Task> _tasksOf(TaskList list) => [
    for (final task in sortTasks(data.openTasks(list.id), list.sort)) ...[
      task,
      ...data.openSubtasks(task),
    ],
  ];

  Map<String, Object?> _describe(String id, String title, List<Task> tasks) {
    // One that was just finished still has its old date.
    final open = tasks.where((task) => !data.isMovingOn(task));
    return {
      'id': id,
      'title': title,
      'tasks': [for (final task in open.take(_mostTasksPerList)) _describeTask(task)],
    };
  }

  Map<String, Object?> _describeTask(Task task) {
    final date = task.date;
    return {
      'id': task.id,
      'title': task.title,
      'date': date == null ? null : writeDay(date),
      'time': task.time,
      'is_subtask': task.parentId != null,
    };
  }
}

Future<void> _writeOnAndroid(String text) =>
    platformChannel.invokeMethod<void>('writeWidget', {'text': text});
