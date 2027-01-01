// Moving lists by dragging their names and by their menu.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/ui/list_choice.dart';
import 'package:kevintasks/ui/list_drag.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Narrow enough for the tabs, and wide enough to show all three of them.
const _tabsSize = Size(600, 915);

/// A home with the lists My Tasks, Groceries and Work.
FakeTasksApi _makeHome() {
  final home = FakeTasksApi(now: testNow);
  home.book.addList({'id': 'work', 'title': 'Work'});
  return home;
}

List<String> _titlesAtHome(FakeTasksApi home) => [for (final list in home.book.lists) list.title];

Finder _name(String title) => find.widgetWithText(DraggableList, title);

/// The titles of the lists as they are on the screen, in their order.
List<String> _titlesOnScreen(WidgetTester tester) => [
  for (final name in tester.widgetList<DraggableList>(find.byType(DraggableList))) name.list.title,
];

/// Drags the name of a list to [end]. A finger holds it first.
Future<void> _dragTo(
  WidgetTester tester,
  String title,
  Offset end, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(_name(title)), kind: kind);
  if (kind == PointerDeviceKind.touch) {
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  }
  await gesture.moveBy(const Offset(20, 20));
  await tester.pump();
  await gesture.moveTo(end);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

Offset _startOf(WidgetTester tester, String title) =>
    tester.getTopLeft(_name(title)) + const Offset(6, 6);
Offset _endOf(WidgetTester tester, String title) =>
    tester.getBottomRight(_name(title)) - const Offset(6, 12);

Future<void> _pickForList(WidgetTester tester, String title, String choice) async {
  await tapOn(tester, find.byTooltip('$title menu'));
  await tapOn(tester, find.widgetWithText(MenuItemButton, choice));
}

void main() {
  testWidgets('a finger drags a tab before and after the others', (tester) async {
    final home = _makeHome();
    await openTasks(tester, _tabsSize, home);

    await _dragTo(tester, 'Work', _startOf(tester, 'My Tasks'));
    expect(_titlesAtHome(home), ['Work', 'My Tasks', 'Groceries']);
    expect(_titlesOnScreen(tester), ['Work', 'My Tasks', 'Groceries']);

    await _dragTo(tester, 'Work', _endOf(tester, 'My Tasks'));
    expect(_titlesAtHome(home), ['My Tasks', 'Work', 'Groceries']);
  });

  testWidgets('a tab that lands where it was changes nothing', (tester) async {
    final home = _makeHome();
    final data = await openTasks(tester, _tabsSize, home);
    home.isAway = true;
    await _dragTo(tester, 'Groceries', _endOf(tester, 'My Tasks'));
    await _dragTo(tester, 'Groceries', _startOf(tester, 'Work'));
    expect(data.waitingCount, 0);
  });

  testWidgets('a held tab scrolls the others into sight', (tester) async {
    final home = _makeHome();
    for (final title in ['Garden', 'Holidays', 'Books to read']) {
      home.book.addList({'id': title, 'title': title});
    }
    await openTasks(tester, phoneSize, home);
    final tabs = find.descendant(of: find.byType(ListTabs), matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(tabs).position;
    expect(position.pixels, lessThan(position.maxScrollExtent));

    final gesture = await tester.startGesture(tester.getCenter(_name('My Tasks')));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(Offset(phoneSize.width - 5, tester.getCenter(_name('My Tasks')).dy));
    for (var frame = 0; frame < 100; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(position.pixels, position.maxScrollExtent);
    await gesture.moveTo(_endOf(tester, 'Books to read'));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_titlesAtHome(home).last, 'My Tasks');
  });

  testWidgets('a list that is deleted while it is held stops the scrolling', (tester) async {
    final home = _makeHome();
    for (final title in ['Garden', 'Holidays', 'Books to read']) {
      home.book.addList({'id': title, 'title': title});
    }
    final data = await openTasks(tester, phoneSize, home);
    final tabs = find.descendant(of: find.byType(ListTabs), matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(tabs).position;

    final middle = tester.getCenter(_name('Groceries'));
    final gesture = await tester.startGesture(middle);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(Offset(phoneSize.width - 5, middle.dy));
    await tester.pump(const Duration(milliseconds: 50));

    home.book.deleteList('demo-groceries');
    await data.refresh();
    for (var frame = 0; frame < 100; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_name('Groceries'), findsNothing);
    expect(position.pixels, lessThan(position.maxScrollExtent));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a mouse drags a list at the side at once', (tester) async {
    final home = _makeHome();
    await openTasks(tester, computerSize, home);
    await _dragTo(tester, 'Work', _startOf(tester, 'Groceries'), kind: PointerDeviceKind.mouse);
    expect(_titlesAtHome(home), ['My Tasks', 'Work', 'Groceries']);
    expect(_titlesOnScreen(tester), ['My Tasks', 'Work', 'Groceries']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a move away from home shows at once and is sent later', (tester) async {
    final home = _makeHome();
    final data = await openTasks(tester, _tabsSize, home);
    home.isAway = true;
    await _dragTo(tester, 'Work', _startOf(tester, 'My Tasks'));
    expect(_titlesOnScreen(tester), ['Work', 'My Tasks', 'Groceries']);
    expect(_titlesAtHome(home), ['My Tasks', 'Groceries', 'Work']);

    home.isAway = false;
    await data.refresh();
    expect(_titlesAtHome(home), ['Work', 'My Tasks', 'Groceries']);
  });

  testWidgets('the menu moves a list without dragging', (tester) async {
    final home = _makeHome();
    await openTasks(tester, _tabsSize, home);
    await _pickForList(tester, 'My Tasks', 'Move list later');
    expect(_titlesAtHome(home), ['Groceries', 'My Tasks', 'Work']);
    await _pickForList(tester, 'My Tasks', 'Move list earlier');
    expect(_titlesAtHome(home), ['My Tasks', 'Groceries', 'Work']);

    await tapOn(tester, find.byTooltip('My Tasks menu'));
    final earlier = find.widgetWithText(MenuItemButton, 'Move list earlier');
    expect(tester.widget<MenuItemButton>(earlier).onPressed, isNull);
  });
}
