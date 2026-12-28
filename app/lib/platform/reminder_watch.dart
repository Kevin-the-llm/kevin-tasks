// Keeps the reminders of a phone or an open page up to date.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/days.dart';
import '../data/reminders.dart';
import '../data/tasks_data.dart';
import '../ui/reminder_words.dart';
import 'browser_notices.dart';
import 'channel.dart';

/// How far ahead reminders are planned. An hourly job on the phone, or this class
/// on an open page, plans the rest in time.
const _daysPlanned = 14;
const _mostPlanned = 50;

/// A reminder that is due while it is being planned still has to come.
const _lateBy = Duration(minutes: 2);

/// A notice of a task that is still open stays on the phone for this long.
const _staysFor = Duration(days: 2);

/// How long an open page goes without a look at the clock, which can change with
/// the time zone or while a computer sleeps.
const _longestWait = Duration(minutes: 1);

const _planAgainAfter = Duration(hours: 1);
const snoozeLength = Duration(hours: 1);

/// A reminder with the words to show, ready for a time without the app.
class PlannedReminder {
  const PlannedReminder({
    required this.key,
    required this.at,
    required this.taskId,
    required this.date,
    required this.title,
    required this.text,
  });

  final String key;

  /// The clock time, as a UTC date. The phone works out the moment itself, so that
  /// it is right after a change of the time zone too.
  final DateTime at;
  final String taskId;

  /// The date that the task had, so that Done doesn't finish a later one.
  final DateTime? date;
  final String title;
  final String text;

  Map<String, Object?> toJson() {
    final date = this.date;
    return {
      'key': key,
      'at': writeClockTime(at),
      'task_id': taskId,
      'date': date == null ? null : writeDay(date),
      'title': title,
      'text': text,
    };
  }
}

/// What reminds the person when it is time.
abstract class Ringer {
  /// Replaces what was planned before. A notice that is shown stays only while its
  /// key is in [validKeys].
  Future<void> plan(List<PlannedReminder> reminders, Set<String> validKeys);
}

/// Plans the reminders again each time the tasks change.
class ReminderWatch {
  ReminderWatch(this.data, this.ringer) {
    data.addListener(plan);
    _timer = Timer.periodic(_planAgainAfter, (_) => plan());
    plan();
  }

  final TasksData data;
  final Ringer ringer;
  late final Timer _timer;

  /// Null before the first plan, which also replaces what an earlier run left.
  List<String>? _lastPlan;

  void stop() {
    data.removeListener(plan);
    _timer.cancel();
  }

  Future<void> plan() async {
    // Until there is something to go by, the earlier plan stays.
    if (!data.hasLoaded) return;
    final now = clockTimeOf(data.now);
    final earliest = now.subtract(_lateBy);
    final latest = now.add(const Duration(days: _daysPlanned));
    final planned = <PlannedReminder>[];
    final validKeys = <String>{};
    for (final reminder in data.remindersBetween(now.subtract(_staysFor), latest)) {
      validKeys.add(reminder.key);
      if (reminder.at.isBefore(earliest) || planned.length == _mostPlanned) continue;
      planned.add(_write(reminder));
    }
    // The words too, for a new title.
    final newPlan = [for (final it in planned) '${it.key} ${it.title} ${it.text}', ...validKeys];
    if (listEquals(newPlan, _lastPlan)) return;
    _lastPlan = newPlan;
    try {
      await ringer.plan(planned, validKeys);
    } on Exception {
      // As on a full phone. The next change or the next hour tries again.
      _lastPlan = null;
    }
  }

  PlannedReminder _write(Reminder reminder) {
    final task = reminder.task;
    return PlannedReminder(
      key: reminder.key,
      at: reminder.at,
      taskId: task.id,
      date: task.date,
      title: task.title,
      text: reminderText(reminder, data.findList(task.listId)?.title ?? ''),
    );
  }
}

/// The clock time of a moment where the device is, as a UTC date.
DateTime clockTimeOf(DateTime moment) {
  final local = moment.toLocal();
  return DateTime.utc(local.year, local.month, local.day, local.hour, local.minute, local.second);
}

/// Hands the plan to Android, which rings also when the app is closed. Reminders.kt
/// does the rest.
class AndroidRinger implements Ringer {
  const AndroidRinger();

  @override
  Future<void> plan(List<PlannedReminder> reminders, Set<String> validKeys) =>
      platformChannel.invokeMethod<void>('planReminders', {
        'reminders': [for (final reminder in reminders) reminder.toJson()],
        'valid_keys': validKeys.toList(),
      });
}

/// Rings while the page is open: as a notice of the browser when the person allowed
/// those, else in the page itself.
class PageRinger extends ChangeNotifier implements Ringer {
  PageRinger({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _rungKeys = <String>{};
  final _snoozedUntil = <PlannedReminder, DateTime>{};
  List<PlannedReminder> _planned = const [];
  Timer? _timer;

  /// What the page shows now.
  final shown = <PlannedReminder>[];

  @override
  Future<void> plan(List<PlannedReminder> reminders, Set<String> validKeys) async {
    _planned = reminders;
    shown.removeWhere((reminder) => !validKeys.contains(reminder.key));
    _snoozedUntil.removeWhere((reminder, _) => !validKeys.contains(reminder.key));
    notifyListeners();
    _ring();
  }

  void dismiss(PlannedReminder reminder) {
    shown.remove(reminder);
    notifyListeners();
  }

  void snooze(PlannedReminder reminder) {
    _snoozedUntil[reminder] = clockTimeOf(_now()).add(snoozeLength);
    dismiss(reminder);
    _ring();
  }

  /// Shows what is due, and waits for the next.
  void _ring() {
    final now = clockTimeOf(_now());
    for (final reminder in _planned) {
      if (reminder.at.isAfter(now) || !_rungKeys.add(reminder.key)) continue;
      _show(reminder);
    }
    for (final MapEntry(key: reminder, value: until) in _snoozedUntil.entries.toList()) {
      if (until.isAfter(now)) continue;
      _snoozedUntil.remove(reminder);
      _show(reminder);
    }
    _waitForNext(now);
  }

  void _show(PlannedReminder reminder) {
    if (showBrowserNotice(reminder.title, reminder.text, reminder.key)) return;
    shown.add(reminder);
    notifyListeners();
  }

  void _waitForNext(DateTime now) {
    _timer?.cancel();
    DateTime? next;
    for (final at in [..._planned.map((reminder) => reminder.at), ..._snoozedUntil.values]) {
      if (at.isAfter(now) && (next == null || at.isBefore(next))) next = at;
    }
    if (next == null) return;
    final wait = next.difference(now);
    _timer = Timer(wait < _longestWait ? wait : _longestWait, _ring);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
