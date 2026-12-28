// The Habits of the person. They are only at Habitica, and home asks there each time.
import 'dart:async';

import 'habitica.dart';
import 'tasks_api.dart';

/// When Habitica starts to count a Habit again.
enum HabitResets { daily, weekly, monthly }

/// Something to do often, or to stop doing. Each tap counts.
class Habit {
  const Habit({
    required this.id,
    required this.title,
    this.notes = '',
    this.hasPlus = true,
    this.hasMinus = false,
    this.plusCount = 0,
    this.minusCount = 0,
    this.resets = HabitResets.daily,
    this.difficulty = 'easy',
    this.isOwn = true,
  });

  factory Habit.fromJson(Map<String, Object?> json) => Habit(
    id: json['id'] as String,
    title: json['title'] as String,
    notes: json['notes'] as String,
    hasPlus: json['has_plus'] as bool,
    hasMinus: json['has_minus'] as bool,
    plusCount: json['plus_count'] as int,
    minusCount: json['minus_count'] as int,
    resets: HabitResets.values.asNameMap()[json['resets']] ?? HabitResets.daily,
    difficulty: json['difficulty'] as String,
    isOwn: json['is_own'] as bool,
  );

  final String id, title, notes;

  /// A good Habit has a plus, and a bad one a minus. Some have both.
  final bool hasPlus, hasMinus;

  /// How often each was tapped since the last reset.
  final int plusCount, minusCount;
  final HabitResets resets;
  final String difficulty;

  /// False for one of a challenge or a group, which can only be scored.
  final bool isOwn;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'has_plus': hasPlus,
    'has_minus': hasMinus,
    'plus_count': plusCount,
    'minus_count': minusCount,
    'resets': resets.name,
    'difficulty': difficulty,
    'is_own': isOwn,
  };

  /// The same Habit after one more tap.
  Habit tapped({required bool isPlus}) {
    final countName = isPlus ? 'plus_count' : 'minus_count';
    final count = isPlus ? plusCount : minusCount;
    return Habit.fromJson({...toJson(), countName: count + 1});
  }
}

class Habits {
  Habits(this._api, {required this.onChange});

  final TasksApi _api;

  /// Called when something here is different.
  final void Function() onChange;

  /// What Habitica last said.
  List<Habit>? _known;

  /// The taps that are on their way.
  final _taps = <({String habitId, bool isPlus})>[];

  /// The calls go one after another, so an answer never misses an earlier tap.
  Future<void> _lastCall = Future.value();

  /// Goes up when the account changes. An answer for the one before is not kept.
  int _accountNumber = 0;

  /// True when the last look at the Habits failed.
  bool get couldNotLoad => _couldNotLoad;
  bool _couldNotLoad = false;

  /// The Habits with every tap so far. Null before the first answer.
  List<Habit>? get all {
    final known = _known;
    if (known == null) return null;
    return [for (final habit in known) _withTaps(habit)];
  }

  Habit _withTaps(Habit habit) {
    var counted = habit;
    for (final tap in _taps) {
      if (tap.habitId == habit.id) counted = counted.tapped(isPlus: tap.isPlus);
    }
    return counted;
  }

  /// Forgets everything, because the account is another one or gone.
  void forget() {
    _accountNumber++;
    _known = null;
    _couldNotLoad = false;
  }

  Future<T> _afterOthers<T>(Future<T> Function() call) {
    final result = _lastCall.then((_) => call());
    _lastCall = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Changes what is known, unless that belongs to another account by now.
  void _change(int accountNumber, List<Habit> Function(List<Habit> known) change) {
    if (accountNumber != _accountNumber) return;
    _known = change(_known ?? const []);
    onChange();
  }

  /// Asks for the Habits. Without an answer everything stays as it was.
  Future<void> load() {
    final accountNumber = _accountNumber;
    return _afterOthers(() async {
      try {
        final habits = await _api.habits();
        _couldNotLoad = false;
        _change(accountNumber, (_) => habits);
      } on SignInAgain {
        // The sign-in screen comes by itself.
      } on NotHome {
        _fail(accountNumber);
      } on TasksRefused {
        _fail(accountNumber);
      }
    });
  }

  void _fail(int accountNumber) {
    if (accountNumber != _accountNumber) return;
    _couldNotLoad = true;
    onChange();
  }

  // These throw when home can't be reached, like the settings.

  /// Taps the plus or the minus, and gives the new stats to [onScored]. A tap that
  /// got no answer may still have arrived, so it is never sent again.
  Future<void> score(
    Habit habit, {
    required bool isPlus,
    required void Function(Habitica account) onScored,
  }) async {
    final accountNumber = _accountNumber;
    final tap = (habitId: habit.id, isPlus: isPlus);
    _taps.add(tap);
    onChange();
    try {
      final account = await _afterOthers(() => _api.scoreHabit(habit.id, isPlus: isPlus));
      _taps.remove(tap);
      _change(
        accountNumber,
        (known) => [
          for (final other in known) other.id == habit.id ? other.tapped(isPlus: isPlus) : other,
        ],
      );
      if (accountNumber == _accountNumber) onScored(account);
    } catch (_) {
      _taps.remove(tap);
      onChange();
      // The counts there say whether it arrived.
      unawaited(load());
      rethrow;
    }
  }

  /// Makes a Habit. Habitica puts a new one first.
  Future<Habit> add(Map<String, Object?> fields) async {
    final accountNumber = _accountNumber;
    final added = await _afterOthers(() => _api.addHabit(fields));
    _change(accountNumber, (known) => [added, ...known]);
    return added;
  }

  Future<Habit> change(Habit habit, Map<String, Object?> fields) async {
    final accountNumber = _accountNumber;
    final changed = await _afterOthers(() => _api.changeHabit(habit.id, fields));
    _change(
      accountNumber,
      (known) => [for (final other in known) other.id == habit.id ? changed : other],
    );
    return changed;
  }

  Future<void> delete(Habit habit) async {
    final accountNumber = _accountNumber;
    await _afterOthers(() => _api.deleteHabit(habit.id));
    _change(
      accountNumber,
      (known) => [
        for (final other in known)
          if (other.id != habit.id) other,
      ],
    );
  }
}
