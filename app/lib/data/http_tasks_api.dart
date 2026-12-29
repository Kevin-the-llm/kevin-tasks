// The real TasksApi: HTTPS to the tasks service with Kevin's login.
import 'dart:convert';

import 'package:kevin_sign_in/kevin_sign_in.dart';

import 'app_log.dart';
import 'days.dart';
import 'debug_report.dart';
import 'google_import.dart';
import 'habitica.dart';
import 'habits.dart';
import 'models.dart';
import 'tasks_api.dart';

/// Google hands over a hundred tasks at a time, so a long list takes a while.
const _googleTimeout = Duration(minutes: 2);

class HttpTasksApi implements TasksApi {
  HttpTasksApi(this.session);

  final KevinSession session;

  @override
  Future<Person> me() =>
      _call('GET', '/v1/me', (answer) => Person.fromJson(answer['user'] as Map<String, Object?>));

  @override
  Future<Connection> connection() => _call('GET', '/v1/connection', Connection.fromJson);

  @override
  Future<TaskSettings> changeSettings(Map<String, Object?> fields) =>
      _call('PUT', '/v1/settings', TaskSettings.fromJson, body: fields);

  @override
  Future<List<String>> zones() =>
      _call('GET', '/v1/zones', (answer) => (answer['zones'] as List).cast<String>().toList());

  @override
  Future<Changes> sync(String? cursor) {
    final since = cursor == null ? '' : '?cursor=$cursor';
    return _call('GET', '/v1/sync$since', Changes.fromJson);
  }

  @override
  OpenLive get openLive => _openLive;

  Future<HomeStream> _openLive(String? lastId) =>
      session.openStream('/v1/live', headers: {'Last-Event-ID': ?lastId});

  @override
  Future<TaskList> addList(Map<String, Object?> fields, {required String key}) =>
      _call('POST', '/v1/lists', TaskList.fromJson, body: fields, key: key);

  @override
  Future<TaskList> changeList(String listId, Map<String, Object?> fields, {required String key}) =>
      _call('PATCH', '/v1/lists/$listId', TaskList.fromJson, body: fields, key: key);

  @override
  Future<TaskList> moveList(String listId, String? previousId, {required String key}) => _call(
    'POST',
    '/v1/lists/$listId/move',
    TaskList.fromJson,
    body: {'previous_id': previousId},
    key: key,
  );

  @override
  Future<void> deleteList(String listId, {required String key}) =>
      _call('DELETE', '/v1/lists/$listId', (_) {}, key: key);

  @override
  Future<int> clearCompleted(String listId, {required String key}) => _call(
    'POST',
    '/v1/lists/$listId/clear-completed',
    (answer) => answer['deleted_count'] as int,
    key: key,
  );

  @override
  Future<Task> addTask(Map<String, Object?> fields, {required String key}) =>
      _call('POST', '/v1/tasks', Task.fromJson, body: fields, key: key);

  @override
  Future<Task> changeTask(String taskId, Map<String, Object?> fields, {required String key}) =>
      _call('PATCH', '/v1/tasks/$taskId', Task.fromJson, body: fields, key: key);

  @override
  Future<Task> moveTask(String taskId, TaskPlace place, {required String key}) =>
      _call('POST', '/v1/tasks/$taskId/move', Task.fromJson, body: place.toJson(), key: key);

  @override
  Future<List<Task>> completeTask(
    String taskId,
    DateTime? date, {
    required DateTime finishedAt,
    required String key,
  }) => _changeTasks(
    taskId,
    'complete',
    key,
    body: {..._onDate(date), 'finished_at': writeMoment(finishedAt)},
  );

  @override
  Future<List<Task>> skipTask(String taskId, DateTime date, {required String key}) =>
      _changeTasks(taskId, 'skip', key, body: _onDate(date));

  @override
  Future<List<Task>> reopenTask(String taskId, {required String key}) =>
      _changeTasks(taskId, 'reopen', key);

  @override
  Future<List<Task>> restoreTask(String taskId, {required String key}) =>
      _changeTasks(taskId, 'restore', key);

  Map<String, Object?> _onDate(DateTime? date) => {'date': date == null ? null : writeDay(date)};

  Future<List<Task>> _changeTasks(String taskId, String action, String key, {Object? body}) =>
      _call('POST', '/v1/tasks/$taskId/$action', _readTasks, body: body, key: key);

  List<Task> _readTasks(Map<String, Object?> answer) => readList(answer['tasks'], Task.fromJson);

  @override
  Future<void> deleteTask(String taskId, {required String key}) =>
      _call('DELETE', '/v1/tasks/$taskId', (_) {}, key: key);

  @override
  Future<CompletedPage> completed(String listId, {String? before}) {
    final query = Uri(queryParameters: {'list_id': listId, 'before': ?before}).query;
    return _call('GET', '/v1/completed?$query', CompletedPage.fromJson);
  }

  @override
  Future<String?> googleClientId() =>
      _call('GET', '/v1/me', (answer) => answer['google_client_id'] as String?);

