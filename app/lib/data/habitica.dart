import 'models.dart';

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

/// Something that stays in Habitica only, because Kevin can't write it.
class NotCopied {
  const NotCopied({required this.title, required this.reason});

  factory NotCopied.fromJson(Map<String, Object?> json) =>
      NotCopied(title: json['title'] as String, reason: json['reason'] as String);

  final String title;

  /// Written for the person.
  final String reason;
}

/// The person's account at Habitica. The app never gets its token back.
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

  /// Null while it is off, like the stats below.
  final String? username;
  final int? level;
  final double? health;
  final double? experience;
  final double? gold;

  /// The list that tasks made in Habitica go to.
  final String? newTasksListId;
  final DateTime? lastSyncAt;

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
