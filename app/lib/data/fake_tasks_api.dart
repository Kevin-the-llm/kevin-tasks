// Made-up tasks in memory, for the demo and the tests. Nothing is sent or kept.
import 'days.dart';
import 'debug_report.dart';
import 'demo_tasks.dart';
import 'google_import.dart';
import 'habitica.dart';
import 'habits.dart';
import 'models.dart';
import 'task_book.dart';
import 'tasks_api.dart';

class FakeTasksApi implements TasksApi {
  FakeTasksApi({DateTime Function()? now}) : _now = now ?? DateTime.now {
    account = demoHabitica(_now());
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

  /// The account at Habitica. Null for a home without Habitica.
  Habitica? account;

  /// The Habits of [account].
  List<Habit> habitList = [...demoHabits];

  /// What Habitica says about a login. The tests change it to one that it refuses.
  TasksRefused? loginRefusal;

  /// What the person answered to the questions about Habitica.
  MissingAnswer? missingAnswer;
  bool? deletedThere;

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
  }) => _answer(() {
    final changed = book.completeTask(taskId, date, now: _now(), today: _today);
    _giveReward(changed.first);
    return changed;
  });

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

  /// The tests take it away, like at a home without a client at Google.
  String? googleClient = 'demo';

  @override
  Future<String?> googleClientId() => _answer(() => googleClient);

  @override
  Future<String> googleAccessToken(String code) => _answer(() => 'demo');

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
          maybeRepeating: [
            for (final guess in demoRepeatingAround(_today, googleListId))
              if (!_hasOpenTask(googleListId, guess.title)) guess,
          ],
        );
      });

  bool _hasOpenTask(String listId, String title) => book
      .group(listId, null)
      .any((task) => task.title == title && !task.isCompleted);

  /// What finishing a task brings in Habitica.
  void _giveReward(Task finished) {
    final habitica = account;
    final isThere = book.findList(finished.listId)?.isInHabitica ?? false;
    if (habitica?.state != HabiticaState.on || !isThere || finished.parentId != null) return;
    account = habitica!.changed(experience: habitica.experience! + 12, gold: habitica.gold! + 3);
  }

  Habitica _needAccount() => account ?? (throw const TasksRefused('Not found.', isMissing: true));

  @override
  Future<Habitica> habitica() => _answer(() {
    final habitica = _needAccount();
    if (habitica.state == HabiticaState.on) account = habitica.changed(lastSyncAt: _now());
    return account!;
  });

  /// Takes any password, because the demo asks nobody.
  @override
  Future<HabiticaLogin> logInToHabitica(HabiticaPassword password) => _answer(() {
    final refusal = loginRefusal;
    if (refusal != null) throw refusal;
    return const HabiticaLogin(userId: 'demo', apiToken: 'demo');
  });

  @override
  Future<HabiticaCheck> checkHabitica(HabiticaLogin login) => _answer(() {
    final refusal = loginRefusal;
    if (refusal != null) throw refusal;
    final tasks = [
      for (final list in book.lists)
        if (list.isInHabitica)
          for (final task in book.tasks)
            if (task.listId == list.id && task.parentId == null && !task.isCompleted) task,
    ];
    final dailyCount = tasks.where(isDaily).length;
    return HabiticaCheck(
      username: demoHabitica(_now()).username!,
      todoCount: 9,
      dailyCount: 3,
      kevinTodoCount: tasks.length - dailyCount,
      kevinDailyCount: dailyCount,
    );
  });

  @override
  Future<Habitica> connectHabitica(HabiticaLogin login, String newTasksListId) => _answer(
    () => account = demoHabitica(_now()).changed(newTasksListId: _useList(newTasksListId)),
  );

  @override
  Future<Habitica> changeHabiticaList(String newTasksListId) =>
      _answer(() => account = _needAccount().changed(newTasksListId: _useList(newTasksListId)));

  /// The list for new tasks has to be in Habitica.
  String _useList(String listId) {
    book.changeList(listId, {'is_in_habitica': true});
    return listId;
  }

  @override
  Future<Habitica> answerMissing(MissingAnswer answer) => _answer(() {
    missingAnswer = answer;
    return account = _needAccount().changed(state: HabiticaState.on, missingCount: 0);
  });

  @override
  Future<void> disconnectHabitica({required bool deletesThere}) => _answer(() {
    deletedThere = deletesThere;
    account = const Habitica(state: HabiticaState.off);
  });

  /// The Habits need a connected account, like at home.
  Habitica _needConnected() {
    final habitica = _needAccount();
    if (!habitica.isConnected) throw const TasksRefused('Not found.', isMissing: true);
    return habitica;
  }

  Habit _findHabit(String habitId) => habitList.firstWhere(
    (habit) => habit.id == habitId,
    orElse: () => throw const TasksRefused('Not found.', isMissing: true),
  );

  void _replaceHabit(Habit changed) =>
      habitList = [for (final habit in habitList) habit.id == changed.id ? changed : habit];

  @override
  Future<List<Habit>> habits() => _answer(() {
    _needConnected();
    return habitList;
  });

  @override
  Future<Habit> addHabit(Map<String, Object?> fields) => _answer(() {
    _needConnected();
    final blank = Habit(id: newId(), title: '').toJson();
    final added = Habit.fromJson({...blank, ...fields});
    habitList = [added, ...habitList];
    return added;
  });

  @override
  Future<Habit> changeHabit(String habitId, Map<String, Object?> fields) => _answer(() {
    _needConnected();
    final changed = Habit.fromJson({..._findHabit(habitId).toJson(), ...fields});
    _replaceHabit(changed);
    return changed;
  });

  @override
  Future<void> deleteHabit(String habitId) => _answer(() {
    _needConnected();
    final habit = _findHabit(habitId);
    habitList = [
      for (final other in habitList)
        if (other != habit) other,
    ];
  });

  @override
  Future<Habitica> scoreHabit(String habitId, {required bool isPlus}) => _answer(() {
    final habitica = _needConnected();
    _replaceHabit(_findHabit(habitId).tapped(isPlus: isPlus));
    if (!isPlus) return account = habitica.changed(health: habitica.health! - 1);
    return account = habitica.changed(
      experience: habitica.experience! + 6,
      gold: habitica.gold! + 1,
    );
  });

  @override
  Future<void> sendDebugReport(NewDebugReport report) => _answer(() {});
}
