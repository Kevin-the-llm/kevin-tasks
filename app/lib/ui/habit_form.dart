// A new Habit, or one that is there already. It is saved with a button, because each
// change goes to Habitica at once.
import 'package:material_ui/material_ui.dart';

import '../data/habits.dart';
import '../data/tasks_data.dart';
import 'difficulty_card.dart';
import 'form_rows.dart';
import 'home_call.dart';
import 'questions.dart';

/// Opens a Habit, or a form for a new one.
Future<void> openHabitForm(BuildContext context, TasksData data, {Habit? habit}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HabitForm(data: data, habit: habit),
      ),
    );

class HabitForm extends StatefulWidget {
  const HabitForm({super.key, required this.data, this.habit});

  final TasksData data;

  /// Null for a new one.
  final Habit? habit;

  @override
  State<HabitForm> createState() => _HabitFormState();
}

class _HabitFormState extends State<HabitForm> {
  late final Habit _start = widget.habit ?? const Habit(id: '', title: '');
  late final _title = TextEditingController(text: _start.title);
  late final _notes = TextEditingController(text: _start.notes);
  late bool _hasPlus = _start.hasPlus;
  late bool _hasMinus = _start.hasMinus;
  late HabitResets _resets = _start.resets;
  late String _difficulty = _start.difficulty;
  bool _isSending = false;

  Habits get _habits => widget.data.habitica.habits;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// A Habit without a plus and a minus could never be tapped.
  bool get _canSave => !_isSending && _title.text.trim().isNotEmpty && (_hasPlus || _hasMinus);

  /// Makes a call, and closes the form once it worked.
  Future<void> _send(Future<void> Function() call) async {
    setState(() => _isSending = true);
    final isDone = await askHome(context, () async {
      await call();
      return true;
    });
    if (!mounted) return;
    setState(() => _isSending = false);
    if (isDone ?? false) Navigator.of(context).pop();
  }

  Future<void> _save() async {
    final fields = {
      'title': _title.text.trim(),
      'notes': _notes.text.trim(),
      'has_plus': _hasPlus,
      'has_minus': _hasMinus,
      'resets': _resets.name,
      'difficulty': _difficulty,
    };
    final habit = widget.habit;
    await _send(() => habit == null ? _habits.add(fields) : _habits.change(habit, fields));
  }

  Future<void> _delete(Habit habit) async {
    final isSure = await askYesOrNo(
      context,
      question: 'Delete "${habit.title}" in Habitica too? This can\'t be undone.',
      yes: 'Delete',
      no: 'Keep it',
    );
    if (isSure && mounted) await _send(() => _habits.delete(habit));
  }

  @override
  Widget build(BuildContext context) {
    final habit = widget.habit;
    return Scaffold(
      appBar: AppBar(
        title: Text(habit == null ? 'New Habit' : 'Habit'),
        actions: [
          if (habit != null)
            IconButton(
              tooltip: 'Delete Habit',
              icon: const Icon(Icons.delete_outline),
              onPressed: _isSending ? null : () => _delete(habit),
            ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.all(16), children: _buildParts()),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildParts() => [
    TextField(
      controller: _title,
      autofocus: widget.habit == null,
      maxLength: 1024,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Habit', counterText: ''),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _notes,
      maxLength: 8192,
      minLines: 1,
      maxLines: 4,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Details', counterText: ''),
    ),
    const SizedBox(height: 20),
    FormCard(
      rows: [
        SwitchRow(
          words: 'Plus',
          note: 'Doing it is good, and earns XP and gold',
          isOn: _hasPlus,
          onChanged: (isOn) => setState(() => _hasPlus = isOn),
        ),
        SwitchRow(
          words: 'Minus',
          note: 'Doing it is bad, and costs health',
          isOn: _hasMinus,
          onChanged: (isOn) => setState(() => _hasMinus = isOn),
        ),
        FormChoice<HabitResets>(
          hasMarkSpace: false,
          label: 'Count again from 0',
          value: _resets,
          choices: const {
            HabitResets.daily: 'Every day',
            HabitResets.weekly: 'Every week',
            HabitResets.monthly: 'Every month',
          },
          onChanged: (resets) => setState(() => _resets = resets),
        ),
      ],
    ),
    const SizedBox(height: 20),
    const CardHeading('Difficulty'),
    DifficultyChips(
      chosen: _difficulty,
      onChosen: (difficulty) => setState(() => _difficulty = difficulty),
    ),
    const SizedBox(height: 24),
    ListenableBuilder(
      listenable: _title,
      builder: (context, _) => FilledButton(
        onPressed: _canSave ? _save : null,
        style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
        child: const Text('Save'),
      ),
    ),
  ];
}
