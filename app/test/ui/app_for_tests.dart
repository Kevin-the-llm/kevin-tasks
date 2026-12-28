// The whole app in a test, on a phone or a computer.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/channel.dart';
import 'package:kevintasks/ui/app.dart';
import 'package:kevintasks/ui/look.dart';
import 'package:kevintasks/ui/tasks_screen.dart';
import 'package:material_ui/material_ui.dart';

const phoneSize = Size(412, 915);
const computerSize = Size(1440, 900);

/// The time for the whole app in a test. It stands still.
DateTime testNow() => DateTime(2027, 1, 4, 12, 10);

void _useScreen(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  _usePhoneWithNotices(tester);
}

/// Answers like Android when the person allowed notifications.
void _usePhoneWithNotices(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    platformChannel,
    (call) async => call.method == 'noticeState' ? 'on' : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
}

/// Opens the app on its sign-in screen.
Future<void> openApp(WidgetTester tester, Size size) async {
  _useScreen(tester, size);
  final cache = TasksCache(MemorySealedBox());
  final signIn = KevinSignIn.inMemory(makeSignInSettings(cache));
  addTearDown(signIn.dispose);
  await tester.pumpWidget(KevinApp(signIn: signIn, cache: cache, now: testNow));
}

/// Opens the app and starts the demo.
Future<void> openDemo(WidgetTester tester, Size size) async {
  await openApp(tester, size);
  await tapOn(tester, find.textContaining('Try the demo'));
}

/// Opens the lists on a home that the test can change.
Future<TasksData> openTasks(WidgetTester tester, Size size, FakeTasksApi api) async {
  _useScreen(tester, size);
  final data = TasksData(api, now: testNow);
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: tasksTheme(Brightness.light),
      home: TasksScreen(data: data, onSignOut: (_) {}),
    ),
  );
  await data.start();
  await tester.pumpAndSettle();
  return data;
}

/// Taps something, and waits until the screen is still again.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the page until something is on the screen. A long page makes only the
/// rows that can be seen.
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  final page = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(finder, 100, scrollable: page.first);
}
