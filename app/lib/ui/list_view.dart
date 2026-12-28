// The tasks of one list, and those with a star.
import 'package:material_ui/material_ui.dart';

import '../data/days.dart';
import '../data/models.dart';
import '../data/task_order.dart';
import '../data/tasks_data.dart';
import 'add_task.dart';
import 'day_words.dart';
import 'list_menu.dart';
import 'look.dart';
import 'sort_button.dart';
import 'task_drag.dart';
import 'task_row.dart';
import 'widgets.dart';

/// A line of a list: a task, or the heading of a day.
typedef _Line = ({Task? task, String? heading, bool isIndented, bool isUnderItsDay});

/// The open tasks of a list in its order, each with its subtasks right after it.
/// By date they are under headings.
List<_Line> _linesOf(TasksData data, TaskList list) {
  final lines = <_Line>[];
  String? lastHeading;
  for (final task in sortTasks(data.openTasks(list.id), list.sort)) {
    final heading = list.sort == ListSort.date ? _headingOf(task, data.today) : null;
    if (heading != null && heading != lastHeading) {
      lines.add((task: null, heading: heading, isIndented: false, isUnderItsDay: false));
      lastHeading = heading;
    }
    final isUnderItsDay = heading != null && heading != _late;
    lines.add((task: task, heading: null, isIndented: false, isUnderItsDay: isUnderItsDay));
    for (final subtask in data.openSubtasks(task)) {
      lines.add((task: subtask, heading: null, isIndented: true, isUnderItsDay: false));
    }
  }
  return lines;
}

const _late = 'Late';

String _headingOf(Task task, DateTime today) {
  final date = task.date;
  if (date == null) return 'No date';
  if (date.isBefore(today)) return _late;
  final day = shortDay(date, today);
  if (date == today) return 'Today, $day';
  return date == addDays(today, 1) ? 'Tomorrow, $day' : day;
}

/// Shows one line of a list.
class _LineView extends StatelessWidget {
  const _LineView({required this.data, required this.list, required this.line});

  final TasksData data;
  final TaskList list;
  final _Line line;

  @override
  Widget build(BuildContext context) {
    final task = line.task, heading = line.heading;
    if (heading != null) {
      final colour = heading == _late ? context.palette.dangerInk : context.palette.soft;
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Heading(heading, size: 14, colour: colour),
      );
    }
    return TaskRow(
      key: ValueKey(task!.id),
      data: data,
      task: task,
      isIndented: line.isIndented,
      isInOwnOrder: list.sort == ListSort.mine,
      isUnderItsDay: line.isUnderItsDay,
    );
  }
}

/// The name of a list, with what can be done to it.
class _ListHead extends StatelessWidget {
  const _ListHead({required this.data, required this.list});

  final TasksData data;
  final TaskList list;

  @override
  Widget build(BuildContext context) => ListDropTarget(
    data: data,
    listId: list.id,
    child: Padding(
      padding: const EdgeInsets.only(left: 14, right: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Heading(list.title)),
              SortButton(data: data, list: list),
              ListMenuButton(data: data, list: list),
            ],
          ),
          if (list.sort != ListSort.mine)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                sortWords(list.sort),
                style: TextStyle(fontSize: 14, color: context.palette.soft),
              ),
            ),
        ],
      ),
    ),
  );
}

/// A card as long as its rows. It makes only the rows that are on the screen.
class _CardSliver extends StatelessWidget {
  const _CardSliver({required this.slivers});

  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => DecoratedSliver(
    decoration: cardDecoration(context.palette),
    sliver: SliverPadding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      sliver: SliverMainAxisGroup(slivers: slivers),
    ),
  );
}

/// One list on the whole page.
class ListPage extends StatelessWidget {
  const ListPage({super.key, required this.data, required this.list, required this.hasAddButton});

  final TasksData data;
  final TaskList list;

  /// True where the round button for a new task is missing.
  final bool hasAddButton;

  @override
  Widget build(BuildContext context) {
    final lines = _linesOf(data, list);
    return _Page(
      onRefresh: data.refresh,
      slivers: [
        _CardSliver(
          slivers: [
            SliverToBoxAdapter(
              child: _ListHead(data: data, list: list),
            ),
            if (hasAddButton)
              SliverToBoxAdapter(
                child: AddTaskButton(data: data, list: list),
              ),
            if (lines.isEmpty) const SliverToBoxAdapter(child: EmptyWords('No tasks here.')),
            SliverList.builder(
              itemCount: lines.length,
              itemBuilder: (context, index) =>
                  _LineView(data: data, list: list, line: lines[index]),
            ),
          ],
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        SliverToBoxAdapter(
          child: PaperCard(
            child: CompletedSection(key: ValueKey(list.id), data: data, list: list),
          ),
        ),
      ],
    );
  }
}

/// The tasks with a star, from every list.
class StarredPage extends StatelessWidget {
  const StarredPage({super.key, required this.data});

