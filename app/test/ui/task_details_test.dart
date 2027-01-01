// One task with all its parts, and what home says when they don't fit together.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/platform/link_opener.dart';
import 'package:kevintasks/ui/task_details.dart';
import 'package:kevintasks/ui/task_row.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Opens a task of a home that the test can change.
Future<FakeTasksApi> _open(WidgetTester tester, String title) async {
  final home = FakeTasksApi(now: testNow);
  await openTasks(tester, phoneSize, home);
  await tapOn(tester, find.text(title));
  expect(find.byType(TaskDetails), findsOneWidget);
  return home;
}

/// Types in the field that holds [oldText] or, when empty, shows it as a hint.
Future<void> _type(WidgetTester tester, String oldText, String newText) async {
  await tester.enterText(find.widgetWithText(TextField, oldText), newText);
  await tester.pump();
}

Future<void> _goBack(WidgetTester tester) => tapOn(tester, find.byTooltip('Back'));

/// Picks a day of the month that the picker shows.
Future<void> _pickDay(WidgetTester tester, String row, String day) async {
  await tapOn(tester, find.text(row));
  await tapOn(tester, find.descendant(of: find.byType(Dialog), matching: find.text(day)));
  await tapOn(tester, find.text('OK'));
}

Future<void> _pickRepeat(WidgetTester tester, String words) async {
  await tapOn(tester, find.text('Repeat'));
  await tapOn(tester, find.widgetWithText(MenuItemButton, words));
}