  @override
  Future<String> googleAccessToken(String code) => _call(
    'POST',
    '/v1/google/access',
    (answer) => answer['access_token'] as String,
    body: {'code': code},
  );

  @override
  Future<List<GoogleList>> googleLists(String accessToken) => _call(
    'POST',
    '/v1/google/lists',
    (answer) => readList(answer['lists'], GoogleList.fromJson),
    body: {'access_token': accessToken},
    timeout: _googleTimeout,
  );

  @override
  Future<GoogleImportReport> importGoogleList(String accessToken, String googleListId) => _call(
    'POST',
    '/v1/google/import',
    GoogleImportReport.fromJson,
    body: {'access_token': accessToken, 'google_list_id': googleListId},
    timeout: _googleTimeout,
  );

  @override
  Future<Habitica> habitica() => _call('GET', '/v1/habitica', Habitica.fromJson);

  @override
  Future<HabiticaLogin> logInToHabitica(HabiticaPassword password) =>
      _call('POST', '/v1/habitica/login', HabiticaLogin.fromJson, body: password.toJson());

  @override
  Future<HabiticaCheck> checkHabitica(HabiticaLogin login) =>
      _call('POST', '/v1/habitica/check', HabiticaCheck.fromJson, body: login.toJson());

  @override
  Future<Habitica> connectHabitica(HabiticaLogin login, String newTasksListId) => _call(
    'PUT',
    '/v1/habitica',
    Habitica.fromJson,
    body: {...login.toJson(), 'new_tasks_list_id': newTasksListId},
  );

  @override
  Future<Habitica> changeHabiticaList(String newTasksListId) => _call(
    'PATCH',
    '/v1/habitica',
    Habitica.fromJson,
    body: {'new_tasks_list_id': newTasksListId},
  );

  @override
  Future<Habitica> answerMissing(MissingAnswer answer) =>
      _call('POST', '/v1/habitica/missing', Habitica.fromJson, body: {'action': answer.apiName});

  @override
  Future<void> disconnectHabitica({required bool deletesThere}) =>
      _call('DELETE', '/v1/habitica', (_) {}, body: {'deletes_in_habitica': deletesThere});

  @override
  Future<List<Habit>> habits() =>
      _call('GET', '/v1/habitica/habits', (answer) => readList(answer['habits'], Habit.fromJson));

  @override
  Future<Habit> addHabit(Map<String, Object?> fields) =>
      _call('POST', '/v1/habitica/habits', Habit.fromJson, body: fields);

  @override
  Future<Habit> changeHabit(String habitId, Map<String, Object?> fields) =>
      _call('PATCH', '/v1/habitica/habits/$habitId', Habit.fromJson, body: fields);

  @override
  Future<void> deleteHabit(String habitId) =>
      _call('DELETE', '/v1/habitica/habits/$habitId', (_) {});

  @override
  Future<Habitica> scoreHabit(String habitId, {required bool isPlus}) => _call(
    'POST',
    '/v1/habitica/habits/$habitId/score',
    Habitica.fromJson,
    body: {'direction': isPlus ? 'up' : 'down'},
  );

  @override
  Future<void> sendDebugReport(NewDebugReport report) =>
      _call('POST', '/v1/debug-reports', (_) {}, body: report.toJson());

  /// Makes one call and reads its JSON answer with [read].
  Future<T> _call<T>(
    String method,
    String path,
    T Function(Map<String, Object?>) read, {
    Object? body,
    String? key,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final response = await _send(method, path, body, key, timeout);
    final answer = _readAnswer(response);
    const notReadable = TasksRefused(
      "This app and the tasks server don't fit together. Update both.",
    );
    try {
      return read(answer);
    } on TypeError {
      // A field is missing or of another type, in a much older or newer server.
      throw notReadable;
    } on FormatException {
      // The same for a day or a moment.
      throw notReadable;
    }
  }

  Future<HomeResponse> _send(
    String method,
    String path,
    Object? body,
    String? key,
    Duration timeout,
  ) async {
    // Without what follows, which can be an id.
    final facts = {'method': method, 'path': '/${Uri.parse(path).pathSegments.take(2).join('/')}'};
    try {
      final response = await session.send(
        method,
        path,
        body: body,
        headers: {'Accept': 'application/json', 'Idempotency-Key': ?key},
        timeout: timeout,
      );
      logEvent('call', {...facts, 'status': response.status});
      return response;
    } on NotHome catch (error) {
      logEvent('call', {...facts, 'failed': error.runtimeType});
      rethrow;
    }
  }

  Map<String, Object?> _readAnswer(HomeResponse response) {
    final Object? answer;
    try {
      answer = jsonDecode(response.body);
    } on FormatException {
      // Not the tasks service: a proxy's or a sign-in page's HTML.
      throw const NotHome();
    }
    if (answer is! Map<String, Object?>) throw const NotHome();
    if (response.status < 400) return answer;
    throw TasksRefused(
      answer['error'] as String? ?? "That didn't work. Try again.",
      code: answer['code'] as String?,
      isTemporary: response.status >= 500,
      isMissing: response.status == 404,
    );
  }
}
