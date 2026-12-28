import '../data/reminders.dart';

/// The line under the title of a reminder, like "Today, in My Tasks".
String reminderText(Reminder reminder, String listTitle) => switch (reminder.kind) {
  ReminderKind.date => 'Today, in $listTitle',
  ReminderKind.deadline => 'The deadline is today, in $listTitle',
};
