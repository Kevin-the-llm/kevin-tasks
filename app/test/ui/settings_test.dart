// The settings, and the reminders that the page shows itself.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/reminder_watch.dart';
import 'package:kevintasks/ui/look.dart';
import 'package:kevintasks/ui/reminder_banner.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

void main() {
  testWidgets('a person changes when to be reminded, and the time zone', (tester) async {
    final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Remind of tasks without a time'));
    expect(data.settings.remindsWithoutTime, isFalse);

    await tapOn(tester, find.text('9:00 am'));
    await tapOn(tester, find.text('PM'));
    await tapOn(tester, find.text('OK'));
    expect(data.settings.dayReminderTime, '21:00');
    expect(find.text('9:00 pm'), findsOneWidget);

    await tapOn(tester, find.text('Time zone'));
    await tester.enterText(find.byType(TextField), 'new y');
    await tapOn(tester, find.text('New York'));
    expect(data.settings.timeZone, 'America/New_York');
    expect(find.text('New York'), findsOneWidget);
  });

  testWidgets('away from home a setting stays as it is, with a message', (tester) async {
    final home = FakeTasksApi(now: testNow);
    final data = await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.byTooltip('Settings'));
    home.isAway = true;
    await tapOn(tester, find.text('Remind of tasks without a time'));
    expect(data.settings.remindsWithoutTime, isTrue);
    expect(find.textContaining("Can't reach home right now"), findsOneWidget);
  });

  testWidgets('Done on a reminder in the page finishes its task', (tester) async {
    final data = TasksData(FakeTasksApi(now: testNow), now: testNow);
    addTearDown(data.dispose);
    await data.start();
    final ringer = PageRinger(now: testNow);
    addTearDown(ringer.dispose);
    await ringer.plan(
      [
        PlannedReminder(
          key: 'plants',
          at: DateTime.utc(2027, 1, 4, 12),
          taskId: 'demo-plants',
          date: data.today,
          title: 'Water the plants',
          text: 'Today, in My Tasks',
        ),
      ],
      {'plants'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: tasksTheme(Brightness.light),
        home: Scaffold(
          body: ReminderBanner(data: data, ringer: ringer),
        ),
      ),
    );
    expect(find.text('Water the plants'), findsOneWidget);
    await tapOn(tester, find.text('Done'));
    expect(find.text('Water the plants'), findsNothing);
    expect(data.findTask('demo-plants')!.date, isNot(data.today));
  });
}
