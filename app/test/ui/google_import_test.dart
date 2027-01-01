// The import from Google, on its screens.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/google_access.dart';
import 'package:kevintasks/ui/google_import_screen.dart';
import 'package:kevintasks/ui/tasks_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// The button that asks Google. The screen's title has the same words.
final _startButton = find.widgetWithText(FilledButton, 'Import from Google');

class _BrokenAccess extends DemoGoogleAccess {
  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async =>
      throw const GoogleAccessFailed();
}

/// A person who says no in Google's window, and counts how often it opened.
class _RefusingAccess extends DemoGoogleAccess {
  int askedCount = 0;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async {
    askedCount += 1;
    return null;
  }
}

Future<TasksData> _import(WidgetTester tester) async {
  final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
  await tapOn(tester, find.byTooltip('Settings'));
  await tapOn(tester, find.text('Import from Google'));
  await tapOn(tester, _startButton);
  return data;
}

/// Opens the import with another way to ask Google.
Future<void> _openImport(WidgetTester tester, GoogleAccess access) async {
  final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
  final context = tester.element(find.byType(TasksScreen));
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => GoogleImportScreen(data: data, access: access),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a person brings in lists, and adds what Google keeps back', (tester) async {
    final data = await _import(tester);
    await tapOn(tester, find.text('Football'));
    await tapOn(tester, find.text('Import'));
    expect(find.text('Check these tasks'), findsOneWidget);
    expect(find.text('Mon 4 Jan, from House'), findsOneWidget);
    expect(find.text('0 of 1 changed'), findsOneWidget);
    expect(find.text('Do these repeat?'), findsOneWidget);
    expect(find.text('Finished 4 times, last for Mon 28 Dec 2026, from House'), findsOneWidget);

    await tapOn(tester, find.text('Time'));
    await tapOn(tester, find.text('OK'));
    await tapOn(tester, find.text('Repeat').first);
    await tapOn(tester, find.text('Every day'));
    await tapOn(tester, find.text('Star'));
    final bins = data.findTask('demo-bins')!;
    expect((bins.time, bins.isRepeating, bins.isStarred), ('09:00', true, true));
    expect(find.text('1 of 1 changed'), findsOneWidget);

    await tapOn(tester, find.text('Done'));
    expect(find.text('2 tasks came in'), findsOneWidget);
    await tapOn(tester, find.text('Close'));
    expect(find.textContaining('Check imported tasks'), findsNothing);
    expect(data.findList('demo-football'), isNull);
  });

  testWidgets('a finished task that looks like a repeating one is set up again', (tester) async {
    final data = await _import(tester);
    await tapOn(tester, find.text('Import'));
    await tapOn(tester, find.text('Repeat').last);
    await tapOn(tester, find.text('Every week on Monday'));
    expect(find.text('Do these repeat?'), findsNothing);
    expect(find.text('Water the plants'), findsOneWidget);
    expect(data.tasksToCheck.last.isRepeating, isTrue);
  });

  testWidgets("a finished task that doesn't repeat leaves the screen", (tester) async {
    final data = await _import(tester);
    await tapOn(tester, find.text('Import'));
    await tapOn(tester, find.text('Repeat').last);
    await tapOn(tester, find.text("Doesn't repeat"));
    expect(find.text('Water the plants'), findsNothing);
    expect(data.tasksToCheck, hasLength(1));
  });

  testWidgets('what is left for later is in the settings', (tester) async {
    await _import(tester);
    await tapOn(tester, find.text('Import'));
    await tapOn(tester, find.text('Later'));
    await tapOn(tester, find.text('Close'));
    await tapOn(tester, find.text('Check imported tasks (2)'));
    expect(find.text('Put the bins out'), findsOneWidget);
  });

  testWidgets('a home without its own client at Google offers no import', (tester) async {
    final home = FakeTasksApi(now: testNow)..googleClient = null;
    await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.byTooltip('Settings'));
    expect(find.text('Dates'), findsOneWidget);
    expect(find.text('Google Tasks'), findsNothing);
    expect(find.text('Import from Google'), findsNothing);
  });

  testWidgets('a phone without the sign-in of Google says so', (tester) async {
    await _openImport(tester, _BrokenAccess());
    await tapOn(tester, _startButton);
    expect(find.text(googleAccessFailedWords), findsOneWidget);
    expect(_startButton, findsOneWidget);
  });

  testWidgets("Google's window opens only after a tap, and a no leaves the button", (tester) async {
    final access = _RefusingAccess();
    await _openImport(tester, access);
    expect(access.askedCount, 0);
    await tapOn(tester, _startButton);
    expect(access.askedCount, 1);
    expect(_startButton, findsOneWidget);
  });
}
