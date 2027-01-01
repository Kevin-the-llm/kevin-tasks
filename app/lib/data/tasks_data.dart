// What the screens show: the lists and tasks that home last said, with the
// changes drawn over them that home doesn't have yet.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'days.dart';
import 'demo_repeats.dart';
import 'google_import.dart';
import 'habitica_account.dart';
import 'list_moves.dart';
import 'live_connection.dart';
import 'models.dart';
import 'outbox.dart';
import 'pending_change.dart';
import 'reminders.dart';
import 'repeat_rule.dart';
import 'sealed_box.dart';
import 'task_book.dart';
import 'task_order.dart';
import 'tasks_api.dart';
import 'tasks_cache.dart';

/// Takes back what a person just did.
typedef Undo = void Function();

class TasksData extends ChangeNotifier {
  TasksData(this.api, {DateTime Function()? now, TasksCache? cache})
    : _now = now ?? DateTime.now,
      _cache = cache ?? TasksCache(MemorySealedBox());

  final TasksApi api;
  final TasksCache _cache;
  final DateTime Function() _now;

  TaskSettings settings = const TaskSettings();

  /// True after a call failed because home can't be reached.
  bool cantReachHome = false;

  /// False until the first answer from home, or a copy of an earlier one.
  bool get hasLoaded => _cursor != null;

  /// What home last said.
  final _home = TaskBook();
  late final _outbox = Outbox(api);

  /// [_home] with the changes in [_outbox]. Null when it has to be drawn again.
  TaskBook? _drawn;

  /// The open tasks in [_drawn], by their list and parent. Asking the book for each
  /// row of a long list would take too long.
  final _openGroups = <(String, String?), List<Task>>{};

  /// What the app has seen of the changes at home.
  String? _cursor;

  /// Done once the copy on the device is read. That doesn't need home.
  late final Future<void> opened = _openCopy();

  /// Done once every change so far is kept on the device.
  Future<void> get savedChanges => _lastSave;
  Future<void> _lastSave = Future.value();

  /// Where the older finished tasks of a list go on. Null for a list that has no
  /// more. A list that nobody asked about is not in here.
  final _nextOlder = <String, String?>{};

  /// When home last answered. Null on a device that never heard from it.
  DateTime? _lastAnswerAt;

  /// The reminders that were due before this device heard of them, as when Kevin made
  /// the task from a chat on another device. They still have to ring.
  final lateReminderKeys = <String>{};

  final _refusals = <String>[];
  final _toCheck = <String>[];
  final _maybeRepeating = <RepeatingGuess>[];

  /// The last call home. They go one after another.
  Future<void> _lastCall = Future.value();

  /// The refresh that waits for its turn. One is enough for all changes before it.
  Future<void>? _nextRefresh;

  /// The account at Habitica. Whoever listens to this hears of its changes too.
  late final habitica = HabiticaAccount(api, onChange: _drawAgain);

  /// Home's own client at Google. Null when home can't import from there, and before
  /// the first answer.
  String? googleClientId;

  /// Tells at once when something changes at home. The demo has none.
  late final _live = _makeLiveConnection();

  /// True while someone sees the app.
  bool _isListening = false;
  bool _isClosed = false;

  TaskBook get _book {
    final drawn = _drawn;
    if (drawn != null) return drawn;
    final book = TaskBook.copyOf(_home);
    _outbox.drawIn(book);
    _openGroups.clear();
    for (final task in book.tasks) {
      if (task.isCompleted) continue;
      _openGroups.putIfAbsent((task.listId, task.parentId), () => []).add(task);
    }
    for (final group in _openGroups.values) {
      group.sort(comparePositions);
    }
    return _drawn = book;
  }

  List<Task> _openGroup(String listId, String? parentId) {
    // Draws the book first, if it has to.
    _book;
    return _openGroups[(listId, parentId)] ?? const [];
  }

  DateTime get now => _now();

  /// The day on the clock of the device, at 00:00 UTC.
  DateTime get today => dayOf(_now().toLocal());

