import 'package:material_ui/material_ui.dart';

import '../data/days.dart';
import '../data/models.dart';
import '../data/tasks_data.dart';
import 'day_words.dart';
import 'pickers.dart';
import 'widgets.dart';

/// The row in a card that starts a new task.
class AddTaskButton extends StatelessWidget {
  const AddTaskButton({super.key, required this.data, required this.list});

  final TasksData data;
  final TaskList list;

  @override
  Widget build(BuildContext context) => PlainButton(
    icon: Icons.add,
    label: 'Add a task',
    onPressed: () => openAddTask(context, data, list),
  );
}

/// Opens the sheet for a new task in [list].
Future<void> openAddTask(
  BuildContext context,
  TasksData data,
  TaskList list, {
  bool isStarred = false,
}) => showModalBottomSheet<void>(
  context: context,
  // Without it the sheet can't grow with the text or stay above the keyboard.
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (context) => _AddTaskSheet(data: data, list: list, isStarred: isStarred),
);

class _AddTaskSheet extends StatefulWidget {
  const _AddTaskSheet({required this.data, required this.list, required this.isStarred});

  final TasksData data;
  final TaskList list;
  final bool isStarred;

  @override
  State<_AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends State<_AddTaskSheet> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  late TaskList _list = widget.list;
  late bool _isStarred = widget.isStarred;
  DateTime? _date;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final date = _date;
    widget.data.addTask(_list.id, {
      'title': title,
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      if (date != null) 'date': writeDay(date),
      if (_isStarred) 'starred': true,
    });
    Navigator.of(context).pop();
  }

  Future<void> _pickDate() async {
    final date = await pickDay(context, _date, widget.data.today);
    if (date != null) setState(() => _date = date);
  }

  @override
  Widget build(BuildContext context) => Padding(
    // Stays above the keyboard.
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 1024,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              labelText: 'New task in ${_list.title}',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              counterText: '',
            ),
          ),
          TextField(
            controller: _notes,
            maxLength: 8192,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Details',
              border: InputBorder.none,
              counterText: '',
            ),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: _buildChoices(context)),
          _buildEnd(),
        ],
      ),
    ),
  );

  List<Widget> _buildChoices(BuildContext context) {
    final date = _date;
    return [
      ChoiceButton(
        icon: Icons.calendar_today_outlined,
        label: date == null ? 'Date' : nearDay(date, widget.data.today),
        onPressed: _pickDate,
        onClear: date == null ? null : () => setState(() => _date = null),
      ),
      ChoiceButton(
        icon: _isStarred ? Icons.star : Icons.star_border,
        label: _isStarred ? 'Starred' : 'Star',
        onPressed: () => setState(() => _isStarred = !_isStarred),
      ),
    ];
  }

  Widget _buildEnd() => Row(
    children: [
      Flexible(
        child: ListPicker(
          lists: widget.data.lists,
          chosen: _list,
          onChosen: (list) => setState(() => _list = list),
        ),
      ),
      const Spacer(),
      ListenableBuilder(
        listenable: _title,
        builder: (context, _) => FilledButton(
          onPressed: _title.text.trim().isEmpty ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
          child: const Text('Save'),
        ),
      ),
    ],
  );
}
