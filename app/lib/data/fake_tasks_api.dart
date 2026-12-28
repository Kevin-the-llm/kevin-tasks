// Made-up tasks in memory, for the demo and the tests. Nothing is sent or kept.
import 'days.dart';
import 'debug_report.dart';
import 'demo_tasks.dart';
import 'google_import.dart';
import 'models.dart';
import 'task_book.dart';
import 'tasks_api.dart';

class FakeTasksApi implements TasksApi {
  FakeTasksApi({DateTime Function()? now}) : _now = now ?? DateTime.now {
    for (final list in demoLists) {
      book.putList(list);
    }
    for (final fields in demoTasksAround(_today)) {
      book.addTask(fields, _now());
    }
  }

  final DateTime Function() _now;

  /// What this home has. The tests change it to stand for another device.
  final book = TaskBook();

  /// The tests turn this on to see what the app does away from home.
  bool isAway = false;

  TaskSettings _settings = const TaskSettings(timeZone: demoTimeZone);

  DateTime get _today => dayOf(_now().toLocal());

  /// Answers like home, after a check that it can be reached.
  Future<T> _answer<T>(T Function() read) async {
    if (isAway) throw const NotHome();
    return read();
  }

  @override
  Future<Person> me() => _answer(() => const Person(id: 'demo', name: 'Alex'));

  @override
  Future<Connection> connection() =>
      _answer(() => const Connection(tlsGroup: 'X25519MLKEM768', postQuantum: true, viaVpn: false));

  @override
  Future<TaskSettings> changeSettings(Map<String, Object?> fields) =>
      _answer(() => _settings = TaskSettings.fromJson({..._settings.toJson(), ...fields}));

  @override
  Future<List<String>> zones() =>
      _answer(() => const ['America/New_York', 'Asia/Tokyo', demoTimeZone, 'UTC']);

  @override
  Future<Changes> sync(String? cursor) => _answer(
    // Without a log of what changed, everything is loaded again.
    () => Changes(
      cursor: '0',
      reset: true,
      settings: _settings,
      lists: book.lists,
      tasks: book.tasks.toList(),
    ),
  );

  @override
  OpenLive? get openLive => null;

  @override
  Future<TaskList> addList(Map<String, Object?> fields, {required String key}) =>
      _answer(() => book.addList(fields));

  @override
  Future<TaskList> changeList(String listId, Map<String, Object?> fields, {required String key}) =>
      _answer(() => book.changeList(listId, fields));

  @override
  Future<TaskList> moveList(String listId, String? previousId, {required String key}) =>
      _answer(() => book.moveList(listId, previousId));

  @override
  Future<void> deleteList(String listId, {required String key}) =>
      _answer(() => book.deleteList(listId));

  @override
  Future<int> clearCompleted(String listId, {required String key}) =>
      _answer(() => book.clearCompleted(listId));

  @override
  Future<Task> addTask(Map<String, Object?> fields, {required String key}) =>
      _answer(() => book.addTask(fields, _now()));

  @override
  Future<Task> changeTask(String taskId, Map<String, Object?> fields, {required String key}) =>
      _answer(() => book.changeTask(taskId, fields, _now()));

  @override
  Future<Task> moveTask(String taskId, TaskPlace place, {required String key}) =>
      _answer(() => book.moveTask(taskId, place));

  @override
  Future<List<Task>> completeTask(
    String taskId,
    DateTime? date, {
    required DateTime finishedAt,
    required String key,
  }) => _answer(() => book.completeTask(taskId, date, now: _now(), today: _today));

  @override
  Future<List<Task>> skipTask(String taskId, DateTime date, {required String key}) =>
      _answer(() => book.skipTask(taskId, date, now: _now(), today: _today));

  @override
  Future<List<Task>> reopenTask(String taskId, {required String key}) =>
      _answer(() => book.reopenTask(taskId));

  @override
  Future<List<Task>> restoreTask(String taskId, {required String key}) =>
      _answer(() => book.restoreTask(taskId));

  @override
  Future<void> deleteTask(String taskId, {required String key}) =>
      _answer(() => book.deleteTask(taskId));

  @override
  Future<CompletedPage> completed(String listId, {String? before}) => _answer(() {
    final finished = [
      for (final task in book.tasks)
        if (task.listId == listId && task.isCompleted) task,
    ];
    finished.sort((one, other) => other.completedAt!.compareTo(one.completedAt!));
    return CompletedPage(tasks: finished);
  });

  @override
  Future<List<GoogleList>> googleLists(String accessToken) => _answer(() => demoGoogleLists);

  @override
  Future<GoogleImportReport> importGoogleList(String accessToken, String googleListId) =>
      _answer(() {
        final isKnown = book.lists.any((list) => list.id == googleListId);
        final added = <Task>[];
        if (!isKnown) {
          final list = demoGoogleLists.firstWhere((list) => list.googleId == googleListId);
          book.addList({'id': googleListId, 'title': list.title});
          for (final fields in demoGoogleTasksAround(_today, googleListId)) {
            added.add(book.addTask(fields, _now()));
          }
        }
        return GoogleImportReport(
          addedCount: added.length,
          knownCount: isKnown ? demoGoogleTasksAround(_today, googleListId).length : 0,
          toCheck: [
            for (final task in added)
              if (task.date != null) task.id,
          ],
        );
      });

  @override
  Future<void> sendDebugReport(NewDebugReport report) => _answer(() {});
}
