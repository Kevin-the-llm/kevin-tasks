import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/tasks_data.dart';

/// What the list says under its name.
String sortWords(ListSort sort) => switch (sort) {
  ListSort.mine => 'In my order',
  ListSort.date => 'Sorted by date',
  ListSort.deadline => 'Sorted by deadline',
  ListSort.starred => 'Sorted by star',
  ListSort.title => 'Sorted by title',
};

const _choices = {
  ListSort.mine: 'My order',
  ListSort.date: 'Date',
  ListSort.deadline: 'Deadline',
  ListSort.starred: 'Starred recently',
  ListSort.title: 'Title',
};

/// The button that opens the menu of orders.
class SortButton extends StatelessWidget {
  const SortButton({super.key, required this.data, required this.list});

  final TasksData data;
  final TaskList list;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: sort, value: words) in _choices.entries)
        MenuItemButton(
          onPressed: () => data.sortList(list, sort),
          trailingIcon: sort == list.sort ? const Icon(Icons.check, size: 18) : null,
          child: Text(words),
        ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: 'Sort ${list.title}',
      icon: const Icon(Icons.sort),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}
