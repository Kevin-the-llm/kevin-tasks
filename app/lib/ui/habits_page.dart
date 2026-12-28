// The Habits at Habitica, each with its plus and its minus.
import 'package:material_ui/material_ui.dart';

import '../data/habits.dart';
import '../data/tasks_data.dart';
import 'habit_form.dart';
import 'home_call.dart';
import 'list_view.dart';
import 'look.dart';
import 'widgets.dart';

class HabitsPage extends StatefulWidget {
  const HabitsPage({super.key, required this.data});

  final TasksData data;

  @override
  State<HabitsPage> createState() => _HabitsPageState();
}

class _HabitsPageState extends State<HabitsPage> {
  late final AppLifecycleListener _lifecycle;

  Habits get _habits => widget.data.habitica.habits;

  @override
  void initState() {
    super.initState();
    // Home doesn't hear of what the person does in Habitica itself.
    _lifecycle = AppLifecycleListener(onResume: _habits.load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _habits.load());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _habits.load,
    child: ListView(
      // A short list can be pulled down too.
      physics: const AlwaysScrollableScrollPhysics(),
      // The room at the end is for the round button.
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
      children: [
        PaperCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 6, 14, 12),
                  child: Heading('Habits'),
                ),
                if (_habits.couldNotLoad) _buildProblem(),
                ..._buildRows(),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildProblem() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const EmptyWords("Can't get your Habits from Habitica right now."),
      PlainButton(icon: Icons.refresh, label: 'Try again', onPressed: _habits.load),
    ],
  );

  List<Widget> _buildRows() {
    final habits = _habits.all;
    if (habits == null) {
      if (_habits.couldNotLoad) return const [];
      return const [
        Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (habits.isEmpty) return const [EmptyWords('No Habits yet.')];
    return [
      for (final habit in habits)
        _HabitRow(key: ValueKey(habit.id), data: widget.data, habit: habit),
    ];
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({super.key, required this.data, required this.habit});

  final TasksData data;
  final Habit habit;

  void _score(BuildContext context, {required bool isPlus}) =>
      askHome(context, () => data.habitica.score(habit, isPlus: isPlus));

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        _ScoreButton(
          icon: Icons.add,
          tooltip: 'Plus for ${habit.title}',
          onPressed: habit.hasPlus ? () => _score(context, isPlus: true) : null,
        ),
        Expanded(child: _buildWords(context)),
        _ScoreButton(
          icon: Icons.remove,
          tooltip: 'Minus for ${habit.title}',
          onPressed: habit.hasMinus ? () => _score(context, isPlus: false) : null,
        ),
      ],
    ),
  );

  /// The words open the Habit, unless a challenge or a group has it.
  Widget _buildWords(BuildContext context) {
    final soft = TextStyle(fontSize: 14, color: context.palette.soft);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: habit.isOwn ? () => openHabitForm(context, data, habit: habit) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(habit.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            if (habit.notes.trim().isNotEmpty)
              Text(habit.notes.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: soft),
            Text(countsOf(habit), style: soft),
            if (!habit.isOwn) Text('From a challenge or a group', style: soft),
          ],
        ),
      ),
    );
  }
}

/// How often each side was tapped, like "3 plus, 1 minus this week".
String countsOf(Habit habit) {
  final counts = [
    if (habit.hasPlus) '${habit.plusCount} plus',
    if (habit.hasMinus) '${habit.minusCount} minus',
  ];
  if (counts.isEmpty) return 'No plus and no minus';
  final since = switch (habit.resets) {
    HabitResets.daily => 'today',
    HabitResets.weekly => 'this week',
    HabitResets.monthly => 'this month',
  };
  return '${counts.join(', ')} $since';
}

/// A round button. A side that the Habit doesn't have keeps its room, so that the
/// words of all rows begin at the same place.
class _ScoreButton extends StatelessWidget {
  const _ScoreButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 48, child: onPressed == null ? null : Center(child: _buildButton(context)));

  Widget _buildButton(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      backgroundColor: context.palette.tint,
      foregroundColor: context.palette.tintInk,
      minimumSize: const Size(40, 40),
    ),
    icon: Icon(icon, size: 22),
  );
}
