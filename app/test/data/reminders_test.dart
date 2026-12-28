// What the person is reminded of, and when.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/reminders.dart';
import 'package:kevintasks/data/tasks_data.dart';

/// Reminds of a day at 09:00.
const _settings = TaskSettings();
const _withoutDayReminders = TaskSettings(remindsWithoutTime: false);

DateTime _now() => DateTime(2027, 1, 4, 12);

Task _makeTask({DateTime? date, String? time, DateTime? deadline, DateTime? completedAt}) => Task(
  id: 'plants',
  listId: 'home',
  title: 'Water the plants',
  date: date,
  time: time,
  deadline: deadline,
  completedAt: completedAt,
);

List<String> _keysOf(Task task, [TaskSettings settings = _settings]) => [
  for (final reminder in remindersOf(task, settings)) reminder.key,
];

void main() {
  final monday = DateTime.utc(2027, 1, 4), friday = DateTime.utc(2027, 1, 8);

  test('a date reminds at its time', () {
    expect(_keysOf(_makeTask(date: monday, time: '18:00')), ['plants date 2027-01-04T18:00:00']);
  });

  test('a date without a time reminds at the time of the settings, if it may', () {
    final task = _makeTask(date: monday);
    expect(_keysOf(task), ['plants date 2027-01-04T09:00:00']);
    expect(_keysOf(task, const TaskSettings(dayReminderTime: '07:30')), [
      'plants date 2027-01-04T07:30:00',
    ]);
    expect(_keysOf(task, _withoutDayReminders), isEmpty);
  });

  test('a deadline reminds in the morning, also when tasks without a time do not', () {
    final task = _makeTask(date: monday, time: '18:00', deadline: friday);
    const both = ['plants date 2027-01-04T18:00:00', 'plants deadline 2027-01-08T09:00:00'];
    expect(_keysOf(task), both);
    expect(_keysOf(task, _withoutDayReminders), both);
  });

  test('a finished task and one without days have none', () {
    expect(_keysOf(_makeTask()), isEmpty);
    expect(_keysOf(_makeTask(date: monday, deadline: friday, completedAt: monday)), isEmpty);
  });

  test('the clock time stays the same after the change to summer time', () {
    // In Paris the clocks go forward on 28 March 2027.
    final before = _makeTask(date: DateTime.utc(2027, 3, 27), time: '18:00');
    final after = _makeTask(date: DateTime.utc(2027, 3, 28), time: '18:00');
    expect(_keysOf(before), ['plants date 2027-03-27T18:00:00']);
    expect(_keysOf(after), ['plants date 2027-03-28T18:00:00']);
  });

  group('the tasks of a person', () {
    late FakeTasksApi home;
    late TasksData data;

    setUp(() async {
      home = FakeTasksApi(now: _now);
      data = TasksData(home, now: _now);
      await data.start();
    });

    tearDown(() => data.dispose());

    List<String> remindedIds() => [
      for (final reminder in data.remindersBetween(monday, DateTime.utc(2027, 1, 18)))
        reminder.task.id,
    ];

    test('come in the order of their moments', () {
      final reminders = data.remindersBetween(monday, DateTime.utc(2027, 1, 18));
      final moments = [for (final reminder in reminders) reminder.at];
      expect(moments, isNotEmpty);
      expect(moments, [...moments]..sort());
    });

    test('a task that was finished on another device reminds no more', () async {
      expect(remindedIds(), contains('demo-trip'));
      final trip = data.findTask('demo-trip')!;
      home.book.completeTask('demo-trip', trip.date, now: _now());
      await data.refresh();
      expect(remindedIds(), isNot(contains('demo-trip')));
    });

    test('a repeating task that waits for its next date does not remind of this one', () {
      final repeating = data.findTask(
        remindedIds().firstWhere((taskId) => data.findTask(taskId)!.isRepeating),
      )!;
      home.isAway = true;
      data.completeTask(repeating);
      expect(remindedIds(), isNot(contains(repeating.id)));
    });

    test('Done on an old reminder leaves a task alone that has another date', () {
      data.completeShownTask('demo-trip', monday);
      expect(data.findTask('demo-trip')!.isCompleted, isFalse);
      data.completeShownTask('gone', monday);
      data.completeShownTask('demo-trip', data.findTask('demo-trip')!.date);
      expect(data.findTask('demo-trip')!.isCompleted, isTrue);
    });

    test('changed settings are used at once, and need home', () async {
      await data.changeSettings({'reminds_without_time': false});
      expect(data.settings.remindsWithoutTime, isFalse);
      home.isAway = true;
      await expectLater(
        data.changeSettings({'reminds_without_time': true}),
        throwsA(isA<Object>()),
      );
      expect(data.settings.remindsWithoutTime, isFalse);
    });
  });
}
