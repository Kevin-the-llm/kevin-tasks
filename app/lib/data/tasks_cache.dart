// The phone's own copy of the tasks, so that the app opens at once and away from
// home. It is the API's JSON in sealed files. The website has none.
import 'dart:convert';

import 'app_log.dart';
import 'days.dart';
import 'google_import.dart';
import 'models.dart';
import 'pending_change.dart';
import 'sealed_box.dart';

/// What home last said, and up to where.
class CacheState {
  const CacheState({
    required this.cursor,
    required this.settings,
    required this.lists,
    required this.tasks,
  });

  factory CacheState.fromJson(Map<String, Object?> json) => CacheState(
    cursor: json['cursor'] as String,
    settings: TaskSettings.fromJson(json['settings'] as Map<String, Object?>),
    lists: readList(json['lists'], TaskList.fromJson),
    tasks: readList(json['tasks'], Task.fromJson),
  );

  /// What the copy has seen. See /v1/sync.
  final String cursor;
  final TaskSettings settings;
  final List<TaskList> lists;
  final List<Task> tasks;

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'settings': settings.toJson(),
    'lists': [for (final list in lists) list.toJson()],
    'tasks': [for (final task in tasks) task.toJson()],
  };
}

class TasksCache {
  TasksCache(this.box);

  final SealedBox box;

  static const _ownerName = 'owner';
  static const _stateName = 'state';
  static const _outboxName = 'outbox';
  static const _toCheckName = 'to_check';
  static const _maybeRepeatingName = 'maybe_repeating';
  static const _lastAnswerName = 'last_answer';

  /// False from a sign-out until the next sign-in, so that a call that was still
  /// on its way can't write anything of the person who left.
  bool _isOpen = true;

  /// Makes sure that the copy is [owner]'s, and empties it when it is someone
  /// else's.
  Future<void> openFor(String owner) async {
    _isOpen = true;
    if (await box.read(_ownerName) == owner) return;
    await box.clear();
    await box.write(_ownerName, owner);
  }

  Future<CacheState?> readState() => _read(_stateName, CacheState.fromJson);

  Future<void> writeState(CacheState state) => _write(_stateName, state.toJson());

  /// The changes that home doesn't have yet.
  Future<List<PendingChange>> readOutbox() async =>
      await _read(_outboxName, (json) => readList(json['changes'], PendingChange.fromJson)) ?? [];

  Future<void> writeOutbox(Iterable<PendingChange> changes) => _write(
    _outboxName,
    changes.isEmpty
        ? null
        : {
            'changes': [for (final change in changes) change.toJson()],
          },
  );

  /// The ids of the tasks from Google that the person still wants to check.
  Future<List<String>> readToCheck() async =>
      await _read(_toCheckName, (json) => (json['task_ids'] as List).cast<String>().toList()) ?? [];

  Future<void> writeToCheck(List<String> taskIds) =>
      _write(_toCheckName, taskIds.isEmpty ? null : {'task_ids': taskIds});

  /// The finished tasks from Google that may repeat, until the person has decided.
  Future<List<RepeatingGuess>> readMaybeRepeating() async =>
      await _read(_maybeRepeatingName, (json) => readList(json['guesses'], _readGuess)) ?? [];

  static RepeatingGuess _readGuess(Map<String, Object?> json) =>
      RepeatingGuess.fromJson(json, listId: json['list_id'] as String);

  Future<void> writeMaybeRepeating(List<RepeatingGuess> guesses) => _write(
    _maybeRepeatingName,
    guesses.isEmpty
        ? null
        : {
            'guesses': [for (final guess in guesses) guess.toJson()],
          },
  );

  /// When home last answered, or null when it never did.
  Future<DateTime?> readLastAnswerAt() =>
      _read(_lastAnswerName, (json) => DateTime.parse(json['at'] as String));

  Future<void> writeLastAnswerAt(DateTime moment) =>
      _write(_lastAnswerName, {'at': writeMoment(moment)});

  Future<void> clear() async {
    _isOpen = false;
    await box.clear();
  }

  /// Failing, as on a full phone, is no reason to not show the tasks. An old state
  /// is no problem: its cursor is as old, so the next start catches up from there.
  Future<void> _write(String name, Map<String, Object?>? json) async {
    if (!_isOpen) return;
    try {
      await box.write(name, json == null ? null : jsonEncode(json));
    } on Exception catch (error) {
      logEvent('cache-write-failed', {'file': name, 'kind': error.runtimeType});
    }
  }

  /// Reads one file. A file that can't be read, like one from an older version of
  /// the app, counts as missing.
  Future<T?> _read<T>(String name, T Function(Map<String, Object?>) read) async {
    try {
      final text = await box.read(name);
      return text == null ? null : read(jsonDecode(text) as Map<String, Object?>);
    } on Exception {
      return null;
    } on TypeError {
      return null;
    }
  }
}
