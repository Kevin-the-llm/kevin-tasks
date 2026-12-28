// Habitica in the app: connecting it, each state, each question, and the rewards.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/demo_tasks.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/habitica.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _userId = '11111111-1111-4111-8111-111111111111';
const _apiToken = '22222222-2222-4222-8222-222222222222';

late FakeTasksApi _home;

/// Opens the lists with an account like this at home. Null is a home without Habitica.
Future<TasksData> _openWith(WidgetTester tester, Habitica? account) {
  _home = FakeTasksApi(now: testNow)..account = account;
  return openTasks(tester, phoneSize, _home);
}

Future<void> _openHabitica(WidgetTester tester, String words) async {
  await tapOn(tester, find.byTooltip('Settings'));
  await tapOn(tester, find.text(words));
}

Future<void> _checkLogin(WidgetTester tester, {String apiToken = _apiToken}) async {
  final other = find.text('Use an API token instead');
  if (other.evaluate().isNotEmpty) await tapOn(tester, other);
  await tester.enterText(find.widgetWithText(TextField, 'User ID'), ' $_userId ');
  await tester.enterText(find.widgetWithText(TextField, 'API token'), apiToken);
  await tapOn(tester, find.text('Check'));
}

Future<void> _logIn(WidgetTester tester, {String password = 'correct horse'}) async {
  await tester.enterText(find.widgetWithText(TextField, 'Username or email'), 'alex');
  await tester.enterText(find.widgetWithText(TextField, 'Password'), password);
  await tapOn(tester, find.text('Log in with Habitica'));
}

Finder _switchOf(String list) =>
    find.descendant(of: find.widgetWithText(MergeSemantics, list), matching: find.byType(Switch));

const _off = Habitica(state: HabiticaState.off);

