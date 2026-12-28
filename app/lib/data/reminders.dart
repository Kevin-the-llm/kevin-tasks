// When to remind the person of what. A phone sets its alarms from this, and an
// open page its timers.
import 'days.dart';
import 'models.dart';

enum ReminderKind { date, deadline }

/// One reminder for a task.
class Reminder {
  const Reminder({required this.task, required this.kind, required this.at});

  final Task task;
  final ReminderKind kind;

  /// The clock time to remind the person, wherever they are, as a UTC date.
  final DateTime at;

  /// The same for the same reminder, each time it is worked out. A task that gets
  /// another date gets another key, and rings again.
  String get key => '${task.id} ${kind.name} ${writeClockTime(at)}';
}

/// The reminders for a task: at its date, and at its deadline. A finished one has
/// none. A repeating one only has the next, because its later dates come from home.
List<Reminder> remindersOf(Task task, TaskSettings settings) {
  if (task.isCompleted) return const [];
  final date = task.date, deadline = task.deadline;
  final time = task.time ?? (settings.remindsWithoutTime ? settings.dayReminderTime : null);
  return [
    if (date != null && time != null)
      Reminder(task: task, kind: ReminderKind.date, at: atClockTime(date, time)),
    if (deadline != null)
      Reminder(
        task: task,
        kind: ReminderKind.deadline,
        at: atClockTime(deadline, settings.dayReminderTime),
      ),
  ];
}
