// The QA test: the real app, used the way a person would, on a test phone and
// in a browser. scripts/qa-phone.sh and scripts/qa-website.sh run it.
//
// Add each new screen as a step in main, in the order a person gets there.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevintasks/main.dart' as app;
import 'package:kevintasks/ui/app.dart';
import 'package:kevintasks/ui/list_drag.dart';
import 'package:kevintasks/ui/task_drag.dart';
import 'package:material_ui/material_ui.dart';

/// The round button of a phone, or the row in the first list of a wide window.
Finder get _addButton {
  final roundButton = find.byType(FloatingActionButton);
  if (roundButton.evaluate().isNotEmpty) return roundButton;
  return find.text('Add a task').first;
}

/// The words on the screen, so a failed run says where it stopped.
String _wordsOnScreen() {
  final words = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final text = element.widget as Text;
    if (text.data != null) words.add(text.data!);
  }
  return words.join(' | ');
}

/// Fails with [reason]. A release build of the website drops the words of an
/// error, so test_driver/integration_test.dart gets them separately.
Never _failWith(String reason) {
  _report(reason);
  fail(reason);
}

/// Gives test_driver/integration_test.dart the [reason] to print if the run fails.
/// Null clears it, so a run that passes prints nothing.
void _report(String? reason) {
  IntegrationTestWidgetsFlutterBinding.instance.reportData = {'reason': reason};
}

