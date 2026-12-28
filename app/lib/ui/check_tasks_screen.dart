import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import 'day_words.dart';
import 'look.dart';
import 'pickers.dart';
import 'task_date_rows.dart';
import 'widgets.dart';

Future<void> openCheckTasks(BuildContext context, TasksData data) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => CheckTasksScreen(data: data)));

/// The tasks from Google that may miss their time, repeat or star. The list stays
/// until the person says that it is done.
class CheckTasksScreen extends StatelessWidget {
  const CheckTasksScreen({super.key, required this.data});

  final TasksData data;

  /// Nobody says that a task needs nothing, so only what was added counts.
  bool _isChecked(Task task) => task.time != null || task.isRepeating || task.isStarred;

  void _finish(BuildContext context) {
    data.forgetToCheck();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Check these tasks')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListenableBuilder(
            listenable: data,
            builder: (context, _) => Column(
              children: [
                Expanded(child: _buildTasks(context)),
                _buildEnd(context),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildTasks(BuildContext context) {
    final tasks = data.tasksToCheck;
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: tasks.length + 1,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: index == 0
            ? _buildIntroduction(context, tasks)
            : _TaskToCheck(data: data, task: tasks[index - 1]),
      ),
    );
  }

  Widget _buildIntroduction(BuildContext context, List<Task> tasks) {
    final checkedCount = tasks.where(_isChecked).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          "Google doesn't hand over times, repeats or stars. Add them back where you had them.",
        ),
        Text(
          '$checkedCount of ${tasks.length} changed',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.palette.soft),
        ),
      ],
    );
  }

  Widget _buildEnd(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () => _finish(context),
          style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

class _TaskToCheck extends StatelessWidget {
  const _TaskToCheck({required this.data, required this.task});

  final TasksData data;
  final Task task;

  Future<void> _pickTime(BuildContext context) async {
    final time = await pickTime(context, task.time);
    if (time != null) data.changeTask(task, {'time': time});
  }

  @override
  Widget build(BuildContext context) {
    final date = task.date;
    final place = 'from ${data.findList(task.listId)?.title ?? ''}';
    return PaperCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Heading(task.title, size: 16),
            Text(
              date == null ? place : '${shortDay(date, data.today)}, $place',
              style: TextStyle(fontSize: 14, color: context.palette.soft),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: _buildChoices(context)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChoices(BuildContext context) {
    final time = task.time;
    return [
      if (task.date != null)
        ChoiceButton(
          icon: Icons.schedule,
          label: time == null ? 'Time' : clockWords(context, time),
          onPressed: () => _pickTime(context),
          onClear: time == null ? null : () => data.changeTask(task, {'time': null}),
        ),
      if (whyNoRepeat(data, task) == null)
        RepeatMenu(
          data: data,
          task: task,
          buildButton: (words, onPressed) =>
              ChoiceButton(icon: Icons.repeat, label: words ?? 'Repeat', onPressed: onPressed),
        ),
      ChoiceButton(
        icon: task.isStarred ? Icons.star : Icons.star_border,
        label: task.isStarred ? 'Starred' : 'Star',
        onPressed: () => data.setStarred(task, !task.isStarred),
      ),
    ];
  }
}
