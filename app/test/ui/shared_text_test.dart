// The sheet for a new task that starts with what another app shared.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/shared_text.dart';
import 'package:kevintasks/ui/add_task.dart';
import 'package:kevintasks/ui/tasks_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

void main() {
  testWidgets('shared text waits in the sheet until the person saves it', (tester) async {
    final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
    final context = tester.element(find.byType(TasksScreen));
    final draft = readSharedText('For four\nhttps://example.com/soup', subject: 'Onion soup');
    openAddTask(context, data, data.defaultList!, draft: draft);
    await tester.pumpAndSettle();
    expect(find.text('Onion soup'), findsOneWidget);
    expect(find.text('For four'), findsOneWidget);
    expect(find.text('1 link'), findsOneWidget);
    expect(data.openTasks(data.defaultList!.id).any((task) => task.title == 'Onion soup'), isFalse);

    await tapOn(tester, find.widgetWithText(FilledButton, 'Save'));
    final task = data.openTasks(data.defaultList!.id).first;
    expect(task.title, 'Onion soup');
    expect(task.notes, 'For four');
    expect(task.links.single.url, 'https://example.com/soup');
  });

  testWidgets('the link can be left out', (tester) async {
    final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
    final context = tester.element(find.byType(TasksScreen));
    openAddTask(context, data, data.defaultList!, draft: readSharedText('https://example.com'));
    await tester.pumpAndSettle();
    await tapOn(tester, find.byTooltip('Remove 1 link'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(data.openTasks(data.defaultList!.id).first.links, isEmpty);
  });
}