void main() {
  final account = demoHabitica(testNow());

  testWidgets('without Habitica at home, nothing shows it', (tester) async {
    await _openWith(tester, null);
    await tapOn(tester, find.text('Water the plants'));
    expect(find.text('Difficulty in Habitica'), findsNothing);
    await tapOn(tester, find.byTooltip('Back'));
    await tapOn(tester, find.byTooltip('Settings'));
    expect(find.text('Habitica'), findsNothing);
  });

  testWidgets('a person connects an account, after seeing what that does', (tester) async {
    final data = await _openWith(tester, _off);
    await _openHabitica(tester, 'Not connected');
    await _checkLogin(tester, apiToken: 'my password');
    expect(find.textContaining('Copy both from Habitica'), findsOneWidget);

    await _checkLogin(tester);
    expect(find.text('9 To Dos and 3 Dailies from Habitica to here'), findsOneWidget);
    expect(find.text('From My Tasks, Groceries'), findsOneWidget);
    expect(find.text('1 repeating task becomes a Daily'), findsOneWidget);
    expect(data.habitica.isConnected, isFalse);

    await tapOn(tester, find.text('New tasks from Habitica go to'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Groceries'));
    await tapOn(tester, find.text('Connect'));
    expect(data.habitica.habitica!.newTasksListId, 'demo-groceries');
    expect(find.text('alex, level 14'), findsOneWidget);
  });

  testWidgets('a person logs in with their password', (tester) async {
    final data = await _openWith(tester, _off);
    await _openHabitica(tester, 'Not connected');
    await _logIn(tester, password: '');
    expect(find.text('Type your Habitica username and password.'), findsOneWidget);

    await _logIn(tester);
    expect(find.text('Connect Habitica'), findsOneWidget);
    expect(data.habitica.isConnected, isFalse);
    await tapOn(tester, find.text('Cancel'));
    expect(find.text('correct horse'), findsNothing);

    await _logIn(tester);
    await tapOn(tester, find.text('Connect'));
    expect(data.habitica.isConnected, isTrue);
  });

  testWidgets('a password that Habitica refuses', (tester) async {
    await _openWith(tester, _off);
    _home.loginRefusal = const TasksRefused('Habitica does not know this username and password.');
    await _openHabitica(tester, 'Not connected');
    await _logIn(tester);
    expect(find.text('Habitica does not know this username and password.'), findsOneWidget);
    expect(find.text('Connect Habitica'), findsNothing);
  });

  testWidgets('a server from before the password login', (tester) async {
    await _openWith(tester, _off);
    _home.loginRefusal = const TasksRefused('not found', isMissing: true);
    await _openHabitica(tester, 'Not connected');
    await _logIn(tester);
    expect(find.textContaining('Your Kevin server needs an update'), findsOneWidget);
  });

  testWidgets('a login that Habitica refuses', (tester) async {
    await _openWith(tester, _off);
    _home.loginRefusal = const TasksRefused('Habitica does not know this user ID and token.');
    await _openHabitica(tester, 'Not connected');
    await _checkLogin(tester);
    expect(find.text('Habitica does not know this user ID and token.'), findsOneWidget);
    expect(find.text('Connect Habitica'), findsNothing);
  });

  testWidgets('how the person is doing, and what stays in Habitica', (tester) async {
    await _openWith(tester, account);
    await _openHabitica(tester, 'alex, level 14');
    for (final words in ['42 of 50', '180 XP', '87', 'Last synced just now']) {
      expect(find.text(words), findsOneWidget);
    }
    await tester.scrollUntilVisible(find.text('Only in Habitica'), 100);
    expect(find.text('Stretch on the 1st and the 15th'), findsOneWidget);
  });

  testWidgets('Sync now looks for what is new', (tester) async {
    await _openWith(tester, account);
    await _openHabitica(tester, 'alex, level 14');
    await tester.tap(find.byTooltip('Sync now'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    _home.account = _home.account!.changed(health: 40);
    await tester.pumpAndSettle();
    expect(find.text('40 of 50'), findsOneWidget);
    expect(find.byTooltip('Sync now'), findsOneWidget);
  });

  testWidgets('a list is taken out of Habitica only after a yes', (tester) async {
    final data = await _openWith(tester, account);
    await _openHabitica(tester, 'alex, level 14');
    // New tasks go there.
    expect(tester.widget<Switch>(_switchOf('My Tasks')).onChanged, isNull);

    await tapOn(tester, _switchOf('Groceries'));
    expect(find.textContaining('Its 2 tasks are deleted there'), findsOneWidget);
    await tapOn(tester, find.text('Keep it there'));
    expect(data.findList('demo-groceries')!.isInHabitica, isTrue);

    await tapOn(tester, _switchOf('Groceries'));
    await tapOn(tester, find.text('Take it out'));
    expect(_home.book.findList('demo-groceries')!.isInHabitica, isFalse);
    expect(find.text('Only here'), findsOneWidget);

    await tapOn(tester, _switchOf('Groceries'));
    expect(_home.book.findList('demo-groceries')!.isInHabitica, isTrue);
  });

  testWidgets('new tasks go to another list', (tester) async {
    await _openWith(tester, account);
    await _openHabitica(tester, 'alex, level 14');
    await tapOn(tester, find.text('New tasks from Habitica go to'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Groceries'));
    expect(_home.account!.newTasksListId, 'demo-groceries');
    expect(tester.widget<Switch>(_switchOf('Groceries')).onChanged, isNull);
  });

  testWidgets('disconnecting asks what becomes of the tasks there', (tester) async {
    final data = await _openWith(tester, account);
    await _openHabitica(tester, 'alex, level 14');
    await tester.scrollUntilVisible(find.text('Disconnect'), 100);
    await tapOn(tester, find.text('Disconnect'));
    await tapOn(tester, find.text('Cancel'));
    expect(data.habitica.isConnected, isTrue);

    await tapOn(tester, find.text('Disconnect'));
    await tapOn(tester, find.text('Delete them there'));
    expect(_home.deletedThere, isTrue);
    expect(find.text('Log in with Habitica'), findsOneWidget);
  });

  testWidgets('a token that ended leads to the settings, and a new one is enough', (tester) async {
    await _openWith(tester, account.changed(state: HabiticaState.refused));
    await tapOn(tester, find.text('Open the settings'));
    await _checkLogin(tester);
    expect(_home.account!.state, HabiticaState.on);
    expect(find.text('Connect Habitica'), findsNothing);
    await tapOn(tester, find.byTooltip('Back'));
    expect(find.textContaining('no longer takes'), findsNothing);
  });

  testWidgets('changing to another account stays open when it fails', (tester) async {
    await _openWith(
      tester,
      const Habitica(state: HabiticaState.refused, username: 'sam', newTasksListId: 'demo-tasks'),
    );
    await tapOn(tester, find.text('Open the settings'));
    await _checkLogin(tester);
    _home.isAway = true;
    await tapOn(tester, find.text('Connect'));
    expect(find.textContaining("Can't reach home"), findsWidgets);
    expect(find.text('Connect Habitica'), findsOneWidget);
    _home.isAway = false;
    await tapOn(tester, find.text('Connect'));
    expect(find.text('Connect Habitica'), findsNothing);
    expect(_home.account!.username, 'alex');
  });

  testWidgets('Habitica that does not answer', (tester) async {
    await _openWith(tester, account.changed(state: HabiticaState.unreachable));
    expect(find.textContaining('Habitica'), findsNothing);
    await _openHabitica(tester, 'alex, level 14');
    expect(find.textContaining("didn't answer"), findsOneWidget);
  });

  for (final (words, answer) in [
    ('Delete them here too', MissingAnswer.deleteHere),
    ('Send them again', MissingAnswer.sendAgain),
  ]) {
    testWidgets('tasks disappeared, and the person says: $words', (tester) async {
      await _openWith(tester, account.changed(state: HabiticaState.asks, missingCount: 12));
      expect(find.text('12 tasks disappeared from Habitica.'), findsOneWidget);
      await tapOn(tester, find.text(words));
      expect(_home.missingAnswer, answer);
      expect(find.textContaining('disappeared'), findsNothing);
    });
  }

  testWidgets('the difficulty, and whether it is a Daily', (tester) async {
    await _openWith(tester, account);
    await tapOn(tester, find.text('Water the plants'));
    expect(find.text('Daily'), findsOneWidget);
    await tapOn(tester, find.text('Hard'));
    expect(_home.book.findTask('demo-plants')!.difficulty, 'hard');

    await tapOn(tester, find.text('Repeat'));
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Keep the Daily'));
    expect(_home.book.findTask('demo-plants')!.isRepeating, isTrue);
    await tapOn(tester, find.text('Repeat'));
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Change it'));
    expect(_home.book.findTask('demo-plants')!.isRepeating, isFalse);
  });

  testWidgets('a reward shows after the message with Undo', (tester) async {
    await _openWith(tester, account);
    await tapOn(tester, find.byTooltip('Complete Send the school form'));
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('+12 XP, +3 gold'), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('+12 XP, +3 gold'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('+12 XP, +3 gold'), findsNothing);
  });

  testWidgets('a new level and lost health', (tester) async {
    final data = await _openWith(tester, account);
    _home.account = account.changed(level: 15, experience: 4, gold: 90, health: 38);
    await data.habitica.load();
    await tester.pumpAndSettle();
    expect(find.text('Level 15, +3 gold, -4 health'), findsOneWidget);
  });
}