/// Waits until [isDone]. Fails with [reason] if that never happens. Not
/// pumpAndSettle, which fails while a spinner turns.
Future<void> _waitUntil(WidgetTester tester, bool Function() isDone, String reason) async {
  const timeout = Duration(seconds: 60);
  final deadline = DateTime.now().add(timeout);
  // Another error can come before the wait or right after it.
  _report('An error around this wait: $reason');
  while (!isDone()) {
    if (DateTime.now().isAfter(deadline)) {
      _failWith('$reason after ${timeout.inSeconds} seconds. It shows: ${_wordsOnScreen()}');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _waitFor(WidgetTester tester, Finder finder) =>
    _waitUntil(tester, () => finder.evaluate().isNotEmpty, 'Not on the screen: $finder');

Future<void> _waitUntilGone(WidgetTester tester, Finder finder) =>
    _waitUntil(tester, () => finder.evaluate().isEmpty, 'Still on the screen: $finder');

/// Taps [finder] once it is on the screen.
Future<void> _tapWhenShown(WidgetTester tester, Finder finder) async {
  // While one screen slides over another, both can have it.
  await _waitUntil(tester, () => finder.evaluate().length == 1, 'Not there once: $finder');
  await tester.ensureVisible(finder);
  await tester.pump();
  // Something else can be over it while a screen or a message slides in.
  final reachable = finder.hitTestable();
  await _waitUntil(tester, () => reachable.evaluate().isNotEmpty, 'Can not be tapped: $finder');
  await tester.tap(finder);
  // Starts what the tap does, or the next step still sees the old screen.
  await tester.pump();
}

/// Types [text] in a field, in place of what it holds. Not enterText: in a
/// browser the page's own field stays empty then, and empties this one again.
Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await _tapWhenShown(tester, field);
  final editable = find.descendant(of: field, matching: find.byType(EditableText));
  // The keyboard of a phone hides the field until the page has scrolled to it.
  await _waitFor(tester, editable);
  tester
      .state<EditableTextState>(editable)
      .userUpdateTextEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
        SelectionChangedCause.keyboard,
      );
  await tester.pump();
}

/// Starts the app and waits for the sign-in screen.
Future<void> _openApp(WidgetTester tester) async {
  await app.main();
  await _waitFor(tester, find.widgetWithText(TextField, 'Password'));
}

/// Goes past sign-in with the demo, because no server runs during this test.
Future<void> _openDemo(WidgetTester tester) async {
  final demoButton = find.textContaining('Try the demo');
  await tester.ensureVisible(demoButton);
  await tester.tap(demoButton);
  await _waitFor(tester, find.text(appTitle));
  await _waitFor(tester, find.text('Water the plants'));
}

/// Adds a task, and finds it in the list.
Future<void> _addTask(WidgetTester tester, String title) async {
  await _tapWhenShown(tester, _addButton);
  final titleField = find.widgetWithText(TextField, 'New task in My Tasks');
  await _type(tester, titleField, title);
  await _tapWhenShown(tester, find.widgetWithText(FilledButton, 'Save'));
  await _waitFor(tester, find.byTooltip('Complete $title'));
}

/// Opens a task, and gives it details, a date, a tag and a subtask.
Future<void> _fillInTask(WidgetTester tester, String title) async {
  await _tapWhenShown(tester, find.text(title));
  await _type(tester, find.widgetWithText(TextField, 'Details'), 'About Sunday');
  await _tapWhenShown(tester, find.text('Date'));
  await _tapWhenShown(tester, find.text('OK'));
  await _waitFor(tester, find.text('Today'));
  await _tapWhenShown(tester, find.widgetWithText(InputChip, 'Tag'));
  await _tapWhenShown(tester, find.text('New tag…'));
  final tagField = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
  await _type(tester, tagField, 'Wall');
  await _tapWhenShown(tester, find.text('Add it'));
  await _waitFor(tester, find.byTooltip('Remove Wall'));
  await _tapWhenShown(tester, find.text('Add a subtask'));
  await _type(tester, find.widgetWithText(TextField, 'New subtask'), 'Find the number');
  await _tapWhenShown(tester, find.byTooltip('Add the subtask'));
  await _waitFor(tester, find.byTooltip('Complete Find the number'));
  await _tapWhenShown(tester, find.byTooltip('Back'));
  await _waitFor(tester, find.text('About Sunday'));
  await _waitFor(tester, find.text('Wall'));
}

/// Sorts the first list by date, and back.
Future<void> _sortByDate(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Sort My Tasks'));
  await _tapWhenShown(tester, find.widgetWithText(MenuItemButton, 'Date'));
  await _waitFor(tester, find.text('Late'));
  await _tapWhenShown(tester, find.byTooltip('Sort My Tasks'));
  await _tapWhenShown(tester, find.widgetWithText(MenuItemButton, 'My order'));
  await _waitUntilGone(tester, find.text('Late'));
}

/// Moves a task down with its menu.
Future<void> _moveTaskDown(WidgetTester tester, String title) async {
  await tester.longPress(find.text(title));
  await _tapWhenShown(tester, find.widgetWithText(MenuItemButton, 'Move down'));
  await _waitUntilGone(tester, find.text('Move down'));
}

/// Drags a list before the other one, and back.
Future<void> _dragLists(WidgetTester tester) async {
  await _dragListBefore(tester, 'Groceries', 'My Tasks');
  await _dragListBefore(tester, 'My Tasks', 'Groceries');
}

/// Drags the name of a list with a finger that holds it first, or with a mouse.
Future<void> _dragListBefore(WidgetTester tester, String title, String nextTitle) async {
  final name = find.widgetWithText(DraggableList, title);
  final nextName = find.widgetWithText(DraggableList, nextTitle);
  final gesture = await tester.startGesture(
    tester.getCenter(name),
    kind: dragsAtOnce ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
  );
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 300));
  final way = tester.getTopLeft(nextName) + const Offset(8, 8) - tester.getCenter(name);
  const steps = 10;
  for (var step = 0; step < steps; step++) {
    await gesture.moveBy(way / steps.toDouble());
    await tester.pump(const Duration(milliseconds: 50));
  }
  await gesture.up();

  // The names are beside each other on a phone, and under each other in a wide window.
  bool isBefore() {
    final place = tester.getTopLeft(name);
    final nextPlace = tester.getTopLeft(nextName);
    return place.dx < nextPlace.dx || place.dy < nextPlace.dy;
  }

  await _waitUntil(tester, isBefore, '$title is not before $nextTitle');
}

/// Finishes a task with a subtask, and finds it among the completed ones.
Future<void> _finishTask(WidgetTester tester, String title) async {
  await _tapWhenShown(tester, find.byTooltip('Complete $title'));
  await _waitFor(tester, find.text('Task completed'));
  // The message lies over the page until it goes away.
  await _waitUntilGone(tester, find.text('Task completed'));
  await _tapWhenShown(tester, find.text('Completed (2)'));
  await _waitFor(tester, find.byTooltip('Reopen $title'));
}

