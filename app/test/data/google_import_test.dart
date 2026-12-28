// The import from Google: the lists, a token that ended, and what to check.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/fake_tasks_api.dart';
import 'package:kevintasks/data/google_import.dart';
import 'package:kevintasks/data/sealed_box.dart';
import 'package:kevintasks/data/tasks_api.dart';
import 'package:kevintasks/data/tasks_cache.dart';
import 'package:kevintasks/data/tasks_data.dart';
import 'package:kevintasks/platform/google_access.dart';

DateTime _noon() => DateTime(2027, 1, 4, 12);

/// Lends one token after another.
class _FakeAccess implements GoogleAccess {
  final tokens = <String?>['first', 'second'];
  final forgotten = <String>[];

  @override
  bool get isOffered => true;

  @override
  Future<String?> askForToken() async => tokens.removeAt(0);

  @override
  Future<void> forgetToken(String token) async => forgotten.add(token);
}

/// A home where Google refuses some tokens.
class _StrictHome extends FakeTasksApi {
  _StrictHome() : super(now: _noon);

  final endedTokens = <String>{};
  final imported = <String>[];

  @override
  Future<GoogleImportReport> importGoogleList(String accessToken, String googleListId) async {
    if (endedTokens.contains(accessToken)) {
      throw const TasksRefused('Google asks you to sign in again.', code: 'google_sign_in');
    }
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
    access.tokens[0] = null;
    expect(await googleImport.findLists(), isFalse);
    expect(googleImport.lists, isNull);
  });

  test('a token that ended is replaced once', () async {
    home.endedTokens.add('first');
    await googleImport.findLists();
    await googleImport.run();
    expect(access.forgotten, ['first']);
    expect(googleImport.isDone, isTrue);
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
}