void main() {
  testWidgets('the title and details are saved when the person leaves them', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _type(tester, 'Send the school form', 'Send both forms');
    expect(find.text('Send both forms'), findsOneWidget);
    expect(home.book.findTask('demo-form')!.title, 'Send the school form');

    await _type(tester, 'Details', 'One is blue');
    await tester.pumpAndSettle();
    expect(home.book.findTask('demo-form')!.title, 'Send both forms');
    expect(home.book.findTask('demo-form')!.notes, '');

    await _goBack(tester);
    expect(home.book.findTask('demo-form')!.notes, 'One is blue');
    expect(find.text('One is blue'), findsOneWidget);
  });

  testWidgets('only the field that changed goes home', (tester) async {
    final home = await _open(tester, 'Send the school form');
    home.book.changeTask('demo-form', {'notes': 'From the computer'}, testNow());
    await _type(tester, 'Send the school form', 'Send both forms');
    await _goBack(tester);

    final task = home.book.findTask('demo-form')!;
    expect(task.title, 'Send both forms');
    expect(task.notes, 'From the computer');
  });

  testWidgets('a text is saved before the task is finished or deleted', (tester) async {
    final home = await _open(tester, 'Water the plants');
    await _type(tester, 'Details', 'Not the cactus');
    await tapOn(tester, find.text('Mark completed'));
    final copy = home.book.tasks.singleWhere((task) => task.isCompleted);
    expect(copy.notes, 'Not the cactus');

    await tapOn(tester, find.text('Send the school form'));
    await _type(tester, 'Details', 'One is blue');
    await tapOn(tester, find.byTooltip('Delete task'));
    expect(find.text('That was deleted on another device.'), findsNothing);
    await tapOn(tester, find.text('Undo'));
    expect(home.book.findTask('demo-form')!.notes, 'One is blue');
  });

  testWidgets('a title can not be emptied', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _type(tester, 'Send the school form', '  ');
    await _goBack(tester);
    expect(home.book.findTask('demo-form')!.title, 'Send the school form');
  });

  testWidgets('a text is saved when the app goes out of sight', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _type(tester, 'Send the school form', 'Send both forms');
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(home.book.findTask('demo-form')!.title, 'Send both forms');
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('a date, a time and a deadline can be set and taken away', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _pickDay(tester, 'Date', '9');
    await _pickDay(tester, 'Deadline', '11');
    await tapOn(tester, find.text('Time'));
    await tapOn(tester, find.text('OK'));

    var task = home.book.findTask('demo-form')!;
    expect(task.date, DateTime.utc(2027, 1, 9));
    expect(task.time, '09:00');
    expect(task.deadline, DateTime.utc(2027, 1, 11));
    expect(find.text('Sat 9 Jan'), findsOneWidget);
    expect(find.text('9:00 am'), findsOneWidget);
    expect(find.text('Mon 11 Jan'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Remove deadline'));
    await tapOn(tester, find.byTooltip('Remove date'));
    task = home.book.findTask('demo-form')!;
    expect(task.date, isNull);
    expect(task.time, isNull);
    expect(task.deadline, isNull);
    expect(find.text('Time'), findsNothing);
  });

  testWidgets('a tag can be made, used again and taken away', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await tapOn(tester, find.widgetWithText(InputChip, 'Tag'));
    await tapOn(tester, find.text('New tag…'));
    await tester.enterText(find.byType(TextField).last, 'Wall');
    await tapOn(tester, find.text('Add it'));
    expect(home.book.findTask('demo-form')!.tags, ['Wall']);

    await _goBack(tester);
    expect(find.text('Wall'), findsOneWidget);

    await tapOn(tester, find.text('Water the plants'));
    await tapOn(tester, find.widgetWithText(InputChip, 'Tag'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Wall'));
    expect(home.book.findTask('demo-plants')!.tags, ['Wall']);

    await tapOn(tester, find.byTooltip('Remove Wall'));
    expect(home.book.findTask('demo-plants')!.tags, isEmpty);
  });

  testWidgets('a new task can start with a tag', (tester) async {
    final home = FakeTasksApi(now: testNow);
    await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.byTooltip('Add a task'));
    await tester.enterText(find.byType(TextField).first, 'Buy a ladder');
    await tapOn(tester, find.widgetWithText(InputChip, 'Tag'));
    await tapOn(tester, find.text('New tag…'));
    await tester.enterText(find.byType(TextField).last, 'Wall');
    await tapOn(tester, find.text('Add it'));
    await tapOn(tester, find.text('Save'));
    final task = home.book.tasks.singleWhere((task) => task.title == 'Buy a ladder');
    expect(task.tags, ['Wall']);
  });

  testWidgets('a task moves to another list', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await tapOn(tester, find.widgetWithText(TextButton, 'My Tasks'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Groceries'));
    expect(home.book.findTask('demo-form')!.listId, 'demo-groceries');
    expect(find.widgetWithText(TextButton, 'Groceries'), findsOneWidget);
  });

  testWidgets('a task without a date starts to repeat today', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await tapOn(tester, find.byTooltip('Remove date'));
    await _pickRepeat(tester, 'Every week on Monday');

    final task = home.book.findTask('demo-form')!;
    expect(task.rrule, 'FREQ=WEEKLY;BYDAY=MO');
    expect(task.date, DateTime.utc(2027, 1, 4));
  });

  testWidgets('the last day of a month can repeat as such', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _pickDay(tester, 'Date', '31');
    await _pickRepeat(tester, 'Every month on the last day');
    expect(home.book.findTask('demo-form')!.rrule, 'FREQ=MONTHLY;BYMONTHDAY=-1');
  });

  testWidgets('a rule of the own making', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _pickRepeat(tester, 'Custom…');
    await tester.enterText(find.widgetWithText(TextField, '1'), '2');
    await tapOn(tester, find.byTooltip('Friday'));
    await tapOn(tester, find.text('Done'));
    expect(home.book.findTask('demo-form')!.rrule, 'FREQ=WEEKLY;INTERVAL=2;BYDAY=FR,SU');
  });

  testWidgets('a repeating task follows its new date', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await _pickRepeat(tester, 'Every week on Sunday');
    await _pickDay(tester, 'Date', '6');
    expect(home.book.findTask('demo-form')!.rrule, 'FREQ=WEEKLY;BYDAY=WE');
  });

  testWidgets('a repeating task hides the deadline, and can be skipped', (tester) async {
    final home = await _open(tester, 'Water the plants');
    expect(find.text('Deadline'), findsNothing);
    expect(find.text('Add a subtask'), findsOneWidget);
    expect(find.text("A repeating task can't have a deadline."), findsOneWidget);
    expect(find.byTooltip('Remove date'), findsNothing);

    await tapOn(tester, find.text('Skip this time'));
    expect(home.book.findTask('demo-plants')!.date, DateTime.utc(2027, 1, 7));
    expect(home.book.tasks.where((task) => task.isCompleted), isEmpty);
    expect(find.text('Thu 7 Jan'), findsOneWidget);

    await _pickRepeat(tester, "Doesn't repeat");
    await tapOn(tester, find.text('Change it'));
    expect(find.text('Deadline'), findsOneWidget);
    expect(find.text('Skip this time'), findsNothing);
  });

  testWidgets('a task with subtasks can repeat, and opens them again', (tester) async {
    final home = await _open(tester, 'Plan the trip to Lyon');
    await tapOn(tester, find.byTooltip('Remove deadline'));
    await _pickRepeat(tester, 'Every day');
    await tapOn(tester, find.byTooltip('Complete Book the train'));
    expect(find.byTooltip('Reopen Book the train'), findsOneWidget);

    await tapOn(tester, find.text('Skip this time'));
    expect(find.byTooltip('Complete Book the train'), findsOneWidget);
    expect(home.book.findTask('demo-trip')!.isRepeating, isTrue);
  });

  testWidgets('a task with a deadline can not repeat, and says why', (tester) async {
    await _open(tester, 'Send the school form');
    await _pickDay(tester, 'Deadline', '11');
    expect(find.text('Repeat'), findsNothing);
    expect(find.text("A task with a deadline can't repeat."), findsOneWidget);
  });

  testWidgets('a subtask can not repeat, and leads to its parent', (tester) async {
    await _open(tester, 'Book the train');
    expect(find.text('Repeat'), findsNothing);
    expect(find.text('Add a subtask'), findsNothing);
    expect(find.textContaining("A subtask can't repeat"), findsOneWidget);
    await tapOn(tester, find.text('Part of Plan the trip to Lyon'));
    expect(find.text('Add a subtask'), findsOneWidget);
  });

  testWidgets('the field stays open after the first subtask', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await tapOn(tester, find.text('Add a subtask'));
    for (final title in ['Find a pen', 'Sign it']) {
      await _type(tester, 'New subtask', title);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    final titles = [for (final task in home.book.subtasks('demo-form')) task.title];
    expect(titles, ['Find a pen', 'Sign it']);
  });

  testWidgets('subtasks are added at the end, one after another', (tester) async {
    final home = await _open(tester, 'Plan the trip to Lyon');
    await tapOn(tester, find.text('Add a subtask'));
    for (final title in ['Pack', 'Lock the door']) {
      await _type(tester, 'New subtask', title);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    final titles = [for (final task in home.book.subtasks('demo-trip')) task.title];
    expect(titles, ['Book the train', 'Choose a hotel', 'Pack', 'Lock the door']);
    await tapOn(tester, find.byTooltip('Complete Pack'));
    expect(find.byTooltip('Reopen Pack'), findsOneWidget);
  });

  testWidgets('a star, and finishing, reopening and deleting from the page', (tester) async {
    final home = await _open(tester, 'Send the school form');
    await tapOn(tester, find.byTooltip('Star Send the school form'));
    expect(home.book.findTask('demo-form')!.isStarred, isTrue);

    await tapOn(tester, find.text('Mark completed'));
    expect(find.byType(TaskDetails), findsNothing);
    expect(find.text('Undo'), findsOneWidget);
    // The message and the reward lie over the button until they go away.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tapOn(tester, find.text('Completed (1)'));
    await tapOn(tester, find.text('Send the school form'));
    await tapOn(tester, find.text('Reopen'));
    expect(home.book.findTask('demo-form')!.isCompleted, isFalse);

    await tapOn(tester, find.byTooltip('Delete task'));
    expect(home.book.findTask('demo-form'), isNull);
    await tapOn(tester, find.text('Undo'));
    expect(find.widgetWithText(TaskRow, 'Send the school form'), findsOneWidget);
  });

  testWidgets('a task that another device deleted says so', (tester) async {
    final home = FakeTasksApi(now: testNow);
    final data = await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.text('Send the school form'));
    home.book.deleteTask('demo-form');
    await data.refresh();
    await tester.pumpAndSettle();
    expect(find.text('This task was deleted.'), findsOneWidget);
  });

  testWidgets('only web links open', (tester) async {
    final opened = <Uri>[];
    final realOpener = openInBrowser;
    openInBrowser = (address) async {
      opened.add(address);
      return true;
    };
    addTearDown(() => openInBrowser = realOpener);
    final home = FakeTasksApi(now: testNow);
    home.book.changeTask('demo-form', {
      'links': [
        {'url': 'https://example.com/mail', 'title': 'The mail'},
        {'url': 'javascript:alert(1)', 'title': 'A script'},
        {'url': 'tel:123', 'title': ''},
      ],
    }, testNow());
    await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.text('Send the school form'));

    await tapOn(tester, find.text('A script'));
    await tapOn(tester, find.text('tel:123'));
    expect(opened, isEmpty);
    await tapOn(tester, find.text('The mail'));
    expect(opened, [Uri.parse('https://example.com/mail')]);
  });

  /// Each is a change that fits here, but not with what another device did.
  final refusals = {
    'needs_date': (
      taskId: 'demo-form',
      atHome: {'date': null},
      change: (WidgetTester tester) async {
        await tapOn(tester, find.text('Time'));
        await tapOn(tester, find.text('OK'));
      },
      words: 'A time or a repeat needs a date.',
    ),
    'repeats_with_deadline': (
      taskId: 'demo-form',
      atHome: {'deadline': '2027-01-11'},
      change: (WidgetTester tester) => _pickRepeat(tester, 'Every day'),
      words: "A repeating task can't have a deadline.",
    ),
  };
  refusals.forEach((code, refusal) {
    testWidgets('home refuses with $code, and the app says why', (tester) async {
      final home = await _open(tester, 'Send the school form');
      home.book.changeTask(refusal.taskId, refusal.atHome, testNow());
      await refusal.change(tester);
      await tester.pumpAndSettle();
      expect(find.text(refusal.words), findsWidgets);
    });
  });

  testWidgets('home refuses a subtask under a subtask, and the app says why', (tester) async {
    final home = await _open(tester, 'Send the school form');
    home.book.addTask({'id': 'a-parent', 'list_id': 'demo-tasks', 'title': 'Post'}, testNow());
    home.book.moveTask('demo-form', const TaskPlace(listId: 'demo-tasks', parentId: 'a-parent'));
    await tapOn(tester, find.text('Add a subtask'));
    await _type(tester, 'New subtask', 'Find a pen');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text("A subtask can't have subtasks."), findsOneWidget);
  });
}
