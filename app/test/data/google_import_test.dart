// The import from Google: the lists, a token that ended, and what to check.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/google_import.dart';
import 'package:kevintasks/data/repeat_rule.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/google_access.dart';

DateTime _noon() => DateTime(2027, 1, 4, 12);

/// Lends one code after another.
class _FakeAccess implements GoogleAccess {
  final codes = <String?>['first', 'second'];

  /// The client and whether the person had to be asked, each time.
  final asked = <(String, bool)>[];

  @override
  bool get isOffered => true;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async {
    asked.add((clientId, alwaysAsks));
    return codes.removeAt(0);
  }
}

/// A home where Google refuses some codes and tokens.
class _StrictHome extends FakeTasksApi {
  _StrictHome() : super(now: _noon);

  final usedCodes = <String>{};
  final endedTokens = <String>{};
  final imported = <String>[];

  static const _refusal = TasksRefused('Google asks you to sign in again.', code: 'google_sign_in');

  @override
  Future<String> googleAccessToken(String code) async {
    if (usedCodes.contains(code)) throw _refusal;
    return 'token for $code';
  }

  @override
  Future<GoogleImportReport> importGoogleList(String accessToken, String googleListId) async {
    if (endedTokens.contains(accessToken)) throw _refusal;
    final report = await super.importGoogleList(accessToken, googleListId);
    imported.add(googleListId);
    return report;
  }
}

void main() {
  late _StrictHome home;
  late MemorySealedBox box;
  late TasksData data;
  late _FakeAccess access;
  late GoogleImport googleImport;

  Future<TasksData> startApp() async {
    final newData = TasksData(home, now: _noon, cache: TasksCache(box));
    await newData.start();
    // Home says who it is at Google a moment later.
    await pumpEventQueue();
    return newData;
  }

  setUp(() async {
    home = _StrictHome();
    box = MemorySealedBox();
    access = _FakeAccess();
    data = await startApp();
    googleImport = GoogleImport(data, access);
  });

  tearDown(() {
    googleImport.dispose();
    data.dispose();
  });

  test('brings in the chosen lists only', () async {
    expect(await googleImport.findLists(), isTrue);
    final football = googleImport.lists!.firstWhere((list) => list.title == 'Football');
    googleImport.choose(football, isChosen: false);
    await googleImport.run();
    expect(home.imported, ['demo-house']);
    expect(googleImport.isDone, isTrue);
    expect((googleImport.addedCount, googleImport.knownCount), (2, 0));
    expect(data.openTasks('demo-house'), hasLength(2));
  });

  test('a person who says no at Google gets no lists', () async {
    access.codes[0] = null;
    expect(await googleImport.findLists(), isFalse);
    expect(googleImport.lists, isNull);
  });

  test('a token that ended is replaced once', () async {
    home.endedTokens.add('token for first');
    await googleImport.findLists();
    await googleImport.run();
    expect(access.asked, [('demo', false), ('demo', false)]);
    expect(googleImport.isDone, isTrue);
  });

  test('a code that was used before is replaced by asking the person', () async {
    home.usedCodes.add('first');
    expect(await googleImport.findLists(), isTrue);
    expect(access.asked, [('demo', false), ('demo', true)]);
  });

  test('after a break it goes on where it stopped', () async {
    await googleImport.findLists();
    googleImport.addListener(() {
      // The way home breaks when the second list starts.
      if (googleImport.current?.title == 'Football') home.isAway = true;
    });
    await expectLater(googleImport.run(), throwsA(isA<NotHome>()));
    expect(googleImport.isDone, isFalse);
    expect(googleImport.share, 0.5);
    googleImport.dispose();

    home.isAway = false;
    googleImport = GoogleImport(data, DemoGoogleAccess());
    await googleImport.findLists();
    await googleImport.run();
    expect((googleImport.addedCount, googleImport.knownCount), (1, 2));
  });

  test('a list that is in and then unticked does not stand for another', () async {
    await googleImport.findLists();
    googleImport.addListener(() {
      if (googleImport.current?.title == 'Football') home.isAway = true;
    });
    await expectLater(googleImport.run(), throwsA(isA<NotHome>()));
    googleImport.choose(googleImport.lists!.first, isChosen: false);
    expect(googleImport.isDone, isFalse);
    expect(googleImport.share, 0);
  });

  test('the tasks to check stay until the person has checked them', () async {
    await googleImport.findLists();
    await googleImport.run();
    expect(data.tasksToCheck.single.title, 'Put the bins out');

    final afterRestart = await startApp();
    addTearDown(afterRestart.dispose);
    expect(afterRestart.tasksToCheck, hasLength(1));
    afterRestart.completeTask(afterRestart.tasksToCheck.single);
    expect(afterRestart.tasksToCheck, isEmpty);

    await data.forgetToCheck();
    expect(await TasksCache(box).readToCheck(), isEmpty);
  });

  group('a finished task that may repeat', () {
    setUp(() async {
      await googleImport.findLists();
      await googleImport.run();
    });

    test('becomes an open one on its next date, and is checked like the others', () async {
      final guess = data.maybeRepeating.single;
      expect((guess.title, guess.finishedCount), ('Water the plants', 4));
      // The last date was Monday 28 December, and today is Monday 4 January.
      await data.repeatAgain(guess, const RepeatRule(unit: RepeatUnit.week, weekdays: {1}));
      expect(data.maybeRepeating, isEmpty);
      final plants = data.tasksToCheck.last;
      expect((plants.title, plants.listId), ('Water the plants', 'demo-house'));
      expect((plants.date, plants.rrule), (DateTime.utc(2027, 1, 4), 'FREQ=WEEKLY;BYDAY=MO'));
    });

    test('stays until the person has decided, also after a restart', () async {
      final afterRestart = await startApp();
      addTearDown(afterRestart.dispose);
      expect(afterRestart.checkCount, 2);
      await afterRestart.forgetMaybeRepeating(afterRestart.maybeRepeating.single);
      expect(await TasksCache(box).readMaybeRepeating(), isEmpty);
      expect(afterRestart.checkCount, 1);
    });

    test('shows once after another import, and not when it was set up', () async {
      Future<void> importAgain() async {
        final another = GoogleImport(data, DemoGoogleAccess());
        addTearDown(another.dispose);
        await another.findLists();
        await another.run();
      }

      await importAgain();
      await data.repeatAgain(
        data.maybeRepeating.single,
        const RepeatRule(unit: RepeatUnit.day),
      );
      await data.refresh();
      await importAgain();
      expect(data.maybeRepeating, isEmpty);
    });
  });

  test('a report of an older server has no guesses', () {
    final report = GoogleImportReport.fromJson({
      'list_id': 'a',
      'added_count': 1,
      'known_count': 0,
      'to_check': <Object?>[],
    });
    expect(report.maybeRepeating, isEmpty);
  });
}