  List<TaskList> get lists => _book.lists;

  TaskList? findList(String? listId) => listId == null ? null : _book.findList(listId);

  Task? findTask(String taskId) => _book.findTask(taskId);

  /// The list for a new task when no other is chosen. Null before the first answer.
  TaskList? get defaultList {
    for (final list in lists) {
      if (list.isDefault) return list;
    }
    return lists.firstOrNull;
  }

  /// The open tasks of a list without a parent, in the order of the person.
  List<Task> openTasks(String listId) => _openGroup(listId, null);

  List<Task> openSubtasks(Task task) => _openGroup(task.listId, task.id);

  List<Task> subtasks(Task task) => _book.subtasks(task.id);

  /// How many open tasks a list has, subtasks too.
  int countOpen(String listId) =>
      _book.tasks.where((task) => task.listId == listId && !task.isCompleted).length;

  /// How many tasks go when the list does.
  int countAll(String listId) => _book.tasks.where((task) => task.listId == listId).length;

  /// The open tasks with a star, the newest star first.
  List<Task> get starredTasks => sortTasks([
    for (final task in _book.tasks)
      if (task.isStarred && !task.isCompleted) task,
  ], ListSort.starred);

  /// The finished tasks of a list that the app has, the last one first.
  List<Task> completedTasks(String listId) {
    final completed = [
      for (final task in _book.tasks)
        if (task.listId == listId && task.isCompleted) task,
    ];
    return completed..sort((one, other) {
      final byMoment = other.completedAt!.compareTo(one.completedAt!);
      return byMoment != 0 ? byMoment : other.id.compareTo(one.id);
    });
  }

  /// True when a repeating task was finished or skipped, and home hasn't said its
  /// next date yet.
  bool isMovingOn(Task task) {
    if (!task.isRepeating) return false;
    return _outbox.changes.any(
      (change) =>
          change.targetId == task.id &&
          (change.kind == PendingKind.completeTask || change.kind == PendingKind.skipTask) &&
          !_outbox.isUndone(change),
    );
  }

  /// The reminders from [from] to [until], the next one first. Both are clock times.
  List<Reminder> remindersBetween(DateTime from, DateTime until) {
    final reminders = <Reminder>[];
    for (final task in _book.tasks) {
      // The date that it still shows is done.
      if (isMovingOn(task)) continue;
      for (final reminder in remindersOf(task, settings)) {
        if (reminder.at.isBefore(from) || reminder.at.isAfter(until)) continue;
        reminders.add(reminder);
      }
    }
    return reminders..sort((one, other) => one.at.compareTo(other.at));
  }

  /// The open tasks from Google whose time, repeat and star the person wants to
  /// check, in the order that they came in.
  List<Task> get tasksToCheck {
    final tasks = <Task>[];
    for (final taskId in _toCheck) {
      final task = findTask(taskId);
      if (task != null && !task.isCompleted) tasks.add(task);
    }
    return tasks;
  }

  Future<void> addToCheck(List<String> taskIds) {
    _toCheck.addAll(taskIds);
    return _cache.writeToCheck(_toCheck);
  }

  /// The finished tasks from Google that may repeat, in lists that are still here.
  List<RepeatingGuess> get maybeRepeating => [
    for (final guess in _maybeRepeating)
      if (findList(guess.listId) != null) guess,
  ];

  /// How much from Google the person still wants to check.
  int get checkCount => tasksToCheck.length + maybeRepeating.length;

  /// Another import of a list finds the same ones again, so they take the place of
  /// the old ones.
  Future<void> addMaybeRepeating(List<RepeatingGuess> guesses) {
    for (final guess in guesses) {
      _maybeRepeating.removeWhere((old) => old.listId == guess.listId && old.title == guess.title);
    }
    _maybeRepeating.addAll(guesses);
    return _cache.writeMaybeRepeating(_maybeRepeating);
  }

