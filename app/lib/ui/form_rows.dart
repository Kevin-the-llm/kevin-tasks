// The rows of a card with the parts of a task: a sign on the left, then a value.
import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// A white card with a line between its rows.
class FormCard extends StatelessWidget {
  const FormCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final edge = context.palette.edge;
    return Material(
      color: context.palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) Divider(height: 1, color: edge),
            row,
          ],
        ],
      ),
    );
  }
}

/// One row. With [onTap] all of it can be tapped.
class FormRow extends StatelessWidget {
  const FormRow({
    super.key,
    this.icon,
    this.label,
    this.onTap,
    this.trailing,
    this.hasMarkSpace = true,
    required this.child,
  });

  /// The sign on the left.
  final IconData? icon;

  /// What the value is, in small words above it.
  final String? label;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Keeps the space of the sign when there is none, under a row that has one.
  final bool hasMarkSpace;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon, label = this.label, trailing = this.trailing;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              if (hasMarkSpace) ...[
                SizedBox(width: 20, child: icon == null ? null : FormIcon(icon)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [if (label != null) FormLabel(label), child],
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class FormIcon extends StatelessWidget {
  const FormIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 20, color: context.palette.soft);
}

/// The small words above a value.
class FormLabel extends StatelessWidget {
  const FormLabel(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.palette.soft),
  );
}

/// A row that opens a menu of [choices], each value with its words.
class FormChoice<T> extends StatelessWidget {
  const FormChoice({
    super.key,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.hasMarkSpace = true,
  });

  final bool hasMarkSpace;
  final String label;
  final T value;
  final Map<T, String> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: choice, value: words) in choices.entries)
        MenuItemButton(
          onPressed: () => onChanged(choice),
          trailingIcon: choice == value ? const Icon(Icons.check, size: 18) : null,
          child: Text(words),
        ),
    ],
    builder: (context, menu, _) => FormRow(
      hasMarkSpace: hasMarkSpace,
      label: label,
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
      trailing: const FormIcon(Icons.keyboard_arrow_down),
      child: Text(choices[value] ?? ''),
    ),
  );
}
