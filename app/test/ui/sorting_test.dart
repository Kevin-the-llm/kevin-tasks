// The orders of a list, and moving tasks by dragging and by their menu.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/ui/task_row.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Finder _row(String title) => find.widgetWithText(TaskRow, title);

/// The titles of the open tasks as they are on the screen, from the top.
List<String> _titlesOnScreen(WidgetTester tester) => [
  for (final row in tester.widgetList<TaskRow>(find.byType(TaskRow))) row.task.title,
];

/// The titles at home of a list or, with [parentId], of the tasks under another.
List<String> _titlesAtHome(FakeTasksApi home, {String? parentId, String listId = 'demo-tasks'}) => [
  for (final task in home.book.group(listId, parentId)) task.title,
];

Future<void> _sortBy(WidgetTester tester, String order) async {
  await tapOn(tester, find.byTooltip('Sort My Tasks'));
  await tapOn(tester, find.widgetWithText(MenuItemButton, order));
}

/// Holds [title] with a finger until it can be dragged, and drops it at [end].
Future<void> _dragTo(WidgetTester tester, String title, Offset end) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(title)));
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  await gesture.moveTo(end + const Offset(0, 4));
  await tester.pump();
  await gesture.moveTo(end);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// A place on the left half of a row, near its top or its bottom.
Offset _above(WidgetTester tester, String title) =>
    tester.getTopLeft(_row(title)) + const Offset(80, 6);
Offset _below(WidgetTester tester, String title) =>
    tester.getBottomLeft(_row(title)) + const Offset(80, -6);

/// A place on the right half of a row.
Offset _under(WidgetTester tester, String title) =>
    tester.getCenter(_row(title)) + const Offset(90, 0);

/// Opens the menu of a task with a finger that holds it still.
Future<void> _pickForTask(WidgetTester tester, String title, String choice) async {
  await tester.longPress(find.text(title));
  await tapOn(tester, find.text(choice));
}

