import 'package:material_ui/material_ui.dart';

import '../data/list_moves.dart';
import '../data/models.dart';
import '../data/tasks_data.dart';
import 'questions.dart';

/// Asks for a name and makes a list. Returns its id, or null when the person goes
/// back.
Future<String?> askForNewList(BuildContext context, TasksData data) async {
  final title = await askText(context, title: 'New list', text: '', action: 'Make it');
  if (title == null || title.isEmpty) return null;
  return data.addList(title);
}

/// The button with what can be done to a whole list.
class ListMenuButton extends StatelessWidget {
  const ListMenuButton({super.key, required this.data, required this.list});

  final TasksData data;
  final TaskList list;

  Future<void> _rename(BuildContext context) async {
    final title = await askText(context, title: 'Rename list', text: list.title, action: 'Rename');
    if (title == null || title.isEmpty || title == list.title) return;
    data.renameList(list, title);
  }

  Future<void> _delete(BuildContext context) async {
    final count = data.countAll(list.id);
    final isSure = await askYesOrNo(
      context,
      question:
          'Delete "${list.title}" and its ${_countTasks(count)}$_andOlder? '
          "This can't be undone.",
      yes: 'Delete',
      no: 'Keep it',
    );
    if (isSure) data.deleteList(list);
  }

  Future<void> _clear(BuildContext context) async {
    final count = data.completedTasks(list.id).length;
    final isSure = await askYesOrNo(
      context,
      question: 'Delete ${_countTasks(count, 'completed ')}$_andOlder from "${list.title}"?',
      yes: 'Delete',
      no: 'Keep them',
    );
    if (isSure) data.clearCompleted(list);
  }

  String _countTasks(int count, [String kind = '']) => '$count ${kind}task${count == 1 ? '' : 's'}';

  /// The app has finished tasks from longer ago only after "Load older".
  String get _andOlder =>
      data.hasOlder(list.id) ? ', and any completed more than 90 days ago,' : '';

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      MenuItemButton(
        leadingIcon: const Icon(Icons.edit_outlined),
        onPressed: () => _rename(context),
        child: const Text('Rename list'),
      ),
      _buildMove(Icons.arrow_back, 'Move list earlier', ListMoves(data).earlier(list)),
      _buildMove(Icons.arrow_forward, 'Move list later', ListMoves(data).later(list)),
      MenuItemButton(
        leadingIcon: const Icon(Icons.delete_outline),
        // Home refuses it for the list that new tasks go to.
        onPressed: list.isDefault ? null : () => _delete(context),
        child: Text(list.isDefault ? "The default list can't be deleted" : 'Delete list'),
      ),
      MenuItemButton(
        leadingIcon: const Icon(Icons.done_all),
        onPressed: () => _clear(context),
        child: const Text('Delete all completed'),
      ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: '${list.title} menu',
      icon: const Icon(Icons.more_vert),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );

  /// Does what dragging does, for people who use a keyboard or a screen reader. It is
  /// grey when there is no such place.
  Widget _buildMove(IconData icon, String words, ListPlace? place) => MenuItemButton(
    leadingIcon: Icon(icon),
    onPressed: place == null ? null : () => data.moveList(list, place),
    child: Text(words),
  );
}
