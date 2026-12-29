import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:kevintasks/data/app_log.dart';
import 'package:kevintasks/data/habitica.dart';
import 'package:kevintasks/data/http_tasks_api.dart';
import 'package:kevintasks/data/tasks_api.dart';

import 'scripted_http.dart';

/// A login that is always there.
class _KeptLogin implements Login {
  @override
  Future<String> token() async => 'token';

  @override
  Future<String> renew() async => 'token';

  @override
  void dropToken(String refusedToken) {}

  @override
  Future<bool> hasLogin() async => true;

  @override
  Future<void> signOut() async {}

  @override
  Future<void> forget() async {}
}

String _example(String name) => File('../shared/api/examples/$name.json').readAsStringSync();

typedef _Call = Future<Object?> Function();

void main() {
  late ScriptedHttp http;
  late HttpTasksApi api;

  setUp(() {
    http = ScriptedHttp();
    api = HttpTasksApi(
      KevinSession(
        http: http,
        login: _KeptLogin(),
        kevinAddress: 'https://kevin.example.com',
        serviceAddress: 'https://tasks.example.com',
      ),
    );
  });

  /// Makes a call, answers with an example and checks what went out.
  Future<void> check(String example, String request, _Call call, {Object? body}) async {
    http.answer(200, _example(example));
    await call();

    final sent = http.sent.last;
    final [method, path] = request.split(' ');
    expect((sent.method, '${sent.url}'), (method, 'https://tasks.example.com$path'));
    expect(sent.body == null ? null : jsonDecode(sent.body!), body, reason: request);
    // These do no harm when they are sent twice.
    final needsNoKey =
        path == '/v1/settings' || path.startsWith('/v1/google/') || path.startsWith('/v1/habitica');
    final hasKey = method != 'GET' && !needsNoKey;
    expect(sent.headers['Idempotency-Key'], hasKey ? 'k' : null, reason: request);
  }

  test('an answer without a person is refused in words', () async {
    http.answer(200, '{}');

    await expectLater(api.me(), throwsA(isA<TasksRefused>()));
  });

  test('home says which client it has at Google', () async {
    http.answer(200, '{"user": {"id": "a", "name": "Alex"}, "google_client_id": "client"}');
    expect(await api.googleClientId(), 'client');

    // An older server says nothing about it.
    http.answer(200, '{"user": {"id": "a", "name": "Alex"}}');
    expect(await api.googleClientId(), isNull);
  });

  test('the calls that read', () async {
    await check('Me', 'GET /v1/me', api.me);
    await check('Connection', 'GET /v1/connection', api.connection);
    await check('ZoneList', 'GET /v1/zones', api.zones);
    await check('Me', 'GET /v1/me', api.googleClientId);
    await check(
      'GoogleAccess',
      'POST /v1/google/access',
      () => api.googleAccessToken('code'),
      body: {'code': 'code'},
    );
    await check(
      'GoogleLists',
      'POST /v1/google/lists',
      () => api.googleLists('token'),
      body: {'access_token': 'token'},
    );
    await check(
      'GoogleImportReport',
      'POST /v1/google/import',
      () => api.importGoogleList('token', 'home'),
      body: {'access_token': 'token', 'google_list_id': 'home'},
    );
    await check('Changes', 'GET /v1/sync', () => api.sync(null));
    await check('Changes', 'GET /v1/sync?cursor=7', () => api.sync('7'));
    await check('Completed', 'GET /v1/completed?list_id=a', () => api.completed('a'));
    await check(
      'Completed',
      'GET /v1/completed?list_id=a&before=5.b',
      () => api.completed('a', before: '5.b'),
    );
  });

  test('the calls about Habitica', () async {
    const login = HabiticaLogin(userId: 'u', apiToken: 't');
    final fields = {'user_id': 'u', 'api_token': 't'}, list = {'new_tasks_list_id': 'a'};
    await check('Habitica', 'GET /v1/habitica', api.habitica);
    await check(
      'HabiticaLogin',
      'POST /v1/habitica/login',
      () => api.logInToHabitica(const HabiticaPassword(username: 'alex', password: 'p')),
      body: {'username': 'alex', 'password': 'p'},
    );
    await check(
      'HabiticaCheck',
      'POST /v1/habitica/check',
      () => api.checkHabitica(login),
      body: fields,
    );
    await check(
      'Habitica',
      'PUT /v1/habitica',
      () => api.connectHabitica(login, 'a'),
      body: {...fields, ...list},
    );
    await check('Habitica', 'PATCH /v1/habitica', () => api.changeHabiticaList('a'), body: list);
    await check(
      'Habitica',
      'POST /v1/habitica/missing',
      () => api.answerMissing(MissingAnswer.sendAgain),
      body: {'action': 'send_again'},
    );
    await check(
      'Done',
      'DELETE /v1/habitica',
      () => api.disconnectHabitica(deletesThere: true),
      body: {'deletes_in_habitica': true},
    );
  });

  test('the calls about Habits', () async {
    const habits = '/v1/habitica/habits', fields = {'title': 'Drink water'};
    await check('Habits', 'GET $habits', api.habits);
    await check('Habit', 'POST $habits', () => api.addHabit(fields), body: fields);
    await check('Habit', 'PATCH $habits/a', () => api.changeHabit('a', fields), body: fields);
    await check('Done', 'DELETE $habits/a', () => api.deleteHabit('a'));
    for (final (isPlus, direction) in [(true, 'up'), (false, 'down')]) {
      await check(
        'Habitica',
        'POST $habits/a/score',
        () => api.scoreHabit('a', isPlus: isPlus),
        body: {'direction': direction},
      );
    }
  });

  test('the calls that change settings and lists', () async {
    final zone = {'time_zone': 'UTC'}, sort = {'sort': 'date'}, id = {'id': 'a'};
    await check('Settings', 'PUT /v1/settings', () => api.changeSettings(zone), body: zone);
    await check('List', 'POST /v1/lists', () => api.addList(id, key: 'k'), body: id);
    await check('List', 'PATCH /v1/lists/a', () => api.changeList('a', sort, key: 'k'), body: sort);
    await check(
      'List',
      'POST /v1/lists/a/move',
      () => api.moveList('a', null, key: 'k'),
      body: {'previous_id': null},
    );
    await check('Done', 'DELETE /v1/lists/a', () => api.deleteList('a', key: 'k'));
    await check(
      'Cleared',
      'POST /v1/lists/a/clear-completed',
      () => api.clearCompleted('a', key: 'k'),
    );
  });

  test('the calls that change tasks', () async {
    const place = TaskPlace(listId: 'groceries', previousId: 'milk');
    final date = DateTime.utc(2027, 1, 4);
    final id = {'id': 'b'}, star = {'starred': true};
    await check('Task', 'POST /v1/tasks', () => api.addTask(id, key: 'k'), body: id);
    await check('Task', 'PATCH /v1/tasks/b', () => api.changeTask('b', star, key: 'k'), body: star);
    await check(
      'Task',
      'POST /v1/tasks/b/move',
      () => api.moveTask('b', place, key: 'k'),
      body: {'list_id': 'groceries', 'parent_id': null, 'previous_id': 'milk'},
    );
    await check(
      'Tasks',
      'POST /v1/tasks/b/complete',
      () => api.completeTask('b', null, finishedAt: DateTime.utc(2027, 1, 4, 18), key: 'k'),
      body: {'date': null, 'finished_at': '2027-01-04T18:00:00Z'},
    );
    await check(
      'Tasks',
      'POST /v1/tasks/b/skip',
      () => api.skipTask('b', date, key: 'k'),
      body: {'date': '2027-01-04'},
    );
    await check('Tasks', 'POST /v1/tasks/b/reopen', () => api.reopenTask('b', key: 'k'));
    await check('Tasks', 'POST /v1/tasks/b/restore', () => api.restoreTask('b', key: 'k'));
    await check('Done', 'DELETE /v1/tasks/b', () => api.deleteTask('b', key: 'k'));
  });

  Future<TasksRefused> refusalOf(int status, String body) async {
    http.answer(status, body);
    try {
      await api.deleteTask('a', key: 'k');
    } on TasksRefused catch (refusal) {
      return refusal;
    }
    fail('Home took it.');
  }

  test('a refusal carries the words of home, and what the app can do', () async {
    final needsDate = await refusalOf(409, _example('Error'));
    expect((needsDate.message, needsDate.code), ('A time needs a date.', 'needs_date'));
    expect((needsDate.isTemporary, needsDate.isMissing), (false, false));

    expect((await refusalOf(404, '{"error": "not found"}')).isMissing, isTrue);
    expect((await refusalOf(500, '{"error": "Something went wrong."}')).isTemporary, isTrue);
  });

  test("a proxy's error page counts as not home", () async {
    http.answer(502, '<html>');

    await expectLater(api.connection(), throwsA(isA<NotHome>()));
  });

  test('an answer with a missing field is an error to show', () async {
    http.answer(200, '{"tls_group": "X25519MLKEM768"}');

    await expectLater(api.connection(), throwsA(isA<TasksRefused>()));
  });

  test('the live connection says what the app has seen', () async {
    http.answerStream(HomeStream(200, const Stream.empty(), () {}));
    await api.openLive('41');

    expect(http.sent.last.url.path, '/v1/live');
    expect(http.sent.last.headers['Last-Event-ID'], '41');
  });

  test('no id and no words go in the log', () async {
    http.answer(200, _example('Task'));
    await api.changeTask('secret-id', {'title': 'Secret words'}, key: 'k');

    expect(AppLog.instance.lines.last, endsWith('call method=PATCH path=/v1/tasks status=200'));
  });
}
