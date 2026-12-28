// Buttons and questions for the parts of a task.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'look.dart';

/// The days that home takes.
final _firstDay = DateTime(1900);
final _lastDay = DateTime(2200, 12, 31);

/// Asks for a day, starting at [day] or else [today]. Returns null when the person
/// goes back.
Future<DateTime?> pickDay(BuildContext context, DateTime? day, DateTime today) async {
  final start = day ?? today;
  final picked = await showDatePicker(
    context: context,
    initialDate: DateTime(start.year, start.month, start.day),
    currentDate: DateTime(today.year, today.month, today.day),
    firstDate: _firstDay,
    lastDate: _lastDay,
  );
  if (picked == null) return null;
  return DateTime.utc(picked.year, picked.month, picked.day);
}

/// A round button for a part of a task, with a cross that takes its value away.
class ChoiceButton extends StatelessWidget {
  const ChoiceButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.onClear,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Null while there is nothing to take away.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => InputChip(
    avatar: Icon(icon, size: 18, color: context.palette.ink),
    label: Text(label),
    onPressed: onPressed,
    onDeleted: onClear,
    deleteButtonTooltipMessage: 'Remove $label',
    backgroundColor: context.palette.card,
    side: BorderSide(color: context.palette.edge),
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    labelStyle: TextStyle(
      fontFamily: tasksFont,
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: context.palette.ink,
    ),
  );
}

/// The list that a task is in, with a menu of the others.
class ListPicker extends StatelessWidget {
  const ListPicker({super.key, required this.lists, required this.chosen, required this.onChosen});

  final List<TaskList> lists;
  final TaskList chosen;
  final ValueChanged<TaskList> onChosen;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final list in lists)
        MenuItemButton(
          onPressed: () => onChosen(list),
          trailingIcon: list.id == chosen.id ? const Icon(Icons.check, size: 18) : null,
          child: Text(list.title),
        ),
    ],
    builder: (context, menu, _) => TextButton.icon(
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.keyboard_arrow_down, size: 18),
      label: Text(chosen.title, overflow: TextOverflow.ellipsis),
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(
          fontFamily: tasksFont,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
