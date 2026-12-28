// The import from Google, on its screens.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/google_access.dart';
import 'package:kevintasks/ui/google_import_screen.dart';
import 'package:kevintasks/ui/tasks_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

class _BrokenAccess extends DemoGoogleAccess {
  @override
  Future<String?> askForToken() async => throw const GoogleAccessFailed();
}

Future<TasksData> _import(WidgetTester tester) async {
  final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
  await tapOn(tester, find.byTooltip('Settings'));
  await tapOn(tester, find.text('Import from Google Tasks'));
  return data;
}

void main() {
  testWidgets('a person brings in lists, and adds what Google keeps back', (tester) async {
    final data = await _import(tester);
    await tapOn(tester, find.text('Football'));
    await tapOn(tester, find.text('Import'));
    expect(find.text('Check these tasks'), findsOneWidget);
    expect(find.text('Mon 4 Jan, from House'), findsOneWidget);
    expect(find.text('0 of 1 changed'), findsOneWidget);

    await tapOn(tester, find.text('Time'));
    await tapOn(tester, find.text('OK'));
    await tapOn(tester, find.text('Repeat'));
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

  testWidgets('what is left for later is in the settings', (tester) async {
    await _import(tester);
    await tapOn(tester, find.text('Import'));
    await tapOn(tester, find.text('Later'));
    await tapOn(tester, find.text('Close'));
    await tapOn(tester, find.text('Check imported tasks (1)'));
    expect(find.text('Put the bins out'), findsOneWidget);
  });

  testWidgets('a phone without the sign-in of Google says so', (tester) async {
    final data = await openTasks(tester, phoneSize, FakeTasksApi(now: testNow));
    final context = tester.element(find.byType(TasksScreen));
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GoogleImportScreen(data: data, access: _BrokenAccess()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(googleAccessFailedWords), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
