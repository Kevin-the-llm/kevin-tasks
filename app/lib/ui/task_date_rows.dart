// The rows of a task that say when it is: its date, time, deadline and repeat.
import 'package:material_ui/material_ui.dart';

import '../data/days.dart';
import '../data/habitica.dart';
import '../data/models.dart';
import '../data/repeat_rule.dart';
import '../data/tasks_data.dart';
import 'day_words.dart';
import 'form_rows.dart';
import 'look.dart';
import 'pickers.dart';
import 'questions.dart';
import 'repeat_picker.dart';
import 'repeat_words.dart';

/// A row with a value that can be picked, and taken away again.
class _PickedRow extends StatelessWidget {
  const _PickedRow({
    required this.icon,
    required this.label,
    required this.words,
    required this.onPick,
    required this.onClear,
  });

  final IconData icon;
  final String label;

  /// The value, or null without one.
  final String? words;
  final VoidCallback onPick;

  /// Null when the value can't be taken away.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final words = this.words;
    return FormRow(
      icon: icon,
      label: label,
      onTap: onPick,
      trailing: words == null || onClear == null
          ? null
          : IconButton(
              tooltip: 'Remove ${label.toLowerCase()}',
              icon: const Icon(Icons.close, size: 20),
              onPressed: onClear,
            ),
      child: Text(
        words ?? 'None',
        style: words == null ? TextStyle(color: context.palette.soft) : null,
      ),
    );
  }
}

class DateRow extends StatelessWidget {
  const DateRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  Future<void> _pick(BuildContext context) async {
    final oldDate = task.date;
    final date = await pickDay(context, oldDate, data.today);
    if (date == null || date == oldDate) return;
    data.changeTask(task, {'date': writeDay(date), ..._moveRule(oldDate, date)});
  }

  /// "Every Monday" becomes "every Tuesday" for a task that moves to a Tuesday.
  Map<String, Object?> _moveRule(DateTime? oldDate, DateTime newDate) {
    final rrule = task.rrule;
    if (rrule == null || oldDate == null) return const {};
    final rule = RepeatRule.read(rrule);
    if (rule == null) return const {};
    return {'rrule': rule.movedWith(oldDate, newDate).write()};
  }

  void _clear() => data.changeTask(task, {'date': null, if (task.time != null) 'time': null});

  @override
  Widget build(BuildContext context) {
    final date = task.date;
    return _PickedRow(
      icon: Icons.calendar_today_outlined,
      label: 'Date',
      words: date == null ? null : nearDay(date, data.today),
      onPick: () => _pick(context),
      // A repeating task needs its date.
      onClear: task.isRepeating ? null : _clear,
    );
  }
}

class TimeRow extends StatelessWidget {
  const TimeRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  Future<void> _pick(BuildContext context) async {
    final time = await pickTime(context, task.time);
    if (time != null && time != task.time) data.changeTask(task, {'time': time});
  }

  @override
  Widget build(BuildContext context) {
    final time = task.time;
    return _PickedRow(
      icon: Icons.schedule,
      label: 'Time',
      words: time == null ? null : clockWords(context, time),
      onPick: () => _pick(context),
      onClear: () => data.changeTask(task, {'time': null}),
    );
  }
}

class DeadlineRow extends StatelessWidget {
  const DeadlineRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  Future<void> _pick(BuildContext context) async {
    final deadline = await pickDay(context, task.deadline ?? task.date, data.today);
    if (deadline == null || deadline == task.deadline) return;
    data.changeTask(task, {'deadline': writeDay(deadline)});
  }

  @override
  Widget build(BuildContext context) {
    final deadline = task.deadline;
    return _PickedRow(
      icon: Icons.flag_outlined,
      label: 'Deadline',
      words: deadline == null ? null : nearDay(deadline, data.today),
      onPick: () => _pick(context),
      onClear: () => data.changeTask(task, {'deadline': null}),
    );
  }
}

/// Why a task can't repeat, or null when it can. A task that repeats already always
/// shows its rule.
String? whyNoRepeat(TasksData data, Task task) {
  if (task.isRepeating) return null;
  if (task.parentId != null) return "A subtask can't repeat, or have subtasks of its own.";
  if (task.deadline != null) return "A task with a deadline can't repeat.";
  return null;
}

/// How a task repeats.
class RepeatRow extends StatelessWidget {
  const RepeatRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  @override
  Widget build(BuildContext context) => RepeatMenu(
    data: data,
    task: task,
    buildButton: (words, onPressed) => FormRow(
      icon: Icons.repeat,
      label: 'Repeat',
      onTap: onPressed,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (task.isRepeating && data.isInHabitica(task))
            FormLabel(isDaily(task) ? 'Daily' : 'To Do'),
          const FormIcon(Icons.keyboard_arrow_down),
        ],
      ),
      child: Text(words ?? "Doesn't repeat"),
    ),
  );
}

/// A button that opens a menu of the common ways to repeat.
class RepeatMenu extends StatelessWidget {
  const RepeatMenu({super.key, required this.data, required this.task, required this.buildButton});

  final TasksData data;
  final Task task;

  /// Gets the words for the rule, or null for a task that doesn't repeat.
  final Widget Function(String? words, VoidCallback onPressed) buildButton;

  /// The first day. A task without a date gets one when it starts to repeat.
  DateTime get _start => task.date ?? data.today;

  Future<void> _save(BuildContext context, RepeatRule? rule) async {
    final rrule = rule?.write();
    if (rrule == task.rrule) return;
    final changes = {'rrule': rrule, if (task.date == null) 'date': writeDay(_start)};
    if (!await _mayLoseStreak(context, task.changed(changes))) return;
    data.changeTask(task, changes);
  }

  /// Asks before a Daily becomes a To Do, which makes it again in Habitica.
  Future<bool> _mayLoseStreak(BuildContext context, Task changed) async {
    if (!data.isInHabitica(task) || !isDaily(task) || isDaily(changed)) return true;
    return askYesOrNo(
      context,
      question: 'This becomes a To Do in Habitica. The streak of its Daily is lost.',
      yes: 'Change it',
      no: 'Keep the Daily',
    );
  }

  Future<void> _pickOwnRule(BuildContext context) async {
    final rrule = task.rrule;
    final oldRule = rrule == null ? null : RepeatRule.read(rrule);
    final rule = await pickRepeatRule(context, data.today, _start, oldRule);
    if (rule != null && context.mounted) await _save(context, rule);
  }

  @override
  Widget build(BuildContext context) {
    final rrule = task.rrule;
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(onPressed: () => _save(context, null), child: const Text("Doesn't repeat")),
        for (final rule in listCommonRules(_start))
          MenuItemButton(
            onPressed: () => _save(context, rule),
            // The words wrap when they are wider than a phone.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 80),
              child: Text(repeatWords(rule.write(), _start)),
            ),
          ),
        MenuItemButton(onPressed: () => _pickOwnRule(context), child: const Text('Custom…')),
      ],
      builder: (context, menu, _) => buildButton(
        rrule == null ? null : repeatWords(rrule, _start),
        () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}
