// What the widget on the home screen gets to show.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/widget_writer.dart';

DateTime _noon() => DateTime(2027, 1, 4, 12);

void main() {
  late FakeTasksApi home;
  late TasksData data;
  late WidgetWriter writer;
  final texts = <String>[];

  setUp(() async {
    texts.clear();
    home = FakeTasksApi(now: _noon);
    data = TasksData(home, now: _noon);
    writer = WidgetWriter(data, write: (text) async => texts.add(text));
    expect(texts, isEmpty, reason: 'nothing is loaded yet');
    await data.start();
  });

  tearDown(() {
    writer.stop();
    data.dispose();
  });

  List<Map<String, Object?>> tasksOf(String listId) {
    final lists = (jsonDecode(texts.last) as Map)['lists'] as List;
    final list = lists.cast<Map<String, Object?>>().firstWhere((list) => list['id'] == listId);
    return (list['tasks'] as List).cast<Map<String, Object?>>().toList();
  }

  List<Object?> idsOf(String listId) => [for (final task in tasksOf(listId)) task['id']];

  test('a list has its open tasks in its order, with their subtasks', () {
    final ids = idsOf('demo-tasks');
    expect(ids.indexOf('demo-hotel'), greaterThan(ids.indexOf('demo-trip')));
    expect(
      tasksOf('demo-tasks').firstWhere((task) => task['id'] == 'demo-hotel')['is_subtask'],
      isTrue,
    );
    expect(tasksOf('demo-tasks').firstWhere((task) => task['id'] == 'demo-plants'), {
      'id': 'demo-plants',
      'title': 'Water the plants',
      'date': '2027-01-04',
      'time': '18:00',
      'is_subtask': false,
    });

    data.sortList(data.findList('demo-tasks')!, ListSort.title);
    expect(idsOf('demo-tasks').first, 'demo-trip');
  });

  test('a star and a finished task show at once, and nothing is written twice', () async {
    data.setStarred(data.findTask('demo-butter')!, true);
    expect(idsOf(starredWidgetList), contains('demo-butter'));
    final count = texts.length;
    await data.refresh();
    expect(texts, hasLength(count));

    data.completeTask(data.findTask('demo-butter')!);
    expect(idsOf(starredWidgetList), isNot(contains('demo-butter')));
    expect(idsOf('demo-groceries'), isNot(contains('demo-butter')));
  });

  test('a repeating task that was finished is gone until its next date is known', () async {
    home.isAway = true;
    data.completeTask(data.findTask('demo-plants')!);
    expect(idsOf('demo-tasks'), isNot(contains('demo-plants')));
    home.isAway = false;
    await data.refresh();
    expect(idsOf('demo-tasks'), contains('demo-plants'));
  });

  test('a list shows at most 20', () {
    for (var number = 0; number < 30; number++) {
      data.addTask('demo-groceries', {'title': 'Apple $number'});
    }
    expect(tasksOf('demo-groceries'), hasLength(20));
  });
}
