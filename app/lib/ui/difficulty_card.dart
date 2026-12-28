import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import 'widgets.dart';

const _difficulties = {'trivial': 'Trivial', 'easy': 'Easy', 'medium': 'Medium', 'hard': 'Hard'};

/// What a task is worth in Habitica.
class DifficultyCard extends StatelessWidget {
  const DifficultyCard({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  @override
  Widget build(BuildContext context) => PaperCard(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          const Heading('Difficulty in Habitica', size: 15),
          DifficultyChips(
            chosen: task.difficulty,
            onChosen: (difficulty) => data.changeTask(task, {'difficulty': difficulty}),
          ),
        ],
      ),
    ),
  );
}

/// The four difficulties, with the one that is chosen.
class DifficultyChips extends StatelessWidget {
  const DifficultyChips({super.key, required this.chosen, required this.onChosen});

  final String chosen;
  final ValueChanged<String> onChosen;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    children: [
      for (final MapEntry(key: difficulty, value: words) in _difficulties.entries)
        ChoiceChip(
          label: Text(words),
          selected: chosen == difficulty,
          onSelected: (_) => onChosen(difficulty),
        ),
    ],
  );
}
