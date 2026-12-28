// The app for someone who uses large text, only a keyboard, or a screen reader.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/ui/list_choice.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Uses [brightness] and text of twice its size for one test.
void _useLargeText(WidgetTester tester, Brightness brightness) {
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// Checks that nothing is cut off, all words can be read, and every button says
/// what it does and is large enough for a finger.
Future<void> _checkScreen(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a phone with large text can be read, ${brightness.name}', (tester) async {
      _useLargeText(tester, brightness);
      final semantics = tester.ensureSemantics();
      await openDemo(tester, phoneSize);
      await _checkScreen(tester);

      final tick = find.byTooltip('Complete Send the school form');
      await scrollTo(tester, tick);
      await tapOn(tester, tick);
      await _checkScreen(tester);
      // The message with Undo lies over the page for a while, and then the reward.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _checkScreen(tester);
      await tester.pump(const Duration(seconds: 4));
      await scrollTo(tester, find.text('Completed (1)'));
      await tapOn(tester, find.text('Completed (1)'));
      await _checkScreen(tester);

      await tapOn(tester, find.text('Habits'));
      await _checkScreen(tester);
      await tapOn(tester, find.text('Take the stairs'));
      await _checkScreen(tester);
      await tapOn(tester, find.byTooltip('Back'));

      await tapOn(tester, find.bySemanticsLabel('Starred'));
      await _checkScreen(tester);

      await tapOn(tester, find.text('Plan the trip to Lyon'));
      await _checkScreen(tester);
      await tapOn(tester, find.byTooltip('Back'));

      await tapOn(tester, find.byTooltip('Settings'));
      await _checkScreen(tester);
      await tester.scrollUntilVisible(find.text('alex, level 14'), 100);
      await tapOn(tester, find.text('alex, level 14'));
      await _checkScreen(tester);
      await tapOn(tester, find.byTooltip('Back'));
      await tapOn(tester, find.byTooltip('Back'));

      await tapOn(tester, find.byTooltip('Add a task'));
      await _checkScreen(tester);
      semantics.dispose();
    });

    testWidgets('a computer with large text can be read, ${brightness.name}', (tester) async {
      _useLargeText(tester, brightness);
      final semantics = tester.ensureSemantics();
      await openDemo(tester, computerSize);
      await _checkScreen(tester);
      final groceries = find.widgetWithText(ListTile, 'Groceries');
      final side = find.descendant(of: find.byType(SideLists), matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(groceries, 100, scrollable: side);
      await tapOn(tester, groceries);
      await _checkScreen(tester);
      semantics.dispose();
    });
  }

  testWidgets('the tab that is chosen says so', (tester) async {
    final semantics = tester.ensureSemantics();
    await openDemo(tester, phoneSize);
    expect(
      tester.getSemantics(find.text('Groceries')),
      isSemantics(isSelected: false, isButton: true),
    );
    await tapOn(tester, find.text('Groceries'));
    expect(
      tester.getSemantics(find.text('Groceries').first),
      isSemantics(isSelected: true, isButton: true),
    );
    semantics.dispose();
  });

  testWidgets('a keyboard alone finishes a task', (tester) async {
    await openDemo(tester, computerSize);
    final tick = find.byTooltip('Complete Send the school form');
    for (var presses = 0; presses < 60; presses++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      final button = focused?.findAncestorWidgetOfExactType<IconButton>();
      if (button?.tooltip == 'Complete Send the school form') break;
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tick, findsNothing);
    expect(find.text('Task completed'), findsOneWidget);
  });
}
