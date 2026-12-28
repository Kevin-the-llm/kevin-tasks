// The first screen: the lists, and what can be done to their tasks.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/ui/task_row.dart';
import 'package:kevintasks/ui/tasks_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// The row of an open task.
Finder _row(String title) => find.ancestor(of: find.text(title), matching: find.byType(TaskRow));

Finder _completedRow(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(CompletedRow));

FakeTasksApi _makeHome() => FakeTasksApi(now: testNow);

/// Opens the menu of a task and picks something in it.
Future<void> _pickForTask(WidgetTester tester, String title, String choice) async {
  await tester.longPress(find.text(title));
  await tapOn(tester, find.widgetWithText(MenuItemButton, choice));
}

/// Opens the menu of a list and picks something in it.
Future<void> _pickForList(WidgetTester tester, String title, String choice) async {
  await tapOn(tester, find.byTooltip('$title menu'));
  await tapOn(tester, find.widgetWithText(MenuItemButton, choice));
}

void main() {
  testWidgets('a list shows its tasks with their dates, and late ones say so', (tester) async {
    await openDemo(tester, phoneSize);

    expect(_row('Water the plants'), findsOneWidget);
    expect(find.text('Today, 6:00 pm'), findsOneWidget);
    expect(find.text('Yesterday, late'), findsOneWidget);
    expect(find.text('9 Jan'), findsOneWidget);
  });

  testWidgets('times follow the clock of the device', (tester) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await openDemo(tester, phoneSize);

    expect(find.text('Today, 18:00'), findsOneWidget);
  });

  testWidgets('subtasks sit indented under their parent', (tester) async {
    await openDemo(tester, phoneSize);

    final parent = tester.getTopLeft(find.text('Plan the trip to Lyon'));
    final subtask = tester.getTopLeft(find.text('Book the train'));
    expect(subtask.dx, greaterThan(parent.dx));
    expect(subtask.dy, greaterThan(parent.dy));
  });

  testWidgets('a new task goes home with all that was filled in', (tester) async {
    final home = _makeHome();
    await openTasks(tester, phoneSize, home);

    await tapOn(tester, find.byTooltip('Add a task'));
    await tester.enterText(find.widgetWithText(TextField, 'New task in My Tasks'), 'Call Ana');
    await tester.enterText(find.widgetWithText(TextField, 'Details'), 'About Sunday');
    await tapOn(tester, find.widgetWithText(InputChip, 'Star'));
    await tapOn(tester, find.widgetWithText(InputChip, 'Date'));
    await tapOn(tester, find.text('8'));
    await tapOn(tester, find.text('OK'));
    await tapOn(tester, find.text('Save'));

    expect(_row('Call Ana'), findsOneWidget);
    final task = home.book.tasks.firstWhere((task) => task.title == 'Call Ana');
    expect(task.notes, 'About Sunday');
    expect(task.date, DateTime.utc(2027, 1, 8));
    expect(task.isStarred, isTrue);
  });

  testWidgets('the keyboard saves too, and a task without words is not saved', (tester) async {
    final home = _makeHome();
    await openTasks(tester, phoneSize, home);
    final countBefore = home.book.tasks.length;

    await tapOn(tester, find.byTooltip('Add a task'));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(home.book.tasks, hasLength(countBefore));

    await tester.enterText(find.widgetWithText(TextField, 'New task in My Tasks'), 'Call Ana');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_row('Call Ana'), findsOneWidget);
    expect(home.book.tasks, hasLength(countBefore + 1));
  });

  testWidgets('a new task can go to another list', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Add a task'));
    await tester.enterText(find.widgetWithText(TextField, 'New task in My Tasks'), 'Milk');
    await tapOn(tester, find.widgetWithText(TextButton, 'My Tasks'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Groceries'));
    await tapOn(tester, find.text('Save'));

    expect(_row('Milk'), findsNothing);
    await tapOn(tester, find.text('Groceries'));
    expect(_row('Milk'), findsOneWidget);
  });

  testWidgets('a finished task can be undone, and opened again later', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.byTooltip('Complete Send the school form'));
    expect(_row('Send the school form'), findsNothing);
    await tapOn(tester, find.text('Undo'));
    expect(_row('Send the school form'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Complete Send the school form'));
    await tapOn(tester, find.text('Completed (1)'));
    expect(_completedRow('Send the school form'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Reopen Send the school form'));
    expect(_row('Send the school form'), findsOneWidget);
    expect(find.text('Completed (0)'), findsOneWidget);
  });

  testWidgets('Undo goes away after 5 seconds', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Complete Send the school form'));

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a repeating task moves on to its next day', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Complete Water the plants'));

    expect(_row('Water the plants'), findsOneWidget);
    expect(find.text('Thu 7 Jan, 6:00 pm'), findsOneWidget);
    expect(find.text('Completed (1)'), findsOneWidget);
  });

  testWidgets('a repeating task that was finished away from home can be undone', (tester) async {
    final home = FakeTasksApi(now: testNow);
    final data = await openTasks(tester, phoneSize, home);
    home.isAway = true;
    await tapOn(tester, find.byTooltip('Complete Water the plants'));
    await tapOn(tester, find.text('Undo'));
    expect(data.isMovingOn(data.findTask('demo-plants')!), isFalse);

    home.isAway = false;
    await data.refresh();
    await tester.pumpAndSettle();
    expect(home.book.findTask('demo-plants')!.date, dayOf(testNow()));
    expect(home.book.tasks.where((task) => task.isCompleted), isEmpty);
  });

  testWidgets('a deleted task can come back, with its subtasks', (tester) async {
    await openDemo(tester, phoneSize);
    await _pickForTask(tester, 'Plan the trip to Lyon', 'Delete');
    expect(_row('Plan the trip to Lyon'), findsNothing);
    expect(_row('Book the train'), findsNothing);

    await tapOn(tester, find.text('Undo'));
    expect(_row('Plan the trip to Lyon'), findsOneWidget);
    expect(_row('Book the train'), findsOneWidget);
  });

  testWidgets('starred tasks of every list are in one place', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Star Send the school form'));
    await tapOn(tester, find.bySemanticsLabel('Starred'));
    expect(_row('Plan the trip to Lyon'), findsOneWidget);
    expect(_row('Send the school form'), findsOneWidget);
    expect(_row('Water the plants'), findsNothing);

    await tapOn(tester, find.byTooltip('Remove star from Send the school form'));
    expect(_row('Send the school form'), findsNothing);
  });

  testWidgets('a task added to the starred ones gets a star', (tester) async {
    final home = _makeHome();
    await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.bySemanticsLabel('Starred'));
    await tapOn(tester, find.byTooltip('Add a task'));
    await tester.enterText(find.widgetWithText(TextField, 'New task in My Tasks'), 'Call Ana');
    await tapOn(tester, find.text('Save'));

    expect(_row('Call Ana'), findsOneWidget);
  });

  testWidgets('a new list is empty, says so, and can be renamed and deleted', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('New list'));
    await tester.enterText(find.byType(TextField), 'Garden');
    await tapOn(tester, find.text('Make it'));
    expect(find.text('No tasks here.'), findsOneWidget);

    await _pickForList(tester, 'Garden', 'Rename list');
    await tester.enterText(find.byType(TextField), 'Allotment');
    await tapOn(tester, find.text('Rename'));
    expect(find.text('Allotment'), findsNWidgets(2));

    await _pickForList(tester, 'Allotment', 'Delete list');
    expect(find.textContaining('its 0 tasks'), findsOneWidget);
    await tapOn(tester, find.text('Delete'));
    expect(find.text('Allotment'), findsNothing);
    expect(_row('Send the school form'), findsOneWidget);
  });

  testWidgets('deleting a list says how many tasks go, and can be called off', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Groceries'));
    await _pickForList(tester, 'Groceries', 'Delete list');
    expect(find.textContaining('its 2 tasks'), findsOneWidget);
    await tapOn(tester, find.text('Keep it'));
    expect(_row('Apples'), findsOneWidget);
  });

  testWidgets('all completed tasks of a list go at once', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Complete Send the school form'));
    await _pickForList(tester, 'My Tasks', 'Delete all completed');
    expect(find.textContaining('Delete 1 completed task'), findsOneWidget);
    await tapOn(tester, find.text('Delete'));

    expect(find.text('Completed (0)'), findsOneWidget);
    expect(_row('Send the school form'), findsNothing);
    expect(_row('Plan the trip to Lyon'), findsOneWidget);
  });

  testWidgets('the app goes on without home, and tells what waits', (tester) async {
    final home = _makeHome();
    await openTasks(tester, phoneSize, home);
    home.isAway = true;
    await tapOn(tester, find.byTooltip('Complete Send the school form'));
    expect(_row('Send the school form'), findsNothing);
    expect(find.textContaining('1 change waits'), findsOneWidget);

    home.isAway = false;
    await tapOn(tester, find.text('Try again'));
    expect(find.textContaining("Can't reach home"), findsNothing);
    final task = home.book.tasks.firstWhere((task) => task.title == 'Send the school form');
    expect(task.isCompleted, isTrue);
  });

  testWidgets('a wide window has the lists at the side and beside each other', (tester) async {
    await openDemo(tester, computerSize);
    expect(find.text('Monday 4 January'), findsOneWidget);
    expect(_row('Send the school form'), findsOneWidget);
    expect(_row('Apples'), findsOneWidget);

    await tapOn(tester, find.widgetWithText(ListTile, 'Groceries'));
    expect(_row('Send the school form'), findsNothing);
    expect(_row('Apples'), findsOneWidget);

    await tapOn(tester, find.text('Add a task'));
    await tester.enterText(find.widgetWithText(TextField, 'New task in Groceries'), 'Milk');
    await tapOn(tester, find.text('Save'));
    expect(_row('Milk'), findsOneWidget);
  });

  testWidgets('signing out is in the settings', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Sign out'));
    expect(find.byType(TasksScreen), findsNothing);
    expect(find.text('Password'), findsOneWidget);
  });
}
