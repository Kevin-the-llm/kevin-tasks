// One task with all its parts. Each part is saved when the person leaves it.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_api.dart';
import '../data/tasks_data.dart';
import '../platform/link_opener.dart';
import 'form_rows.dart';
import 'list_view.dart';
import 'look.dart';
import 'pickers.dart';
import 'saved_text.dart';
import 'subtasks_card.dart';
import 'task_date_rows.dart';
import 'task_row.dart';
import 'widgets.dart';

void openTask(BuildContext context, TasksData data, Task task) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TaskDetails(data: data, taskId: task.id),
    ),
  );
}

class TaskDetails extends StatelessWidget {
  const TaskDetails({super.key, required this.data, required this.taskId});

  final TasksData data;
  final String taskId;

  /// The widest that the page gets, so that lines stay short on a computer.
  static const _maxWidth = 680.0;

  /// Saves the text that the person is in. Without the second call that comes only
  /// after what a button does, like finishing the task.
  void _leaveText() {
    FocusManager.instance.primaryFocus?.unfocus();
    FocusManager.instance.applyFocusChangesIfNeeded();
  }

  void _delete(BuildContext context, Task task) {
    _leaveText();
    deleteWithUndo(context, data, task);
    Navigator.of(context).pop();
  }

  void _complete(BuildContext context, Task task) {
    _leaveText();
    completeWithUndo(context, data, task);
    Navigator.of(context).pop();
  }

  void _skip(Task task) {
    _leaveText();
    data.skipTask(task);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (_, _) => _leaveText(),
    child: ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final task = data.findTask(taskId);
        if (task == null) {
          return Scaffold(appBar: AppBar(), body: const EmptyWords('This task was deleted.'));
        }
        return _buildTask(context, task);
      },
    ),
  );

  Widget _buildTask(BuildContext context, Task task) => Scaffold(
    appBar: AppBar(
      actions: [
        StarButton(
          title: task.title,
          isStarred: task.isStarred,
          onChanged: (isStarred) => data.setStarred(task, isStarred),
        ),
        IconButton(
          tooltip: 'Delete task',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _delete(context, task),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: _buildParts(context, task),
                ),
              ),
              _buildEnd(context, task),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildParts(BuildContext context, Task task) => [
    Align(alignment: Alignment.centerLeft, child: _buildPlace(context, task)),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: SavedText(
        key: const ValueKey('title'),
        text: task.title,
        hint: 'Title',
        maxLength: 1024,
        isTitle: true,
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: context.palette.ink),
        onSave: (title) => data.changeTask(task, {'title': title}),
      ),
    ),
    FormCard(
      rows: [
        FormRow(
          icon: Icons.notes,
          child: SavedText(
            key: const ValueKey('notes'),
            text: task.notes,
            hint: 'Details',
            maxLength: 8192,
            style: TextStyle(fontSize: 16, color: context.palette.ink),
            onSave: (notes) => data.changeTask(task, {'notes': notes}),
          ),
        ),
        DateRow(data: data, task: task),
        if (task.date != null) TimeRow(data: data, task: task),
        if (!task.isRepeating) DeadlineRow(data: data, task: task),
        if (_whyNoRepeat(task) == null) RepeatRow(data: data, task: task),
        for (final link in task.links) _LinkRow(link: link),
      ],
    ),
    if (_whyNoRepeat(task) case final reason?) EmptyWords(reason),
    const SizedBox(height: 14),
    if (task.isRepeating)
      const EmptyWords("A repeating task can't have subtasks or a deadline.")
    else if (task.parentId == null)
      // With the key, the card and its open field stay when a line above it comes or goes.
      SubtasksCard(key: const ValueKey('subtasks'), data: data, task: task),
  ];

  /// Why the task can't repeat, or null when it can. A task that repeats already
  /// always shows its rule.
  String? _whyNoRepeat(Task task) {
    if (task.isRepeating) return null;
    if (task.parentId != null) return "A subtask can't repeat, or have subtasks of its own.";
    if (data.subtasks(task).isNotEmpty) return "A task with subtasks can't repeat.";
    if (task.deadline != null) return "A task with a deadline can't repeat.";
    return null;
  }

  /// The list, or the parent of a subtask. A subtask is always in its parent's list.
  Widget _buildPlace(BuildContext context, Task task) {
    final parent = task.parentId == null ? null : data.findTask(task.parentId!);
    if (parent != null) {
      return TextButton(
        onPressed: () => openTask(context, data, parent),
        child: Text('Part of ${titleWords(parent)}'),
      );
    }
    final list = data.findList(task.listId);
    if (list == null) return const SizedBox.shrink();
    return ListPicker(
      lists: data.lists,
      chosen: list,
      onChosen: (chosen) {
        if (chosen.id != list.id) data.moveTask(task.id, TaskPlace(listId: chosen.id));
      },
    );
  }

  Widget _buildEnd(BuildContext context, Task task) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
    child: OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        if (task.isRepeating && !task.isCompleted)
          TextButton(
            onPressed: data.isMovingOn(task) ? null : () => _skip(task),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Skip this time'),
          ),
        if (task.isCompleted)
          FilledButton(
            onPressed: () => data.reopenTask(task),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Reopen'),
          )
        else
          FilledButton(
            onPressed: data.isMovingOn(task) ? null : () => _complete(context, task),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Mark completed'),
          ),
      ],
    ),
  );
}

/// Where a task came from, like a mail. An address that can't be opened is only
/// shown.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link});

  final TaskLink link;

  Future<void> _open(BuildContext context, Uri address) async {
    final wasOpened = await openInBrowser(address);
    if (!wasOpened && context.mounted) showMessage(context, 'Nothing on this phone can open it.');
  }

  @override
  Widget build(BuildContext context) {
    final address = readWebAddress(link.url);
    return FormRow(
      icon: Icons.link,
      label: address == null ? 'Link' : 'Link to ${address.host}',
      onTap: address == null ? null : () => _open(context, address),
      child: Text(link.title.isEmpty ? link.url : link.title),
    );
  }
}
