// The demo's home follows the rules of the real one.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/tasks_api.dart';

final _today = DateTime.utc(2027, 1, 4);
final _noon = DateTime.utc(2027, 1, 4, 12);

Matcher _refusesWith(String code) =>
    throwsA(isA<TasksRefused>().having((it) => it.code, 'code', code));

final _isMissing = throwsA(isA<TasksRefused>().having((it) => it.isMissing, 'isMissing', true));

void main() {
  late FakeTasksApi api;
  late DateTime now;

  setUp(() {
    now = _noon;
    api = FakeTasksApi(now: () => now);
  });

  Task find(String id) => api.book.findTask(id)!;

  List<String> ids(String listId, [String? parentId]) => [
    for (final task in api.book.group(listId, parentId)) task.id,
  ];

  Future<Task> change(String id, Map<String, Object?> fields) =>
      api.changeTask(id, fields, key: 'k');

  Future<Task> move(String id, {String list = 'demo-tasks', String? under, String? after}) =>
      api.moveTask(
        id,
        TaskPlace(listId: list, parentId: under, previousId: after),
        key: 'k',
      );

  test('the demo has two lists, a subtask, a repeating task, a deadline and a star', () async {
    final changes = await api.sync(null);

    expect([for (final list in changes.lists) list.title], ['My Tasks', 'Groceries']);
    expect(changes.tasks.where((task) => task.parentId != null), isNotEmpty);
    expect(changes.tasks.where((task) => task.isRepeating), isNotEmpty);
    expect(changes.tasks.where((task) => task.deadline != null), isNotEmpty);
    expect(changes.tasks.where((task) => task.isStarred), isNotEmpty);
    expect(ids('demo-tasks'), ['demo-plants', 'demo-trip', 'demo-form']);
  });

  test('a new task goes on top, and making it again changes nothing', () async {
    final fields = {'id': 'milk', 'list_id': 'demo-groceries', 'title': 'Milk'};
    await api.addTask(fields, key: '1');
    final again = await api.addTask({...fields, 'title': 'Other'}, key: '2');

    expect(ids('demo-groceries'), ['milk', 'demo-apples', 'demo-butter']);
    expect((again.title, again.revision), ('Milk', 1));
  });

  test('a star keeps its moment', () async {
    now = now.add(const Duration(hours: 1));

    expect((await change('demo-trip', {'starred': true})).starredAt, _noon);
    expect((await change('demo-form', {'starred': true})).starredAt, now);
    expect((await change('demo-trip', {'starred': false})).isStarred, isFalse);
  });

  test('fields that do not go together are refused', () async {
    final date = writeDay(_today);
    final rule = {'date': date, 'rrule': 'FREQ=DAILY', 'deadline': null};

    await expectLater(change('demo-apples', {'time': '18:00'}), _refusesWith('needs_date'));
    await expectLater(
      change('demo-plants', {'deadline': date}),
      _refusesWith('repeats_with_deadline'),
    );
    await expectLater(change('demo-hotel', rule), _refusesWith('subtask_repeats'));
    await expectLater(change('gone', {'title': 'x'}), _isMissing);
  });

  test('finishing takes the open subtasks along, and reopening brings those back', () async {
    await api.completeTask('demo-hotel', null, finishedAt: _noon, key: '1');
    now = now.add(const Duration(hours: 1));
    final finished = await api.completeTask('demo-trip', null, finishedAt: _noon, key: '2');
    expect([for (final task in finished) task.id], ['demo-trip', 'demo-tickets']);

    await api.reopenTask('demo-trip', key: '3');
    expect(find('demo-tickets').isCompleted, isFalse);
    expect(find('demo-hotel').isCompleted, isTrue);

    await api.completeTask('demo-trip', null, finishedAt: _noon, key: '4');
    await api.reopenTask('demo-hotel', key: '5');
    expect(find('demo-trip').isCompleted, isFalse);
  });

  test('a deleted task comes back with the subtasks that went with it', () async {
    await api.deleteTask('demo-hotel', key: '1');
    await api.deleteTask('demo-trip', key: '2');
    await expectLater(api.restoreTask('demo-hotel', key: '3'), _isMissing);

    final restored = await api.restoreTask('demo-trip', key: '4');
    expect([for (final task in restored) task.id], ['demo-trip', 'demo-tickets']);
  });

  test('a repeating task leaves a finished copy, and goes back when that opens', () async {
    final [copy, moved] = await api.completeTask(
      'demo-plants',
      _today,
      finishedAt: _noon,
      key: '1',
    );
    expect((copy.date, copy.isCompleted, copy.isRepeating), (_today, true, false));
    expect(moved.date, addDays(_today, 3));
    // Another device was first.
    expect(
      (await api.completeTask('demo-plants', _today, finishedAt: _noon, key: '2')).single.date,
      moved.date,
    );

    await api.reopenTask(copy.id, key: '3');
    expect(find('demo-plants').date, _today);
    expect(api.book.findTask(copy.id), isNull);

    await api.completeTask('demo-plants', _today, finishedAt: _noon, key: '4');
    await api.skipTask('demo-plants', addDays(_today, 3), key: '5');
    await api.reopenTask(copy.id, key: '6');
    expect(find('demo-plants').date, addDays(_today, 6));
    expect(find(copy.id).isCompleted, isFalse);
  });

  group('a repeating task with two subtasks, of which one is ticked,', () {
    /// The subtasks of the trip that are finished.
    List<String> ticked() => [
      for (final task in api.book.subtasks('demo-trip'))
        if (task.isCompleted) task.id,
    ];

    Future<List<Task>> finish() async {
      now = now.add(const Duration(hours: 1));
      return api.completeTask('demo-trip', _today, finishedAt: now, key: 'k');
    }

    setUp(() async {
      final rule = {'date': writeDay(_today), 'rrule': 'FREQ=DAILY', 'deadline': null};
      await change('demo-trip', rule);
      await api.completeTask('demo-hotel', null, finishedAt: _noon, key: 'k');
    });

    test('leaves copies of them, and has them open again', () async {
      final copy = (await finish()).first;

      final copies = api.book.subtasks(copy.id);
      expect([for (final task in copies) task.completedAt], [now, _noon]);
      expect(ticked(), isEmpty);
    });

    test('has them open again after a skip', () async {
      await api.skipTask('demo-trip', _today, key: 'k');

      expect(ticked(), isEmpty);
    });

    test('gets its ticks back when the copy opens', () async {
      final copy = (await finish()).first;
      await api.completeTask('demo-tickets', null, finishedAt: now, key: 'k');
      await api.reopenTask(copy.id, key: 'k');

      expect(find('demo-trip').date, _today);
      expect(ticked(), ['demo-hotel']);
      expect(api.book.findTask(copy.id), isNull);
      expect(api.book.subtasks(copy.id), isEmpty);
    });

    test('stays where it is when only the copy of a subtask opens', () async {
      final copy = (await finish()).first;
      final hotelCopy = api.book.subtasks(copy.id).last;
      await api.reopenTask(hotelCopy.id, key: 'k');

      expect(find(hotelCopy.id).isCompleted, isFalse);
      expect(find(copy.id).isCompleted, isFalse);
      expect(find('demo-trip').date, addDays(_today, 1));
    });

    test('keeps a copy with a subtask that it lost as a task of its own', () async {
      final copy = (await finish()).first;
      await api.deleteTask('demo-hotel', key: 'k');
      await api.reopenTask(copy.id, key: 'k');

      expect(find(copy.id).isCompleted, isFalse);
      expect(api.book.subtasks(copy.id), hasLength(2));
      expect(find('demo-trip').date, addDays(_today, 1));
    });

    test('is finished with them after its last date', () async {
      await change('demo-trip', {'rrule': 'FREQ=DAILY;COUNT=1'});
      await finish();
      expect(ticked(), ['demo-tickets', 'demo-hotel']);

      await api.reopenTask('demo-trip', key: 'k');
      expect(ticked(), ['demo-hotel']);
    });
  });

  test('a subtask comes back to where its parent is now', () async {
    final subtask = ids('demo-tasks', 'demo-trip').first;
    await api.deleteTask(subtask, key: 'k');
    await move('demo-trip', list: 'demo-groceries');
    await api.restoreTask(subtask, key: 'k');

    expect(ids('demo-groceries', 'demo-trip'), contains(subtask));
  });

  test('a finished copy that opened again is not written over', () async {
    final plants = find('demo-plants');
    final [copy, _] = await api.completeTask(plants.id, plants.date, finishedAt: _noon, key: 'k');
    await api.completeTask(plants.id, find(plants.id).date, finishedAt: _noon, key: 'k');
    await api.reopenTask(copy.id, key: 'k');
    await change(plants.id, {'date': writeDay(plants.date!)});
    final [secondCopy, _] = await api.completeTask(
      plants.id,
      plants.date,
      finishedAt: _noon,
      key: 'k',
    );

    expect(secondCopy.id, isNot(copy.id));
    expect(find(copy.id).isCompleted, isFalse);
  });

  test('a refused change leaves the finished parent finished', () async {
    await api.completeTask('demo-trip', null, finishedAt: _noon, key: 'k');

    await expectLater(move('demo-plants', under: 'demo-trip'), _refusesWith('subtask_repeats'));
    final fields = {
      'id': 'new',
      'list_id': 'demo-tasks',
      'parent_id': 'demo-trip',
      'title': 'Pack',
    };
    await expectLater(
      api.addTask({...fields, 'time': '18:00'}, key: 'k'),
      _refusesWith('needs_date'),
    );
    expect(find('demo-trip').isCompleted, isTrue);
  });

  test('a date that was skipped meanwhile gets its finished copy', () async {
    final plants = find('demo-plants');
    Future<List<Task>> finish(DateTime date) =>
        api.completeTask(plants.id, date, finishedAt: _noon, key: 'k');

    final [skipped] = await api.skipTask(plants.id, plants.date!, key: 'k');
    final [copy, series] = await finish(plants.date!);
    expect((copy.date, copy.isCompleted, series.date), (plants.date, true, skipped.date));
    expect(await finish(plants.date!), hasLength(1));
    expect(await finish(plants.date!.subtract(const Duration(days: 1))), hasLength(1));

    await api.reopenTask(copy.id, key: 'k');
    expect(find(copy.id).isCompleted, isFalse);
    expect(find(plants.id).date, skipped.date);
  });

  test('a task moves with its subtasks, and only where it fits', () async {
    await move('demo-trip', list: 'demo-groceries', after: 'demo-apples');
    expect(ids('demo-groceries'), ['demo-apples', 'demo-trip', 'demo-butter']);
    expect(ids('demo-groceries', 'demo-trip'), ['demo-tickets', 'demo-hotel']);

    await move('demo-form', under: 'demo-trip', after: 'demo-tickets');
    expect(ids('demo-groceries', 'demo-trip'), ['demo-tickets', 'demo-form', 'demo-hotel']);

    await expectLater(move('demo-apples', under: 'demo-form'), _refusesWith('too_deep'));
    await expectLater(move('demo-trip', under: 'demo-apples'), _refusesWith('too_deep'));
    await expectLater(move('demo-form', after: 'demo-apples'), _isMissing);
  });

  test('lists can be made, moved, changed and deleted', () async {
    await api.addList({'id': 'work', 'title': 'Work'}, key: '1');
    await api.moveList('work', null, key: '2');
    expect([for (final list in api.book.lists) list.id], ['work', 'demo-tasks', 'demo-groceries']);

    final changed = await api.changeList('work', {'title': 'Job', 'sort': 'date'}, key: '3');
    expect((changed.title, changed.sort), ('Job', ListSort.date));

    await expectLater(api.deleteList('demo-tasks', key: '4'), _refusesWith('default_list'));
    await api.deleteList('demo-groceries', key: '5');
    expect(api.book.findTask('demo-apples'), isNull);
  });

  test('clearing deletes the finished tasks of a list', () async {
    await api.completeTask('demo-apples', null, finishedAt: _noon, key: '1');
    expect((await api.completed('demo-groceries')).tasks.single.id, 'demo-apples');

    expect(await api.clearCompleted('demo-groceries', key: '2'), 1);
    expect(ids('demo-groceries'), ['demo-butter']);
  });

  test('away from home nothing answers', () async {
    api.isAway = true;

    await expectLater(api.sync(null), throwsA(isA<NotHome>()));
  });
}
