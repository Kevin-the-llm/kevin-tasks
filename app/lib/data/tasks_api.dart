// The seam between the screens and the data. HttpTasksApi talks to the tasks
// service. FakeTasksApi powers the demo and the tests.
import 'package:kevin_sign_in/kevin_sign_in.dart';

import 'debug_report.dart';
import 'google_import.dart';
import 'habitica.dart';
import 'habits.dart';
import 'models.dart';

export 'package:kevin_sign_in/kevin_sign_in.dart' show HomeStream, NoAnswer, NotHome, SignInAgain;

/// The service said no. [message] is written for the person.
class TasksRefused implements Exception {
  const TasksRefused(this.message, {this.code, this.isTemporary = false, this.isMissing = false});

  final String message;

  /// Why, for the app, like needs_date. Null for most.
  final String? code;

  /// True when the same call can work later, like after a restart.
  final bool isTemporary;

  /// True when the task or the list is not there, or not any more.
  final bool isMissing;
}

/// Where a task goes: into a list, maybe under another task, and right after
/// [previousId]. Without that it comes first.
class TaskPlace {
  const TaskPlace({required this.listId, this.parentId, this.previousId});

  factory TaskPlace.fromJson(Map<String, Object?> json) => TaskPlace(
    listId: json['list_id'] as String,
    parentId: json['parent_id'] as String?,
    previousId: json['previous_id'] as String?,
  );

  final String listId;
  final String? parentId;
  final String? previousId;

  Map<String, Object?> toJson() => {
    'list_id': listId,
    'parent_id': parentId,
    'previous_id': previousId,
  };
}

/// Opens the stream of /v1/live. [lastId] is the last change that the app has seen.
typedef OpenLive = Future<HomeStream> Function(String? lastId);

/// One method per call in shared/api/openapi.yaml. Each can throw [SignInAgain],
/// [TasksRefused] or [NotHome]. The names in a map of fields are the API's. A
/// change has a key: home does each key once, however often it is sent.
abstract class TasksApi {
  Future<Person> me();

  /// How the app reaches home.
  Future<Connection> connection();

  /// Returns all of the settings.
  Future<TaskSettings> changeSettings(Map<String, Object?> fields);

  /// The names of the time zones that home knows.
  Future<List<String>> zones();

  /// What changed since [cursor], or everything without one.
  Future<Changes> sync(String? cursor);

  /// Null when there is nobody who would say something, as in the demo.
  OpenLive? get openLive;

  /// [fields] has the id and the title.
  Future<TaskList> addList(Map<String, Object?> fields, {required String key});

  Future<TaskList> changeList(String listId, Map<String, Object?> fields, {required String key});

  /// Puts a list right after [previousId], or first without one.
  Future<TaskList> moveList(String listId, String? previousId, {required String key});

  /// Deletes a list and its tasks. That can't be undone.
  Future<void> deleteList(String listId, {required String key});

  /// Deletes the finished tasks of a list. Returns how many.
  Future<int> clearCompleted(String listId, {required String key});

  /// [fields] has the id, the list_id and the title, and maybe more.
  Future<Task> addTask(Map<String, Object?> fields, {required String key});

  Future<Task> changeTask(String taskId, Map<String, Object?> fields, {required String key});

  Future<Task> moveTask(String taskId, TaskPlace place, {required String key});

  /// Finishes a task. [date] is the one that the app shows, and [finishedAt] the
  /// moment on this device. This and the next three return every task that changed.
  Future<List<Task>> completeTask(
    String taskId,
    DateTime? date, {
    required DateTime finishedAt,
    required String key,
  });

  /// Moves a repeating task to its next date without finishing it.
  Future<List<Task>> skipTask(String taskId, DateTime date, {required String key});

  Future<List<Task>> reopenTask(String taskId, {required String key});

  /// Brings back a deleted task, with its subtasks.
  Future<List<Task>> restoreTask(String taskId, {required String key});

  Future<void> deleteTask(String taskId, {required String key});

  /// The finished tasks of a list, a page at a time.
  Future<CompletedPage> completed(String listId, {String? before});

  /// Home's own client at Google. Null when home can't import from there.
  Future<String?> googleClientId();

  /// Swaps Google's one-time code for a token that can read tasks. Home can only do that
  /// with its own secret. Throws like [googleLists].
  Future<String> googleAccessToken(String code);

  /// The person's lists at Google. Home uses the token for this call only. Throws a
  /// [TasksRefused] with the code google_sign_in when Google wants another.
  Future<List<GoogleList>> googleLists(String accessToken);

  /// Brings in a list from Google. What came in before stays as it is.
  Future<GoogleImportReport> importGoogleList(String accessToken, String googleListId);

  /// The account at Habitica. Home also asks Habitica for what is new. This and the
  /// next calls throw a [TasksRefused] that is missing when home has no Habitica.
  Future<Habitica> habitica();

  /// Trades a password for the account's login. Nothing is connected or kept.
  Future<HabiticaLogin> logInToHabitica(HabiticaPassword password);

  /// Looks at an account without connecting it.
  Future<HabiticaCheck> checkHabitica(HabiticaLogin login);

  Future<Habitica> connectHabitica(HabiticaLogin login, String newTasksListId);

  /// Lets new tasks from Habitica go to another list.
  Future<Habitica> changeHabiticaList(String newTasksListId);

  /// Says what to do with the tasks that disappeared from Habitica.
  Future<Habitica> answerMissing(MissingAnswer answer);

  /// Forgets the account. With [deletesThere], what came from Kevin goes from Habitica.
  Future<void> disconnectHabitica({required bool deletesThere});

  /// The Habits at Habitica. These calls need a connected account.
  Future<List<Habit>> habits();

  /// [fields] has the title, and maybe more.
  Future<Habit> addHabit(Map<String, Object?> fields);

  Future<Habit> changeHabit(String habitId, Map<String, Object?> fields);

  Future<void> deleteHabit(String habitId);

  /// Taps the plus or the minus of a Habit. It counts each time.
  Future<Habitica> scoreHabit(String habitId, {required bool isPlus});

  /// Sends the app's own log home.
  Future<void> sendDebugReport(NewDebugReport report);
}
