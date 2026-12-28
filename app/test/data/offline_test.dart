// The app away from home: what waits, what is kept, and what happens back home.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';

DateTime _now() => DateTime.utc(2027, 1, 4, 12);

/// A home whose answers can get lost on the way. Like the real one, it does each
/// key only once.
class _ForgetfulHome extends FakeTasksApi {
  _ForgetfulHome() : super(now: _now);

  bool losesAnswers = false;
  final keys = <String>[];
  final _answers = <String, List<Task>>{};

  /// Holds back what changed until it completes. Null answers at once.
  Completer<void>? holdsSync;

  @override
  Future<Changes> sync(String? cursor) async {
    final answer = await super.sync(cursor);
    await holdsSync?.future;
    return answer;
  }

  @override
  Future<List<Task>> completeTask(
    String taskId,
    DateTime? date, {
    required DateTime finishedAt,
    required String key,
  }) async {
    keys.add(key);
    final answer = _answers[key] ??= await super.completeTask(
      taskId,
      date,
      finishedAt: finishedAt,
      key: key,
    );
    if (losesAnswers) throw const NotHome();
    return answer;
  }
}

void main() {
  late _ForgetfulHome home;
  late MemorySealedBox box;
  late TasksData data;

  /// Starts the app with what the phone has kept.
  Future<TasksData> startApp() async {
    final newData = TasksData(home, now: _now, cache: TasksCache(box));
    await newData.start();
    return newData;
  }

  setUp(() async {
    home = _ForgetfulHome();
    box = MemorySealedBox();
    data = await startApp();
  });

  tearDown(() => data.dispose());

  Task find(String taskId) => data.findTask(taskId)!;

  test('a parent and its subtask from away both get home', () async {
    home.isAway = true;
    final parentId = data.addTask('demo-tasks', {'title': 'Party'});
    data.addSubtask(find(parentId), 'Cake');
    data.addSubtask(find(parentId), 'Candles');
    await data.refresh();
    expect(data.cantReachHome, isTrue);
    expect(data.waitingCount, 4);
    expect([for (final task in data.subtasks(find(parentId))) task.title], ['Cake', 'Candles']);

    home.isAway = false;
    await data.refresh();
    expect(data.waitingCount, 0);
    expect(home.book.findTask(parentId)!.title, 'Party');
    final subtasks = home.book.subtasks(parentId);
    expect([for (final task in subtasks) task.title], ['Cake', 'Candles']);
  });

  test('a change whose answer got lost is sent again with the same key', () async {
    home.losesAnswers = true;
    data.completeTask(find('demo-plants'));
    await data.refresh();
    expect(data.isMovingOn(find('demo-plants')), isTrue);

    home.losesAnswers = false;
    await data.refresh();
    expect(home.keys.length, greaterThan(1));
    expect(home.keys.toSet(), hasLength(1));
    expect(data.isMovingOn(find('demo-plants')), isFalse);
    expect(find('demo-plants').date, DateTime.utc(2027, 1, 7));
    expect(data.completedTasks('demo-tasks'), hasLength(1));
  });

  test('a change to a task that another device deleted is dropped with a word', () async {
    home.isAway = true;
    data.changeTask(find('demo-form'), {'title': 'Send both forms'});
    data.setStarred(find('demo-trip'), false);
    await data.refresh();
    home.book.deleteTask('demo-form');
    home.isAway = false;
    await data.refresh();

    expect(data.takeRefusals(), ['That was deleted on another device.']);
    expect(data.findTask('demo-form'), isNull);
    expect(data.waitingCount, 0);
    expect(home.book.findTask('demo-trip')!.isStarred, isFalse);
  });

  test('what needs a dropped task goes with it, and is told once', () async {
    home.isAway = true;
    final parentId = data.addTask('demo-groceries', {'title': 'Party'});
    data.addSubtask(find(parentId), 'Cake');
    await data.refresh();
    home.book.deleteList('demo-groceries');
    home.isAway = false;
    await data.refresh();

    expect(data.takeRefusals(), hasLength(1));
    expect(data.waitingCount, 0);
    expect(data.findTask(parentId), isNull);
  });

  test('a restart away from home shows everything, and sends it later', () async {
    home.isAway = true;
    data.changeTask(find('demo-form'), {'title': 'Send both forms'});
    final taskId = data.addTask('demo-tasks', {'title': 'Call Ana'});
    data.completeTask(find('demo-plants'));
    await data.refresh();
    data.dispose();

    data = await startApp();
    expect(data.hasLoaded, isTrue);
    expect(data.waitingCount, 3);
    expect(find('demo-form').title, 'Send both forms');
    expect(find(taskId).title, 'Call Ana');
    expect(data.isMovingOn(find('demo-plants')), isTrue);
    expect(data.defaultList!.title, 'My Tasks');

    home.isAway = false;
    await data.refresh();
    expect(data.waitingCount, 0);
    expect(home.book.findTask('demo-form')!.title, 'Send both forms');
    expect(home.book.findTask('demo-plants')!.date, DateTime.utc(2027, 1, 7));
    expect(await TasksCache(box).readOutbox(), isEmpty);
  });

  test('a change that was taken back is not sent after a restart', () async {
    home.isAway = true;
    final undo = data.deleteTask(find('demo-form'));
    undo();
    await data.refresh();
    data.dispose();

    home.isAway = false;
    data = await startApp();
    expect(home.book.findTask('demo-form'), isNotNull);
  });

  test('files that can not be read count as missing', () async {
    box.files['state'] = '{"cursor": 5}';
    box.files['outbox'] = 'not JSON';
    home.isAway = true;
    data.dispose();
    data = await startApp();
    expect(data.hasLoaded, isFalse);

    home.isAway = false;
    await data.refresh();
    expect(data.lists, hasLength(2));
  });

  test('someone else who signs in finds nothing', () async {
    final cache = TasksCache(box);
    await cache.openFor('alex@example.com');
    expect(box.files.keys, ['owner']);
    await cache.writeOutbox(const []);
    await box.write('state', '{}');

    await cache.openFor('alex@example.com');
    expect(box.files, contains('state'));
    await cache.openFor('sam@example.com');
    expect(box.files, isNot(contains('state')));
  });

  test('after a sign-out nothing is written any more', () async {
    final cache = TasksCache(box);
    final state = (await cache.readState())!;
    await cache.clear();
    await cache.writeState(state);
    expect(box.files, isEmpty);
  });

  test('an answer that comes after someone else signed in is not kept', () async {
    final slowData = await startApp();
    home.holdsSync = Completer();
    home.book.changeTask('demo-trip', {'title': 'Party'}, _now());
    final refresh = slowData.refresh();
    await pumpEventQueue();
    slowData.dispose();
    await TasksCache(box).openFor('sam@example.com');
    home.holdsSync!.complete();
    await refresh;
    expect(box.files.keys, ['owner']);
  });

  test('the copy is the JSON of the API', () async {
    final state = jsonDecode(box.files['state']!) as Map<String, Object?>;
    expect(state.keys, ['cursor', 'settings', 'lists', 'tasks']);
  });
}