  final TasksData data;

  @override
  Widget build(BuildContext context) {
    final tasks = data.starredTasks;
    return _Page(
      onRefresh: data.refresh,
      slivers: [
        _CardSliver(
          slivers: [
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Heading('Starred'),
              ),
            ),
            if (tasks.isEmpty)
              const SliverToBoxAdapter(child: EmptyWords('Tasks with a star show up here.')),
            SliverList.builder(
              itemCount: tasks.length,
              itemBuilder: (context, index) =>
                  TaskRow(key: ValueKey(tasks[index].id), data: data, task: tasks[index]),
            ),
          ],
        ),
      ],
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.onRefresh, required this.slivers});

  final RefreshCallback onRefresh;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: CustomScrollView(
      // A short list can be pulled down too.
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          // The room at the end is for the round button.
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    ),
  );
}

class EmptyWords extends StatelessWidget {
  const EmptyWords(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(14),
    child: Text(words, style: TextStyle(color: context.palette.soft)),
  );
}

/// Every list in a card of its own, side by side where there is room.
class AllListsPage extends StatelessWidget {
  const AllListsPage({super.key, required this.data, required this.onOpen});

  final TasksData data;

  /// Shows one list by itself.
  final ValueChanged<TaskList> onOpen;

  static const _narrowestCard = 320.0;
  static const _gap = 18.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth - 2 * _gap;
      final columns = ((width + _gap) / (_narrowestCard + _gap)).floor().clamp(1, 4);
      final cardWidth = (width - (columns - 1) * _gap) / columns;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(_gap),
        child: Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final list in data.lists)
              SizedBox(
                width: cardWidth,
                child: _ListCard(data: data, list: list, onOpen: () => onOpen(list)),
              ),
          ],
        ),
      );
    },
  );
}

/// A list among others. A very long one shows only its start.
class _ListCard extends StatelessWidget {
  const _ListCard({required this.data, required this.list, required this.onOpen});

  final TasksData data;
  final TaskList list;
  final VoidCallback onOpen;

  static const _mostLines = 50;

  @override
  Widget build(BuildContext context) {
    final lines = _linesOf(data, list);
    return PaperCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ListHead(data: data, list: list),
            AddTaskButton(data: data, list: list),
            if (lines.isEmpty) const EmptyWords('No tasks here.'),
            for (final line in lines.take(_mostLines))
              _LineView(data: data, list: list, line: line),
            if (lines.length > _mostLines)
              PlainButton(
                icon: Icons.expand_more,
                label: 'Show all ${data.countOpen(list.id)} tasks',
                onPressed: onOpen,
              ),
            const Divider(height: 13),
            CompletedSection(data: data, list: list),
          ],
        ),
      ),
    );
  }
}

/// The finished tasks of a list, closed at first.
class CompletedSection extends StatefulWidget {
  const CompletedSection({super.key, required this.data, required this.list});

  final TasksData data;
  final TaskList list;

  @override
  State<CompletedSection> createState() => _CompletedSectionState();
}

class _CompletedSectionState extends State<CompletedSection> {
  static const _rowsPerStep = 50;

  bool _isOpen = false;
  bool _isLoading = false;
  int _mostRows = _rowsPerStep;

  Future<void> _showMore(int count) async {
    if (count <= _mostRows) {
      setState(() => _isLoading = true);
      await widget.data.loadOlder(widget.list.id);
      if (!mounted) return;
    }
    setState(() {
      _isLoading = false;
      _mostRows += _rowsPerStep;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data, listId = widget.list.id;
    final tasks = data.completedTasks(listId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHead(tasks.length),
        if (_isOpen) ...[
          for (final task in tasks.take(_mostRows))
            CompletedRow(key: ValueKey(task.id), data: data, task: task),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (tasks.length > _mostRows || data.hasOlder(listId))
            PlainButton(
              icon: Icons.history,
              label: 'Load older',
              onPressed: () => _showMore(tasks.length),
            ),
        ],
      ],
    );
  }

  Widget _buildHead(int count) => Semantics(
    expanded: _isOpen,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _isOpen = !_isOpen),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Completed ($count)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Icon(_isOpen ? Icons.expand_less : Icons.expand_more),
          ],
        ),
      ),
    ),
  );
}
