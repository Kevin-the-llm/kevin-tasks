// The JSON of shared/api/openapi.yaml as Dart classes.
import 'dart:math';

import 'days.dart';

/// Someone who uses the app.
class Person {
  const Person({required this.id, required this.name});

  factory Person.fromJson(Map<String, Object?> json) =>
      Person(id: json['id'] as String, name: json['name'] as String);

  final String id;
  final String name;

  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

/// How the app reaches home.
class Connection {
  const Connection({required this.tlsGroup, required this.postQuantum, required this.viaVpn});

  factory Connection.fromJson(Map<String, Object?> json) => Connection(
    tlsGroup: json['tls_group'] as String,
    postQuantum: json['post_quantum'] as bool,
    viaVpn: json['via'] == 'vpn',
  );

  final String tlsGroup;
  final bool postQuantum;
  final bool viaVpn;
}

/// The person's settings. The names in [toJson] are the API's.
class TaskSettings {
  const TaskSettings({
    this.timeZone = 'UTC',
    this.dayReminderTime = '09:00',
    this.remindsWithoutTime = true,
  });

  factory TaskSettings.fromJson(Map<String, Object?> json) => TaskSettings(
    timeZone: json['time_zone'] as String,
    dayReminderTime: json['day_reminder_time'] as String,
    remindsWithoutTime: json['reminds_without_time'] as bool,
  );

  final String timeZone;

  /// When to remind of a task without a time, and of a deadline. Like 09:00.
  final String dayReminderTime;
  final bool remindsWithoutTime;

  Map<String, Object?> toJson() => {
    'time_zone': timeZone,
    'day_reminder_time': dayReminderTime,
    'reminds_without_time': remindsWithoutTime,
  };
}

/// The orders that a list can be shown in. The names are the API's.
enum ListSort { mine, date, deadline, starred, title }

class TaskList {
  const TaskList({
    required this.id,
    required this.title,
    this.position = 0,
    this.sort = ListSort.mine,
    this.isDefault = false,
    this.isInHabitica = true,
    this.revision = 1,
  });

  factory TaskList.fromJson(Map<String, Object?> json) => TaskList(
    id: json['id'] as String,
    title: json['title'] as String,
    position: json['position'] as int,
    sort: ListSort.values.asNameMap()[json['sort']] ?? ListSort.mine,
    isDefault: json['is_default'] as bool,
    // An older server and an older copy on the phone don't have it.
    isInHabitica: json['is_in_habitica'] as bool? ?? true,
    revision: json['revision'] as int,
  );

  final String id;
  final String title;
  final int position;
  final ListSort sort;

  /// The list that new tasks go to. It can't be deleted.
  final bool isDefault;

  /// Whether its tasks go to Habitica, once that is connected.
  final bool isInHabitica;
  final int revision;

  /// The list with other values for some [fields], by their API names.
  TaskList changed(Map<String, Object?> fields) => TaskList.fromJson({...toJson(), ...fields});

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'position': position,
    'sort': sort.name,
    'is_default': isDefault,
    'is_in_habitica': isInHabitica,
    'revision': revision,
  };
}

/// A web page that belongs to a task.
class TaskLink {
  const TaskLink({required this.url, required this.title});

  factory TaskLink.fromJson(Map<String, Object?> json) =>
      TaskLink(url: json['url'] as String, title: json['title'] as String);

  final String url;

  /// Can be empty.
  final String title;

  Map<String, Object?> toJson() => {'url': url, 'title': title};
}

class Task {
  const Task({
    required this.id,
    required this.listId,
    this.parentId,
    this.position = 0,
    required this.title,
    this.notes = '',
    this.links = const [],
    this.tags = const [],
    this.date,
    this.time,
    this.deadline,
    this.rrule,
    this.difficulty = 'easy',
    this.starredAt,
    this.completedAt,
    this.revision = 1,
  });

  factory Task.fromJson(Map<String, Object?> json) => Task(
    id: json['id'] as String,
    listId: json['list_id'] as String,
    parentId: json['parent_id'] as String?,
    position: json['position'] as int,
    title: json['title'] as String,
    notes: json['notes'] as String,
    links: readList(json['links'], TaskLink.fromJson),
    // An older server and an older copy on the phone don't have it.
    tags: (json['tags'] as List? ?? const []).cast<String>(),
    date: _readOptionalDay(json['date']),
    time: json['time'] as String?,
    deadline: _readOptionalDay(json['deadline']),
    rrule: json['rrule'] as String?,
    // An older server and an older copy on the phone don't have it.
    difficulty: json['difficulty'] as String? ?? 'easy',
    starredAt: readOptionalMoment(json['starred_at']),
    completedAt: readOptionalMoment(json['completed_at']),
    revision: json['revision'] as int,
  );

  final String id;
  final String listId;

