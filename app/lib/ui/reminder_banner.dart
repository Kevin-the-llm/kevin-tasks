import 'package:material_ui/material_ui.dart';

import '../data/tasks_data.dart';
import '../platform/reminder_watch.dart';
import 'look.dart';

/// The reminders that an open page shows itself, one under the other.
class ReminderBanner extends StatelessWidget {
  const ReminderBanner({super.key, required this.data, required this.ringer});

  final TasksData data;
  final PageRinger ringer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ringer,
    builder: (context, _) => Column(
      children: [
        for (final reminder in ringer.shown)
          _ReminderCard(
            reminder: reminder,
            onDone: () => _complete(reminder),
            onSnooze: () => ringer.snooze(reminder),
            onDismiss: () => ringer.dismiss(reminder),
          ),
      ],
    ),
  );

  void _complete(PlannedReminder reminder) {
    ringer.dismiss(reminder);
    data.completeShownTask(reminder.taskId, reminder.date);
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.onDone,
    required this.onSnooze,
    required this.onDismiss,
  });

  final PlannedReminder reminder;
  final VoidCallback onDone;
  final VoidCallback onSnooze;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      decoration: BoxDecoration(
        color: context.palette.tint,
        border: Border(bottom: BorderSide(color: context.palette.edge)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _buildWords(context)),
              IconButton(
                tooltip: 'Dismiss the reminder',
                icon: const Icon(Icons.close, size: 20),
                onPressed: onDismiss,
              ),
            ],
          ),
          Transform.translate(
            // The words of the first button stand under the title.
            offset: const Offset(-12, 0),
            child: Wrap(
              children: [
                TextButton(onPressed: onDone, child: const Text('Done')),
                TextButton(onPressed: onSnooze, child: const Text('Snooze 1 hour')),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildWords(BuildContext context) {
    final ink = context.palette.tintInk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reminder.title,
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        Text(reminder.text, style: TextStyle(color: ink)),
      ],
    );
  }
}
