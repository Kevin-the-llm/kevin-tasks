import 'models.dart';
import 'repeat_rule.dart';

/// How Habitica is connected.
enum HabiticaState {
  off,
  on,

  /// Habitica no longer takes the token.
  refused,

  /// Habitica didn't answer the last time.
  unreachable,

  /// Many tasks disappeared there at once, and the person says what to do.
  asks,
}

/// What to do with the tasks that disappeared from Habitica.
enum MissingAnswer {
  deleteHere('delete'),
  sendAgain('send_again');

  const MissingAnswer(this.apiName);

  final String apiName;
}

/// What the person logs in to Habitica with. Home sends it to Habitica once, and
/// neither home nor the app keeps it.
class HabiticaPassword {
  const HabiticaPassword({required this.username, required this.password});

  /// The username or the email address.
  final String username;
  final String password;

  Map<String, Object?> toJson() => {'username': username, 'password': password};
}

/// What Habitica asks for in each call. The app only keeps it while an account is
/// being connected.
class HabiticaLogin {
  const HabiticaLogin({required this.userId, required this.apiToken});

  factory HabiticaLogin.fromJson(Map<String, Object?> json) =>
      HabiticaLogin(userId: json['user_id'] as String, apiToken: json['api_token'] as String);

  final String userId, apiToken;

  Map<String, Object?> toJson() => {'user_id': userId, 'api_token': apiToken};
}

/// Something that stays in Habitica only, because Kevin can't write it.
class NotCopied {
  const NotCopied({required this.title, required this.reason});

  factory NotCopied.fromJson(Map<String, Object?> json) =>
      NotCopied(title: json['title'] as String, reason: json['reason'] as String);

  final String title;

  /// Written for the person.
  final String reason;
}

/// The person's account at Habitica, without its token.
class Habitica {
  const Habitica({
    required this.state,
    this.username,
    this.level,
    this.health,
    this.experience,
    this.gold,
    this.newTasksListId,
    this.lastSyncAt,
    this.missingCount = 0,
    this.notCopied = const [],
  });

  factory Habitica.fromJson(Map<String, Object?> json) => Habitica(
    state: HabiticaState.values.asNameMap()[json['state']] ?? HabiticaState.off,
    username: json['username'] as String?,
    level: json['level'] as int?,
    health: (json['health'] as num?)?.toDouble(),
    experience: (json['experience'] as num?)?.toDouble(),
    gold: (json['gold'] as num?)?.toDouble(),
    newTasksListId: json['new_tasks_list_id'] as String?,
    lastSyncAt: readOptionalMoment(json['last_sync_at']),
    missingCount: json['missing_count'] as int,
    notCopied: readList(json['not_copied'], NotCopied.fromJson),
  );

  final HabiticaState state;

  bool get isConnected => state != HabiticaState.off;

  /// Null while it is off, like the stats below.
  final String? username;
  final int? level;
  final double? health;
  final double? experience;
  final double? gold;

  /// The list that tasks made in Habitica go to.
  final String? newTasksListId;
  final DateTime? lastSyncAt;

  /// The same account with some other values.
  Habitica changed({
    HabiticaState? state,
    double? health,
    double? experience,
    double? gold,
    int? level,
    String? newTasksListId,
    DateTime? lastSyncAt,
    int? missingCount,
  }) => Habitica(
    state: state ?? this.state,
    username: username,
    level: level ?? this.level,
    health: health ?? this.health,
    experience: experience ?? this.experience,
    gold: gold ?? this.gold,
    newTasksListId: newTasksListId ?? this.newTasksListId,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    missingCount: missingCount ?? this.missingCount,
    notCopied: notCopied,
  );

  /// How many tasks disappeared, when [state] is asks.
  final int missingCount;
  final List<NotCopied> notCopied;
}

/// What connecting an account would bring together.
class HabiticaCheck {
  const HabiticaCheck({
    required this.username,
    required this.todoCount,
    required this.dailyCount,
    required this.kevinTodoCount,
    required this.kevinDailyCount,
  });

  factory HabiticaCheck.fromJson(Map<String, Object?> json) => HabiticaCheck(
    username: json['username'] as String,
    todoCount: json['todo_count'] as int,
    dailyCount: json['daily_count'] as int,
    kevinTodoCount: json['kevin_todo_count'] as int,
    kevinDailyCount: json['kevin_daily_count'] as int,
  );

  final String username;

  /// What Habitica has.
  final int todoCount, dailyCount;

  /// What would become of the tasks here.
  final int kevinTodoCount, kevinDailyCount;
}

/// Whether a repeating task is a Daily in Habitica. Home decides this in the same
/// way, in habitica/schedule.py. Any other is a To Do for each date.
bool isDaily(Task task) {
  final rrule = task.rrule, date = task.date;
  if (rrule == null || date == null) return false;
  final rule = RepeatRule.read(rrule);
  // A Daily never ends.
  if (rule == null || rule.until != null || rule.count != null) return false;
  return switch (rule.unit) {
    RepeatUnit.day => true,
    RepeatUnit.week => rule.interval == 1 || rule.weekdays.length <= 1,
    RepeatUnit.month => _isMonthlyDaily(rule),
    RepeatUnit.year => date.month != DateTime.february || date.day != 29,
  };
}

bool _isMonthlyDaily(RepeatRule rule) {
  final weekOfMonth = rule.weekOfMonth, monthDay = rule.monthDay;
  if (weekOfMonth != null) return weekOfMonth >= 1 && weekOfMonth <= 4;
  return monthDay == null || monthDay > 0;
}
