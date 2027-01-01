import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import 'day_words.dart';
import 'focus_ring.dart';
import 'look.dart';
import 'tag_picker.dart';
import 'task_details.dart';
import 'task_drag.dart';
import 'task_menu.dart';
import 'widgets.dart';

/// Finishes a task, and offers to undo that.
void completeWithUndo(BuildContext context, TasksData data, Task task) {
  final undo = data.completeTask(task);
  showUndo(ScaffoldMessenger.of(context), 'Task completed', undo);
}

/// Deletes a task, and offers to undo that.
void deleteWithUndo(BuildContext context, TasksData data, Task task) {
  final undo = data.deleteTask(task);
  showUndo(ScaffoldMessenger.of(context), 'Task deleted', undo);
}

/// An open task: a tick box, what it says, and a star.
class TaskRow extends StatefulWidget {
  const TaskRow({
    super.key,
    required this.data,
    required this.task,
    this.isIndented = false,
    this.isInOwnOrder = false,
    this.isUnderItsDay = false,
  });

  final TasksData data;
  final Task task;

  /// True under its parent.
  final bool isIndented;

  /// True in a list with the order of the person. Only there it can be dragged.
  final bool isInOwnOrder;

  /// True below a heading with its date.
  final bool isUnderItsDay;

  @override
  State<TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<TaskRow> {
  final _menu = MenuController();

  TasksData get data => widget.data;
  Task get task => widget.task;

  void _openMenu([Offset? position]) => _menu.open(position: position);

  @override
  Widget build(BuildContext context) {
    final row = _buildRow(context);
    if (!widget.isInOwnOrder) return row;
    return TaskDropTarget(
      data: data,
      task: task,
      child: HeldToDrag<Task>(item: task, title: task.title, onHeldStill: _openMenu, child: row),
    );
  }

  Widget _buildRow(BuildContext context) {
    final isMovingOn = data.isMovingOn(task);
    return Padding(
      padding: EdgeInsets.only(left: widget.isIndented ? 32 : 0),
      child: Opacity(
        opacity: isMovingOn ? 0.5 : 1,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TickButton(
              title: task.title,
              isTicked: isMovingOn,
              onPressed: isMovingOn ? null : () => completeWithUndo(context, data, task),
            ),
            Expanded(child: _buildWords(context)),
            StarButton(
              title: task.title,
              isStarred: task.isStarred,
              onChanged: (isStarred) => data.setStarred(task, isStarred),
            ),
          ],
        ),
      ),
    );
  }

  /// The words open the task. A long press or a right click opens its menu.
  Widget _buildWords(BuildContext context) => MenuAnchor(
    controller: _menu,
    menuChildren: buildTaskMenu(
      data,
      task,
      isInOwnOrder: widget.isInOwnOrder,
      onDelete: () => deleteWithUndo(context, data, task),
    ),
    child: FocusRing(
      radius: 8,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.contextMenu): _openMenu,
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): _openMenu,
        },
        child: MergeSemantics(
          child: Semantics(
            onLongPress: _openMenu,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => openTask(context, data, task),
              // Where a long press starts to drag, the drag opens the menu.
              onLongPress: widget.isInOwnOrder && !dragsAtOnce ? null : _openMenu,
              onSecondaryTapUp: (details) => _openMenu(details.localPosition),
              child: TaskWords(data: data, task: task, isUnderItsDay: widget.isUnderItsDay),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The title of a task, a line of its details, and when it is.
class TaskWords extends StatelessWidget {
  const TaskWords({super.key, required this.data, required this.task, this.isUnderItsDay = false});

  final TasksData data;
  final Task task;
  final bool isUnderItsDay;

  @override
  Widget build(BuildContext context) {
    final notes = task.notes.trim();
    final chips = _buildChips(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 11, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              titleWords(task),
              style: const TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600),
            ),
            if (notes.isNotEmpty)
              Text(
                notes.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: context.palette.soft),
              ),
            if (chips.isNotEmpty) Wrap(spacing: 6, runSpacing: 6, children: chips),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChips(BuildContext context) {
    final deadline = task.deadline, today = data.today;
    final dateWords = _writeDate(context);
    return [
      if (dateWords.isNotEmpty || task.isRepeating)
        _Chip(
          icon: task.isRepeating ? Icons.repeat : null,
          label: task.isRepeating ? 'Repeats' : null,
          words: dateWords,
          isLate: task.date!.isBefore(today),
        ),
      if (deadline != null)
        _Chip(
          icon: Icons.flag_outlined,
          label: 'Deadline',
          words: shortDate(deadline, today),
          isLate: deadline.isBefore(today),
        ),
      for (final tag in task.tags) _Chip(icon: tagIcon, label: 'Tag', words: tag, isLate: false),
    ];
  }

  /// The date and the time, or only the time below a heading with the date.
  String _writeDate(BuildContext context) {
    final date = task.date, time = task.time;
    return [
      if (date != null && !isUnderItsDay) nearDay(date, data.today),
      if (time != null) clockWords(context, time),
    ].join(', ');
  }
}

/// A task can be without a title, because Google's can.
String titleWords(Task task) => task.title.trim().isEmpty ? '(No title)' : task.title;

/// A date, a deadline or a tag. A late one says so, because not everyone sees its colour.
class _Chip extends StatelessWidget {
  const _Chip({this.icon, this.label, required this.words, required this.isLate});

  final IconData? icon;

  /// What the icon stands for, for screen readers.
  final String? label;
  final String words;
  final bool isLate;

  @override
  Widget build(BuildContext context) {
    final colour = isLate ? context.palette.dangerInk : context.palette.soft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: context.palette.edge),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (icon != null) Icon(icon, size: 14, color: colour, semanticLabel: label),
          if (words.isNotEmpty)
            Flexible(
              child: Text(
                isLate ? '$words, late' : words,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colour),
              ),
            ),
        ],
      ),
    );
  }
}

/// The round box that finishes a task.
class _TickButton extends StatelessWidget {
  const _TickButton({required this.title, required this.isTicked, required this.onPressed});

  final String title;
  final bool isTicked;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Complete $title',
    onPressed: onPressed,
    icon: Icon(
      isTicked ? Icons.check_circle_outline : Icons.circle_outlined,
      size: 22,
      color: context.palette.soft,
    ),
  );
}

class StarButton extends StatelessWidget {
  const StarButton({
    super.key,
    required this.title,
    required this.isStarred,
    required this.onChanged,
  });

  final String title;
  final bool isStarred;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: isStarred ? 'Remove star from $title' : 'Star $title',
    onPressed: () => onChanged(!isStarred),
    icon: Icon(
      isStarred ? Icons.star : Icons.star_border,
      size: 22,
      color: isStarred ? context.palette.star : context.palette.soft,
    ),
  );
}

/// A finished task, which can be opened again.
class CompletedRow extends StatelessWidget {
  const CompletedRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Reopen ${task.title}',
        onPressed: () => data.reopenTask(task),
        icon: Icon(Icons.check, size: 22, color: context.palette.accent),
      ),
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => openTask(context, data, task),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
            child: Text(
              titleWords(task),
              style: TextStyle(
                fontSize: 16,
                color: context.palette.soft,
                decoration: TextDecoration.lineThrough,
                decorationColor: context.palette.soft,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
