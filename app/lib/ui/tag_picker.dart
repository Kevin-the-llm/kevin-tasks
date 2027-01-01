// The tags of a task: the words that the person puts on it, like Wall.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';
import 'form_rows.dart';
import 'pickers.dart';
import 'questions.dart';

/// The longest tag and the most on one task that home takes.
const _longestTag = 50;
const _mostTags = 20;

const tagIcon = Icons.sell_outlined;

/// A button for each tag, which takes it away, and one to add another.
class TagButtons extends StatelessWidget {
  const TagButtons({
    super.key,
    required this.knownTags,
    required this.chosen,
    required this.onChanged,
  });

  /// What the menu offers.
  final List<String> knownTags;
  final List<String> chosen;
  final ValueChanged<List<String>> onChanged;

  bool _isChosen(String tag) =>
      chosen.any((chosenTag) => chosenTag.toLowerCase() == tag.toLowerCase());

  void _add(String tag) {
    if (!_isChosen(tag)) onChanged([...chosen, tag]);
  }

  void _remove(String tag) => onChanged([
    for (final chosenTag in chosen)
      if (chosenTag != tag) chosenTag,
  ]);

  Future<void> _addNew(BuildContext context) async {
    final tag = await askText(
      context,
      title: 'New tag',
      text: '',
      action: 'Add it',
      maxLength: _longestTag,
    );
    if (tag != null && tag.isNotEmpty) _add(tag);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final tag in chosen)
        ChoiceButton(
          icon: tagIcon,
          label: tag,
          onPressed: () => _remove(tag),
          onClear: () => _remove(tag),
        ),
      if (chosen.length < _mostTags) _buildAddButton(context),
    ],
  );

  Widget _buildAddButton(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final tag in knownTags)
        if (!_isChosen(tag)) MenuItemButton(onPressed: () => _add(tag), child: Text(tag)),
      MenuItemButton(onPressed: () => _addNew(context), child: const Text('New tag…')),
    ],
    builder: (context, menu, _) => ChoiceButton(
      icon: Icons.add,
      label: 'Tag',
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

/// The row of a task with its tags.
class TagsRow extends StatelessWidget {
  const TagsRow({super.key, required this.data, required this.task});

  final TasksData data;
  final Task task;

  @override
  Widget build(BuildContext context) => FormRow(
    icon: tagIcon,
    label: 'Tags',
    child: TagButtons(
      knownTags: data.knownTags,
      chosen: task.tags,
      onChanged: (tags) => data.setTags(task, tags),
    ),
  );
}
