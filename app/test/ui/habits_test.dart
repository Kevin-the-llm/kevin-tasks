// The Habits at Habitica: when they show, their taps, and changing them.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/demo_tasks.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/habitica.dart';
import 'package:kevintasks/data/habits.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

late FakeTasksApi _home;

/// A home where each tap waits until the test lets it through.
class _SlowHome extends FakeTasksApi {
  _SlowHome() : super(now: testNow);

  var gate = Completer<void>();

  @override
  Future<Habitica> scoreHabit(String habitId, {required bool isPlus}) async {
    await gate.future;
    return super.scoreHabit(habitId, isPlus: isPlus);
  }
}

Future<TasksData> _openWith(WidgetTester tester, Habitica? account, {Size size = phoneSize}) {
  _home = FakeTasksApi(now: testNow)..account = account;
  return openTasks(tester, size, _home);
}

Future<void> _openHabits(WidgetTester tester, {Size size = phoneSize}) async {
  await _openWith(tester, demoHabitica(testNow()), size: size);
  await tapOn(tester, find.text('Habits'));
}

void main() {
  const off = Habitica(state: HabiticaState.off);
  for (final (name, account) in [('no Habitica', null), ('no account', off)]) {
    for (final size in [phoneSize, computerSize]) {
      testWidgets('with $name there are no Habits, ${size.width}', (tester) async {
        await _openWith(tester, account, size: size);
        expect(find.text('Habits'), findsNothing);
      });
    }
  }

  testWidgets('each Habit has its sides and its counts', (tester) async {
    await _openHabits(tester);
    expect(find.text('3 plus today'), findsOneWidget);
    expect(find.text('4 plus, 1 minus this week'), findsOneWidget);
    expect(find.byTooltip('Minus for Drink a glass of water'), findsNothing);
    expect(find.byTooltip('Plus for Snacks after dinner'), findsNothing);
  });

  testWidgets('every tap counts, and shows its reward at once', (tester) async {
    await _openHabits(tester);
    await tapOn(tester, find.byTooltip('Plus for Take the stairs'));
    await tapOn(tester, find.byTooltip('Plus for Take the stairs'));
    expect(find.text('6 plus, 1 minus this week'), findsOneWidget);
    expect(find.text('+6 XP, +1 gold'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Minus for Take the stairs'));
    expect(find.text('6 plus, 2 minus this week'), findsOneWidget);
    // It takes the place of the ones before.
    expect(find.text('-1 health'), findsOneWidget);
    expect(find.text('+6 XP, +1 gold'), findsNothing);
    expect(_home.habitList[1].plusCount, 6);
  });

  testWidgets('a tap shows before Habitica answers, and is not counted twice', (tester) async {
    final home = _SlowHome();
    final data = await openTasks(tester, phoneSize, home);
    await tapOn(tester, find.text('Habits'));
    await tapOn(tester, find.byTooltip('Plus for Drink a glass of water'));
    expect(find.text('4 plus today'), findsOneWidget);
    unawaited(data.habitica.habits.load());
    home.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('4 plus today'), findsOneWidget);
  });

  testWidgets('a tap away from home is taken back, and not sent later', (tester) async {
    await _openHabits(tester);
    _home.isAway = true;
    await tapOn(tester, find.byTooltip('Plus for Drink a glass of water'));
    expect(find.textContaining("Can't reach home"), findsOneWidget);
    expect(find.text('3 plus today'), findsOneWidget);
    expect(find.text("Can't get your Habits from Habitica right now."), findsOneWidget);
    _home.isAway = false;
    await tapOn(tester, find.text('Try again'));
    expect(find.text('3 plus today'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a person makes a Habit, changes it and deletes it', (tester) async {
    await _openHabits(tester);
    await tapOn(tester, find.byTooltip('Add a Habit'));
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Habit'), ' Read a page ');
    await tapOn(tester, find.text('Plus'));
    // Without a side there would be nothing to tap.
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tapOn(tester, find.text('Minus'));
    await tapOn(tester, find.text('Count again from 0'));
    await tapOn(tester, find.text('Every month'));
    await tapOn(tester, find.text('Hard'));
    await tapOn(tester, save);
    expect(find.text('0 minus this month'), findsOneWidget);
    final made = _home.habitList.first;
    expect((made.title, made.difficulty, made.hasPlus), ('Read a page', 'hard', false));

    await tapOn(tester, find.text('Read a page'));
    await tester.enterText(find.widgetWithText(TextField, 'Habit'), 'Read two pages');
    await tapOn(tester, save);
    expect(_home.habitList.first.title, 'Read two pages');

    await tapOn(tester, find.text('Read two pages'));
    await tapOn(tester, find.byTooltip('Delete Habit'));
    await tapOn(tester, find.text('Keep it'));
    expect(_home.habitList, hasLength(4));
    await tapOn(tester, find.byTooltip('Delete Habit'));
    await tapOn(tester, find.widgetWithText(TextButton, 'Delete'));
    expect(find.text('Read two pages'), findsNothing);
    expect(_home.habitList, hasLength(3));
  });

  testWidgets('a form that can not be saved stays open', (tester) async {
    await _openHabits(tester);
    await tapOn(tester, find.text('Drink a glass of water'));
    _home.isAway = true;
    await tapOn(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.textContaining("Can't reach home"), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
  });

  testWidgets('a Habit of a challenge can only be scored', (tester) async {
    await _openHabits(tester);
    expect(find.text('From a challenge or a group'), findsOneWidget);
    await tapOn(tester, find.text('Snacks after dinner'));
    expect(find.byTooltip('Delete Habit'), findsNothing);
    await tapOn(tester, find.byTooltip('Minus for Snacks after dinner'));
    expect(find.text('1 minus today'), findsOneWidget);
  });

  testWidgets('disconnecting takes the Habits away', (tester) async {
    final data = await _openWith(tester, demoHabitica(testNow()));
    await tapOn(tester, find.text('Habits'));
    await data.habitica.disconnect(deletesThere: false);
    await tester.pumpAndSettle();
    expect(find.text('Habits'), findsNothing);
    expect(find.text('Water the plants'), findsOneWidget);
    expect(data.habitica.habits.all, isNull);
  });

  test('an answer for the account before is not kept', () async {
    final home = FakeTasksApi(now: testNow);
    final habits = Habits(home, onChange: () {});
    final loading = habits.load();
    habits.forget();
    await loading;
    expect(habits.all, isNull);
  });

  testWidgets('a computer has them at the side', (tester) async {
    await _openHabits(tester, size: computerSize);
    expect(find.text('3 plus today'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Add a Habit'));
    expect(find.text('New Habit'), findsOneWidget);
  });
}