  /// Makes an open task from a finished one, which stays. It starts on its next date,
  /// and its time and star can then be checked like the others.
  Future<void> repeatAgain(RepeatingGuess guess, RepeatRule rule) async {
    final start = nextDate(rule, guess.lastDate, guess.lastDate, today) ?? today;
    final taskId = addTask(guess.listId, {
      'title': guess.title,
      'notes': guess.notes,
      'date': writeDay(start),
      'rrule': rule.write(),
    });
    await addToCheck([taskId]);
    await forgetMaybeRepeating(guess);
  }

  /// The person has decided about one of them.
  Future<void> forgetMaybeRepeating(RepeatingGuess guess) {
    _maybeRepeating.remove(guess);
    _drawAgain();
    return _cache.writeMaybeRepeating(_maybeRepeating);
  }

  /// The person has checked them all.
  Future<void> forgetToCheck() async {
    _toCheck.clear();
    _maybeRepeating.clear();
    _drawAgain();
    await _cache.writeToCheck(_toCheck);
    await _cache.writeMaybeRepeating(_maybeRepeating);
  }

  /// How many changes home doesn't have yet.
  int get waitingCount => _outbox.waiting.length;

  /// Loads the tasks. With [listens] it also hears at once what changes at home.
  Future<void> start({bool listens = true}) async {
    await opened;
    if (listens) {
      await resume();
    } else {
      await refresh();
      unawaited(habitica.load());
    }
  }

  /// Stops listening, while nobody sees the app.
  void pause() {
    _isListening = false;
    _live?.stop();
  }

  /// Catches up, and listens again.
  Future<void> resume() async {
    _isListening = true;
    await refresh();
    unawaited(habitica.load());
    unawaited(_loadGoogleClient());
    if (_isListening && !_isClosed) _live?.start(_cursor);
  }

  Future<void> _loadGoogleClient() => _callHome(() async {
    googleClientId = await api.googleClientId();
  });

  LiveConnection? _makeLiveConnection() {
    final openLive = api.openLive;
    if (openLive == null) return null;
    return LiveConnection(open: openLive, onOpen: _onHomeAnswers, onChange: _onChangeAtHome);
  }

  /// The connection keeps trying, so this is also how the waiting changes get out.
  void _onHomeAnswers() {
    if (cantReachHome || waitingCount > 0) unawaited(refresh());
  }

  void _onChangeAtHome() => unawaited(refresh());

  /// Shows what the device kept from the last time.
  Future<void> _openCopy() async {
    final state = await _cache.readState();
    _outbox.addKept(await _cache.readOutbox());
    _toCheck.addAll(await _cache.readToCheck());
    _maybeRepeating.addAll(await _cache.readMaybeRepeating());
    _lastAnswerAt = await _cache.readLastAnswerAt();
    if (state != null) {
      settings = state.settings;
      _home.replaceLists(state.lists);
      _home.replaceTasks(const {}, state.tasks);
      _cursor = state.cursor;
    }
    _drawAgain();
  }

  /// Keeps nothing once this is closed, because someone else may be signed in by then.
  Future<void> _saveState() async {
    if (_isClosed) return;
    await _cache.writeState(
      CacheState(
        cursor: _cursor!,
        settings: settings,
        lists: _home.lists,
        tasks: _home.tasks.toList(),
      ),
    );
  }

  /// As with [_saveState]. A change that is sent twice for it has the same key.
  Future<void> _saveOutbox() async {
    if (_isClosed) return;
    await (_lastSave = _cache.writeOutbox(_outbox.changes));
  }

  /// Sends what is waiting, and loads what changed at home.
  Future<void> refresh() => _nextRefresh ??= _callHome(() async {
    _nextRefresh = null;
    await _sendWaiting();
    await _loadChanges();
  });

  Future<void> _sendWaiting() async {
    for (final refusal in await _outbox.send(save: _saveOutbox)) {
      _refusals.add(refusal.isMissing ? 'That was deleted on another device.' : refusal.message);
    }
  }