  /// The task that this one is a part of. A subtask has no subtasks.
  final String? parentId;

  /// Its place among the tasks with the same list and parent.
  final int position;
  final String title;
  final String notes;
  final List<TaskLink> links;

  /// The words that the person put on it, like Wall.
  final List<String> tags;

  /// The day to do it, at 00:00 UTC.
  final DateTime? date;

  /// The clock time on [date], like 18:00, wherever the person is.
  final String? time;
  final DateTime? deadline;

  /// The rule of a repeating task. [date] is then its next date.
  final String? rrule;

  /// What it is worth in Habitica: trivial, easy, medium or hard.
  final String difficulty;
  final DateTime? starredAt;
  final DateTime? completedAt;
  final int revision;

  bool get isStarred => starredAt != null;
  bool get isCompleted => completedAt != null;
  bool get isRepeating => rrule != null;

  /// The task with other values for some [fields], by their API names.
  Task changed(Map<String, Object?> fields) => Task.fromJson({...toJson(), ...fields});

  Map<String, Object?> toJson() => {
    'id': id,
    'list_id': listId,
    'parent_id': parentId,
    'position': position,
    'title': title,
    'notes': notes,
    'links': [for (final link in links) link.toJson()],
    'tags': tags,
    'date': _writeOptionalDay(date),
    'time': time,
    'deadline': _writeOptionalDay(deadline),
    'rrule': rrule,
    'difficulty': difficulty,
    'starred_at': _writeOptionalMoment(starredAt),
    'completed_at': _writeOptionalMoment(completedAt),
    'revision': revision,
  };
}

DateTime? _readOptionalDay(Object? text) => text == null ? null : readDay(text as String);

String? _writeOptionalDay(DateTime? day) => day == null ? null : writeDay(day);

DateTime? readOptionalMoment(Object? text) => text == null ? null : DateTime.parse(text as String);

String? _writeOptionalMoment(DateTime? moment) => moment == null ? null : writeMoment(moment);

/// What is new at home since the last time the app asked.
class Changes {
  const Changes({
    required this.cursor,
    required this.reset,
    required this.settings,
    required this.lists,
    this.listIds = const {},
    this.tasks = const [],
    this.taskIds = const {},
  });

  factory Changes.fromJson(Map<String, Object?> json) => Changes(
    cursor: json['cursor'] as String,
    reset: json['reset'] as bool,
    settings: TaskSettings.fromJson(json['settings'] as Map<String, Object?>),
    lists: readList(json['lists'], TaskList.fromJson),
    listIds: (json['list_ids'] as List).cast<String>().toSet(),
    tasks: readList(json['tasks'], Task.fromJson),
    taskIds: (json['task_ids'] as List).cast<String>().toSet(),
  );

  /// For the next call.
  final String cursor;

  /// True when the app has to start its copy again, with [tasks].
  final bool reset;
  final TaskSettings settings;

  /// All of the person's lists.
  final List<TaskList> lists;

  /// The lists that changed. One that is not in [lists] was deleted.
  final Set<String> listIds;

  /// The changed tasks, without the deleted ones.
  final List<Task> tasks;

  /// The tasks that changed. One that is not in [tasks] was deleted.
  final Set<String> taskIds;

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'reset': reset,
    'settings': settings.toJson(),
    'lists': [for (final list in lists) list.toJson()],
    'list_ids': listIds.toList(),
    'tasks': [for (final task in tasks) task.toJson()],
    'task_ids': taskIds.toList(),
  };
}

/// Some of the finished tasks of a list, the last one first.
class CompletedPage {
  const CompletedPage({required this.tasks, this.nextBefore});

  factory CompletedPage.fromJson(Map<String, Object?> json) => CompletedPage(
    tasks: readList(json['tasks'], Task.fromJson),
    nextBefore: json['next_before'] as String?,
  );

  final List<Task> tasks;

  /// Asks for the next page. Null when there is none.
  final String? nextBefore;

  Map<String, Object?> toJson() => {
    'tasks': [for (final task in tasks) task.toJson()],
    'next_before': nextBefore,
  };
}

/// Reads a JSON list of objects with [read].
List<T> readList<T>(Object? items, T Function(Map<String, Object?>) read) {
  final list = <T>[];
  for (final item in items as List) {
    list.add(read(item as Map<String, Object?>));
  }
  return list;
}

final _random = Random.secure();

/// Makes the id of a new task or list, a random UUID.
String newId() {
  final bytes = [for (var index = 0; index < 16; index++) _random.nextInt(256)];
  // The bits that say which kind of UUID it is.
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final digits = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();
  final parts = [
    digits.substring(0, 8),
    digits.substring(8, 12),
    digits.substring(12, 16),
    digits.substring(16, 20),
    digits.substring(20),
  ];
  return parts.join('-');
}
