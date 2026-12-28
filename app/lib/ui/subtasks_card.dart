import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import 'task_row.dart';
import 'widgets.dart';

/// The subtasks of a task, with a field for one more.
class SubtasksCard extends StatefulWidget {
  const SubtasksCard({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  @override
  State<SubtasksCard> createState() => _SubtasksCardState();
}

class _SubtasksCardState extends State<SubtasksCard> {
  final _title = TextEditingController();
  final _focus = FocusNode();
  bool _isAdding = false;

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Saves the title, and stays open for the next one.
  void _add() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _isAdding = false);
      return;
    }
    widget.data.addSubtask(widget.task, title);
    _title.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => PaperCard(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Heading('Subtasks', size: 15),
          ),
          for (final subtask in widget.data.subtasks(widget.task))
            if (subtask.isCompleted)
              CompletedRow(key: ValueKey(subtask.id), data: widget.data, task: subtask)
            else
              TaskRow(key: ValueKey(subtask.id), data: widget.data, task: subtask),
          if (_isAdding)
            _buildField()
          else
            PlainButton(
              icon: Icons.add,
              label: 'Add a subtask',
              onPressed: () => setState(() => _isAdding = true),
            ),
        ],
      ),
    ),
  );

  Widget _buildField() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
    child: TextField(
      controller: _title,
      focusNode: _focus,
      autofocus: true,
      maxLength: 1024,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _add(),
      decoration: InputDecoration(
        hintText: 'New subtask',
        counterText: '',
        suffixIcon: IconButton(
          tooltip: 'Add the subtask',
          icon: const Icon(Icons.check),
          onPressed: _add,
        ),
      ),
    ),
  );
}