  Future<void> _loadChanges() async {
    final changes = await api.sync(_cursor);
    final knownKeys = _keysDueSinceLastAnswer();
    settings = changes.settings;
    if (changes.reset) {
      _home.forgetTasks();
      _nextOlder.clear();
    }
    _home.replaceLists(changes.lists);
    _home.replaceTasks(changes.taskIds, changes.tasks);
    _drawn = null;
    lateReminderKeys.addAll(_keysDueSinceLastAnswer().difference(knownKeys));
    _lastAnswerAt = now;
    if (!_isClosed) await _cache.writeLastAnswerAt(now);
    final hasNews = changes.reset || changes.cursor != _cursor;
    _cursor = changes.cursor;
    if (hasNews) await _saveState();
    // Home counts a change of the account as one of the settings.
    if (hasNews && habitica.habitica != null) unawaited(habitica.load());
    // Only after the state, which now has what they did.
    _outbox.forgetDone();
    await _saveOutbox();
  }

  /// The reminders that were due between the last answer from home and now.
  Set<String> _keysDueSinceLastAnswer() {
    final lastAnswerAt = _lastAnswerAt;
    // At a new sign-in, another device has rung for the old ones.
    if (lastAnswerAt == null) return const {};
    final due = remindersBetween(clockTimeOf(lastAnswerAt), clockTimeOf(now));
    return {for (final reminder in due) reminder.key};
  }

  /// True when home may have finished tasks of a list that the app doesn't have.
  bool hasOlder(String listId) => !_nextOlder.containsKey(listId) || _nextOlder[listId] != null;

  /// Loads finished tasks of a list from longer ago. The first pages can be ones
  /// that the app has already, so this goes on until something is new.
  Future<void> loadOlder(String listId) => _callHome(() async {
    var hasNew = false;
    while (!hasNew && hasOlder(listId)) {
      final page = await api.completed(listId, before: _nextOlder[listId]);
      for (final task in page.tasks) {
        if (_home.findTask(task.id) != null) continue;
        hasNew = true;
        _home.put(task);
      }
      _nextOlder[listId] = page.nextBefore;
    }
  });

  /// Changes some settings, by the names of the API. They don't wait like the
  /// changes to tasks, so this throws when home can't be reached.
  Future<void> changeSettings(Map<String, Object?> fields) async {
    settings = await api.changeSettings(fields);
    if (hasLoaded) await _saveState();
    _drawAgain();
  }

  /// Makes a list at the end. Returns its id.
  String addList(String title) {
    final listId = newId();
    _change(PendingKind.addList, listId, {'id': listId, 'title': title});
    return listId;
  }

  void renameList(TaskList list, String title) =>
      _change(PendingKind.changeList, list.id, {'title': title});

  void sortList(TaskList list, ListSort sort) =>
      _change(PendingKind.changeList, list.id, {'sort': sort.name});

  /// Lets the tasks of a list go to Habitica, or takes them out of it.
  void putInHabitica(TaskList list, {required bool isOn}) =>
      _change(PendingKind.changeList, list.id, {'is_in_habitica': isOn});

  void moveList(TaskList list, ListPlace place) =>
      _change(PendingKind.moveList, list.id, {'previous_id': place.previousId});

  void deleteList(TaskList list) => _change(PendingKind.deleteList, list.id);

  void clearCompleted(TaskList list) => _change(PendingKind.clearCompleted, list.id);

  /// Whether a task has a To Do or Daily of its own. A subtask is a part of one.
  bool isInHabitica(Task task) {
    final list = findList(task.listId);
    return habitica.isConnected && task.parentId == null && (list?.isInHabitica ?? false);
  }

  /// Makes a task on top of its list or parent. The names in [fields] are the
  /// API's. Returns its id.
  String addTask(String listId, Map<String, Object?> fields) {
    final taskId = newId();
    _change(PendingKind.addTask, taskId, {'id': taskId, 'list_id': listId, ...fields});
    return taskId;
  }

  /// Makes a task under [parent], after its other subtasks.
  void addSubtask(Task parent, String title) {
    final lastSubtask = subtasks(parent).lastOrNull;
    final taskId = addTask(parent.listId, {'title': title, 'parent_id': parent.id});
    if (lastSubtask == null) return;
    moveTask(
      taskId,
      TaskPlace(listId: parent.listId, parentId: parent.id, previousId: lastSubtask.id),
    );
  }