/// Opens the settings, and changes a reminder setting and the time zone.
Future<void> _changeSettings(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Settings'));
  final remindsWithoutTime = find.byType(Switch);
  await _tapWhenShown(tester, remindsWithoutTime);
  await _waitUntil(
    tester,
    () => !tester.widget<Switch>(remindsWithoutTime).value,
    'The setting did not change',
  );
  await _tapWhenShown(tester, find.text('Time zone'));
  await _type(tester, find.widgetWithText(TextField, 'City or time zone'), 'new y');
  await _tapWhenShown(tester, find.text('New York'));
  // Also gone from the list, which closes.
  await _waitUntilGone(tester, find.byType(TextField));
  await _waitFor(tester, find.text('New York'));
}

/// Brings in the lists that the demo has at Google, and leaves the check for later.
Future<void> _importFromGoogle(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Import from Google'));
  await _tapWhenShown(tester, find.widgetWithText(FilledButton, 'Import from Google'));
  await _tapWhenShown(tester, find.widgetWithText(FilledButton, 'Import'));
  await _waitFor(tester, find.text('Put the bins out'));
  await _tapWhenShown(tester, find.widgetWithText(InputChip, 'Star'));
  await _waitFor(tester, find.text('1 of 1 changed'));
  await _tapWhenShown(tester, find.text('Later'));
  await _tapWhenShown(tester, find.text('Close'));
  await _waitFor(tester, find.text('Check imported tasks (2)'));
}

/// Disconnects the demo's account at Habitica, and connects it again.
Future<void> _connectHabitica(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('alex, level 14'));
  await _waitFor(tester, find.text('Lists in Habitica'));
  await tester.scrollUntilVisible(
    find.text('Disconnect'),
    100,
    scrollable: find.byType(Scrollable).last,
  );
  await _tapWhenShown(tester, find.text('Disconnect'));
  await _tapWhenShown(tester, find.text('Leave them there'));
  await _type(tester, find.widgetWithText(TextField, 'Username or email'), 'alex');
  await _type(tester, find.widgetWithText(TextField, 'Password'), 'made up');
  await _tapWhenShown(tester, find.text('Log in with Habitica'));
  await _tapWhenShown(tester, find.text('Connect'));
  await _waitFor(tester, find.text('Lists in Habitica'));
  await _tapWhenShown(tester, find.byTooltip('Back'));
  await _waitFor(tester, find.text('alex, level 14'));
}

/// Leaves the settings for the Habits, taps one, and makes and deletes another.
Future<void> _useHabits(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Back'));
  await _tapWhenShown(tester, find.text('Habits'));
  await _tapWhenShown(tester, find.byTooltip('Plus for Drink a glass of water'));
  await _waitFor(tester, find.text('4 plus today'));
  await _tapWhenShown(tester, find.byTooltip('Minus for Take the stairs'));
  await _waitFor(tester, find.text('4 plus, 2 minus this week'));
  // The message about the reward lies over the button until it goes away.
  await _waitUntilGone(tester, find.byType(SnackBar));

  await _tapWhenShown(tester, find.byTooltip('Add a Habit'));
  await _type(tester, find.widgetWithText(TextField, 'Habit'), 'Read a page');
  await _tapWhenShown(tester, find.widgetWithText(FilledButton, 'Save'));
  await _tapWhenShown(tester, find.text('Read a page'));
  await _tapWhenShown(tester, find.byTooltip('Delete Habit'));
  await _tapWhenShown(tester, find.widgetWithText(TextButton, 'Delete'));
  await _waitUntilGone(tester, find.text('Read a page'));
  await _tapWhenShown(tester, find.byTooltip('Settings'));
}

/// Signs out in the settings, which goes back to the sign-in screen.
Future<void> _signOut(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Sign out'));
  await _waitFor(tester, find.widgetWithText(TextField, 'Password'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a person uses each screen, from the sign-in to the sign-out', (tester) async {
    await _openApp(tester);
    await _openDemo(tester);
    await _addTask(tester, 'Call Ana');
    await _fillInTask(tester, 'Call Ana');
    await _sortByDate(tester);
    await _moveTaskDown(tester, 'Call Ana');
    await _dragLists(tester);
    await _finishTask(tester, 'Call Ana');
    await _changeSettings(tester);
    await _importFromGoogle(tester);
    await _connectHabitica(tester);
    await _useHabits(tester);
    await _signOut(tester);
    _report(null);
    // The test fails if the page still holds this at the end.
    app.webSemantics?.dispose();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