void main() {
  testWidgets('by date, days are headings and rows say only the time', (tester) async {
    final home = FakeTasksApi(now: testNow);
    home.book.changeTask('demo-trip', {'date': '2027-01-05'}, testNow());
    home.book.addTask({'id': 'call', 'list_id': 'demo-tasks', 'title': 'Call Ana'}, testNow());
    await openTasks(tester, phoneSize, home);
    await _sortBy(tester, 'Date');

    expect(home.book.findList('demo-tasks')!.sort, ListSort.date);
    expect(find.text('Sorted by date'), findsOneWidget);
    expect(_titlesOnScreen(tester), [
      'Send the school form',
      'Water the plants',
      'Plan the trip to Lyon',
      'Book the train',
      'Choose a hotel',
      'Call Ana',
    ]);
    for (final heading in ['Late', 'Today, Mon 4 Jan', 'Tomorrow, Tue 5 Jan', 'No date']) {
      expect(find.text(heading), findsOneWidget);
    }
    expect(find.text('6:00 pm'), findsOneWidget);
    expect(find.text('Yesterday, late'), findsOneWidget);

    await _sortBy(tester, 'My order');
    expect(find.text('Late'), findsNothing);
    expect(find.text('Today, 6:00 pm'), findsOneWidget);
  });

  testWidgets('by title', (tester) async {
    await openDemo(tester, phoneSize);
    await _sortBy(tester, 'Title');
    expect(_titlesOnScreen(tester), [
      'Plan the trip to Lyon',
      'Book the train',
      'Choose a hotel',
      'Send the school form',
      'Water the plants',
    ]);
  });

  testWidgets('a task goes to another list with its subtasks', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _dragTo(tester, 'Plan the trip to Lyon', tester.getCenter(find.text('Groceries')));

    expect(_row('Plan the trip to Lyon'), findsNothing);
    expect(_row('Book the train'), findsNothing);
    expect(_titlesAtHome(home, listId: 'demo-groceries').first, 'Plan the trip to Lyon');
    await tapOn(tester, find.text('Groceries'));
    expect(_titlesOnScreen(tester).take(3), [
      'Plan the trip to Lyon',
      'Book the train',
      'Choose a hotel',
    ]);
  });

  testWidgets('a task is dropped above and below others', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _dragTo(tester, 'Send the school form', _above(tester, 'Water the plants'));
    expect(_titlesAtHome(home), [
      'Send the school form',
      'Water the plants',
      'Plan the trip to Lyon',
    ]);
    await _dragTo(tester, 'Send the school form', _below(tester, 'Water the plants'));
    expect(_titlesAtHome(home), [
      'Water the plants',
      'Send the school form',
      'Plan the trip to Lyon',
    ]);
  });

  testWidgets('the right half of a row makes a subtask, and the left takes it out', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _dragTo(tester, 'Send the school form', _under(tester, 'Plan the trip to Lyon'));
    expect(_titlesAtHome(home, parentId: 'demo-trip'), [
      'Book the train',
      'Choose a hotel',
      'Send the school form',
    ]);

    await _dragTo(tester, 'Send the school form', _above(tester, 'Water the plants'));
    expect(_titlesAtHome(home).first, 'Send the school form');
    expect(home.book.findTask('demo-form')!.parentId, isNull);
  });

  testWidgets('below a task with subtasks is the place of its first one', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _dragTo(tester, 'Send the school form', _below(tester, 'Plan the trip to Lyon'));
    expect(_titlesOnScreen(tester), [
      'Water the plants',
      'Plan the trip to Lyon',
      'Send the school form',
      'Book the train',
      'Choose a hotel',
    ]);
    expect(home.book.findTask('demo-form')!.parentId, 'demo-trip');

    final before = _titlesOnScreen(tester);
    await _dragTo(tester, 'Water the plants', _below(tester, 'Plan the trip to Lyon'));
    expect(_titlesOnScreen(tester), before);
  });

  testWidgets('a task that can not be a subtask stays where it is', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    final before = _titlesAtHome(home);
    await _dragTo(tester, 'Water the plants', _under(tester, 'Plan the trip to Lyon'));
    await _dragTo(tester, 'Plan the trip to Lyon', _under(tester, 'Send the school form'));
    await _dragTo(tester, 'Send the school form', _under(tester, 'Water the plants'));
    expect(_titlesAtHome(home), before);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a sorted list can not be dragged in', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _sortBy(tester, 'Title');
    final before = _titlesAtHome(home);
    await _dragTo(tester, 'Water the plants', _above(tester, 'Plan the trip to Lyon'));
    expect(_titlesAtHome(home), before);
  });

  testWidgets('a mouse drags at once', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, computerSize, home);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Butter')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(_above(tester, 'Apples'));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_titlesAtHome(home, listId: 'demo-groceries'), ['Butter', 'Apples']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the menu moves a task without dragging', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await _pickForTask(tester, 'Send the school form', 'Move up');
    expect(_titlesAtHome(home), [
      'Water the plants',
      'Send the school form',
      'Plan the trip to Lyon',
    ]);
    await _pickForTask(tester, 'Send the school form', 'Move down');
    expect(_titlesAtHome(home).last, 'Send the school form');

    await _pickForTask(tester, 'Send the school form', 'Make subtask');
    expect(_titlesAtHome(home, parentId: 'demo-trip').last, 'Send the school form');
    await _pickForTask(tester, 'Send the school form', 'Make a task of its own');
    expect(_titlesAtHome(home), [
      'Water the plants',
      'Plan the trip to Lyon',
      'Send the school form',
    ]);

    await tester.longPress(find.text('Send the school form'));
    await tapOn(tester, find.text('Move to list'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Groceries'));
    expect(_titlesAtHome(home, listId: 'demo-groceries').first, 'Send the school form');
  });
}