  void moveTask(String taskId, TaskPlace place) =>
      _change(PendingKind.moveTask, taskId, place.toJson());

  /// Moves a repeating task to its next date without finishing it.
  void skipTask(Task task) =>
      _change(PendingKind.skipTask, task.id, {'date': writeDay(task.date!)});

  /// Changes some fields of a task, by the names of the API.
  void changeTask(Task task, Map<String, Object?> fields) =>
      _change(PendingKind.changeTask, task.id, fields);

  /// Every tag that is on a task, by its name. Wall and wall are the same one.
  List<String> get knownTags {
    final tagsByName = <String, String>{};
    for (final task in _book.tasks) {
      for (final tag in task.tags) {
        tagsByName.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    final names = tagsByName.keys.toList()..sort();
    return [for (final name in names) tagsByName[name]!];
  }

  void setTags(Task task, List<String> tags) => changeTask(task, {'tags': tags});

  void setStarred(Task task, bool isStarred) => changeTask(task, {'starred': isStarred});

  Undo completeTask(Task task) {
    final date = task.date;
    final change = _change(PendingKind.completeTask, task.id, {
      'date': date == null ? null : writeDay(date),
    });
    return () => unawaited(_undo(change, () => _reopenFinished(change)));
  }

  /// Finishes a task that a reminder or the widget showed with this [date]. Does
  /// nothing when it was finished, moved on or deleted meanwhile.
  void completeShownTask(String taskId, DateTime? date) {
    final task = findTask(taskId);
    if (task == null || task.isCompleted || task.date != date) return;
    if (!isMovingOn(task)) completeTask(task);
  }

  /// Opens what a change finished. Without an answer to that change, the outbox puts
  /// in the right task later.
  void _reopenFinished(PendingChange change) =>
      _change(PendingKind.reopenTask, change.finishedId, {'undoes': change.key});

  void reopenTask(Task task) => _change(PendingKind.reopenTask, task.id);

  Undo deleteTask(Task task) {
    final change = _change(PendingKind.deleteTask, task.id);
    return () => unawaited(_undo(change, () => _change(PendingKind.restoreTask, task.id)));
  }

  /// Takes a change back, or makes the [opposite] one when home may have it.
  Future<void> _undo(PendingChange change, void Function() opposite) async {
    if (_outbox.takeBack(change)) {
      unawaited(_saveOutbox());
    } else {
      // It may be on its way, and its answer says what to undo.
      await _lastCall;
      opposite();
    }
    _drawAgain();
  }

  /// Shows a change at once, and sends it.
  PendingChange _change(
    PendingKind kind,
    String targetId, [
    Map<String, Object?> fields = const {},
  ]) {
    final change = PendingChange(kind, targetId, fields: fields, madeAt: _now().toUtc());
    _outbox.add(change);
    _drawAgain();
    unawaited(_saveOutbox());
    unawaited(refresh());
    return change;
  }

  /// What home said about changes that it won't take. Each is given once.
  List<String> takeRefusals() {
    final refusals = [..._refusals];
    _refusals.clear();
    return refusals;
  }

  /// Runs [call] after all that were asked for before.
  Future<void> _callHome(Future<void> Function() call) =>
      // An error that nothing expected must not stop the calls after it.
      _lastCall = _lastCall.catchError((Object _) {}).then((_) => _callHomeNow(call));

  Future<void> _callHomeNow(Future<void> Function() call) async {
    if (_isClosed) return;
    try {
      await call();
      cantReachHome = false;
    } on SignInAgain {
      // The sign-in screen comes by itself.
    } on NotHome {
      cantReachHome = true;
    } on TasksRefused {
      cantReachHome = true;
    }
    _drawAgain();
  }

  void _drawAgain() {
    _drawn = null;
    if (!_isClosed) notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    _live?.stop();
    super.dispose();
  }
}
