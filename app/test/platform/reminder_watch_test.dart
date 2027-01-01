// When reminders are planned, and what an open page and Android do with them.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/channel.dart';
import 'package:kevintasks/platform/reminder_watch.dart';
import 'package:kevintasks/platform/taps.dart';

DateTime _noon() => DateTime(2027, 1, 4, 12);

/// Keeps what was planned.
class _RecordingRinger implements Ringer {
  final plans = <List<PlannedReminder>>[];
  Set<String> validKeys = const {};
  bool isFull = false;

  @override
  Future<void> plan(List<PlannedReminder> reminders, Set<String> validKeys) async {
    if (isFull) throw Exception('No space left');
    plans.add(reminders);
    this.validKeys = validKeys;
  }

  List<String> get titles => [for (final reminder in plans.last) reminder.title];
}

PlannedReminder _makeReminder(String title, DateTime at) => PlannedReminder(
  key: '$title $at',
  at: at,
  taskId: title,
  date: null,
  title: title,
  text: 'Today, in My Tasks',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('planning', () {
    late FakeTasksApi home;
    late TasksData data;
    late _RecordingRinger ringer;
    late ReminderWatch watch;

    setUp(() {
      home = FakeTasksApi(now: _noon);
      data = TasksData(home, now: _noon);
      ringer = _RecordingRinger();
      watch = ReminderWatch(data, ringer);
    });

    tearDown(() {
      watch.stop();
      data.dispose();
    });

    test('goes again when a reminder changes, and only then', () async {
      expect(ringer.plans, isEmpty, reason: 'nothing is loaded yet');
      await data.start();
      expect(ringer.titles, contains('Water the plants'));
      final reminder = ringer.plans.last.firstWhere((it) => it.taskId == 'demo-plants');
      expect(reminder.text, 'Today, in My Tasks');
      expect(reminder.toJson()['at'], '2027-01-04T18:00:00');
      final planCount = ringer.plans.length;

      data.setStarred(data.findTask('demo-form')!, true);
      expect(ringer.plans, hasLength(planCount));
      data.changeTask(data.findTask('demo-plants')!, {'title': 'Water the garden'});
      expect(ringer.titles, contains('Water the garden'));
    });

    test('takes the notice of a task away that was finished on another device', () async {
      await data.start();
      const key = 'demo-plants date 2027-01-04T18:00:00';
      expect(ringer.validKeys, contains(key));
      home.book.completeTask('demo-plants', data.today, now: _noon(), today: data.today);
      await data.refresh();
      expect(ringer.validKeys, isNot(contains(key)));
    });

    test('is tried again when the phone could not keep it', () async {
      ringer.isFull = true;
      await data.start();
      await pumpEventQueue();
      expect(ringer.plans, isEmpty);
      ringer.isFull = false;
      await watch.plan();
      expect(ringer.titles, contains('Water the plants'));
    });
  });

  group('a reminder that was due before the phone heard of it', () {
    late DateTime now;
    late MemorySealedBox box;
    late FakeTasksApi home;
    late TasksData data;
    late _RecordingRinger ringer;
    late ReminderWatch watch;

    Future<void> startApp() async {
      data = TasksData(home, now: () => now, cache: TasksCache(box));
      ringer = _RecordingRinger();
      watch = ReminderWatch(data, ringer);
      await data.start();
    }

    void stopApp() {
      watch.stop();
      data.dispose();
    }

    setUp(() async {
      now = _noon();
      box = MemorySealedBox();
      home = FakeTasksApi(now: () => now);
      await startApp();
    });

    tearDown(() => stopApp());

    void addAtHome(String title, {String? time}) {
      final task = Task(
        id: title,
        listId: 'demo-tasks',
        title: title,
        date: dayOf(_noon()),
        time: time,
      );
      home.book.replaceTasks({task.id}, [task]);
    }

    test('still rings, also when the app was closed in between', () async {
      stopApp();
      addAtHome('Call the dentist', time: '12:10');
      now = now.add(const Duration(minutes: 15));
      await startApp();
      expect(ringer.titles, contains('Call the dentist'));
    });

    test('stays quiet when its time had passed before the task was made', () async {
      addAtHome('Buy milk', time: '09:00');
      now = now.add(const Duration(minutes: 15));
      await data.refresh();
      expect(ringer.titles, isNot(contains('Buy milk')));
    });

    test('stays quiet for a task that was added on this phone', () async {
      home.isAway = true;
      now = now.add(const Duration(hours: 2));
      data.addTask('demo-tasks', {'title': 'Buy milk', 'date': '2027-01-04', 'time': '13:00'});
      await data.refresh();
      home.isAway = false;
      await data.refresh();
      expect(data.waitingCount, 0);
      expect(ringer.titles, isNot(contains('Buy milk')));
    });
  });

  group('an open page', () {
    late DateTime now;
    late PageRinger ringer;

    setUp(() {
      now = _noon();
      ringer = PageRinger(now: () => now);
    });

    Future<void> pass(WidgetTester tester, Duration time) async {
      now = now.add(time);
      await tester.pump(time);
    }

    testWidgets('rings once when it is time, and again after a snooze', (tester) async {
      final reminder = _makeReminder('Plants', DateTime.utc(2027, 1, 4, 12, 30));
      await ringer.plan([reminder], {reminder.key});
      expect(ringer.shown, isEmpty);
      await pass(tester, const Duration(minutes: 30));
      expect(ringer.shown, [reminder]);

      ringer.snooze(reminder);
      await ringer.plan([reminder], {reminder.key});
      expect(ringer.shown, isEmpty);
      await pass(tester, const Duration(hours: 1));
      expect(ringer.shown, [reminder]);
      ringer.dispose();
    });

    testWidgets('follows the clock when it changes, like in another time zone', (tester) async {
      final reminder = _makeReminder('Plants', DateTime.utc(2027, 1, 4, 18));
      await ringer.plan([reminder], {reminder.key});
      now = DateTime(2027, 1, 4, 18);
      await tester.pump(const Duration(minutes: 1));
      expect(ringer.shown, [reminder]);
      ringer.dispose();
    });

    testWidgets('takes a reminder away when its task is finished', (tester) async {
      final reminder = _makeReminder('Plants', DateTime.utc(2027, 1, 4, 12));
      await ringer.plan([reminder], {reminder.key});
      expect(ringer.shown, [reminder]);
      await ringer.plan(const [], const {});
      expect(ringer.shown, isEmpty);
      ringer.dispose();
    });
  });

  test('Done on a phone is kept as a change before Android forgets it', () async {
    final calls = <String>[];
    final cache = TasksCache(MemorySealedBox());
    final home = FakeTasksApi(now: _noon)..isAway = true;
    // What the phone kept from the last time, when home could be reached.
    final before = TasksData(
      FakeTasksApi(now: _noon),
      now: _noon,
      cache: cache,
    );
    await before.start();
    before.dispose();

    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(platformChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'readTaps') {
        return jsonEncode([
          {'id': 'tap1', 'task_id': 'demo-plants', 'date': '2027-01-04'},
        ]);
      }
      expect(call.arguments, {
        'ids': ['tap1'],
      });
      expect(await cache.readOutbox(), hasLength(1));
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));

    final data = TasksData(home, now: _noon, cache: cache);
    addTearDown(data.dispose);
    await takeTaps(data);
    expect(calls, ['readTaps', 'forgetTaps']);
    expect(data.isMovingOn(data.findTask('demo-plants')!), isTrue);
  });

  test('taps that can not be read do not stop the app', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
    final data = TasksData(FakeTasksApi(now: _noon), now: _noon);
    addTearDown(data.dispose);

    messenger.setMockMethodCallHandler(
      platformChannel,
      (_) async => throw PlatformException(code: 'failed'),
    );
    await takeTaps(data);
    for (final brokenText in ['not JSON', '[{}]']) {
      messenger.setMockMethodCallHandler(platformChannel, (_) async => brokenText);
      await takeTaps(data);
    }
  });
}
