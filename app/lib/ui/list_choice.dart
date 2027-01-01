// The ways to choose what the screen shows: tabs on a phone, and names at the
// side of a wide window.
import 'package:material_ui/material_ui.dart';

import '../data/tasks_data.dart';
import 'list_drag.dart';
import 'look.dart';
import 'widgets.dart';

/// What the screen shows: the tasks with a star, every list, one of them, or the
/// Habits at Habitica.
@immutable
class Shown {
  const Shown.starred() : isStarred = true, isHabits = false, listId = null;
  const Shown.habits() : isStarred = false, isHabits = true, listId = null;
  const Shown.allLists() : isStarred = false, isHabits = false, listId = null;
  const Shown.list(String this.listId) : isStarred = false, isHabits = false;

  final bool isStarred;
  final bool isHabits;
  final String? listId;

  @override
  bool operator ==(Object other) =>
      other is Shown &&
      other.isStarred == isStarred &&
      other.isHabits == isHabits &&
      other.listId == listId;

  @override
  int get hashCode => Object.hash(isStarred, isHabits, listId);
}

/// The lists beside each other, with the starred tasks first.
class ListTabs extends StatelessWidget {
  const ListTabs({
    super.key,
    required this.data,
    required this.shown,
    required this.onShow,
    required this.onNewList,
  });

  final TasksData data;
  final Shown shown;
  final ValueChanged<Shown> onShow;
  final VoidCallback onNewList;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          _Tab(
            isShown: shown.isStarred,
            onTap: () => onShow(const Shown.starred()),
            child: const Icon(Icons.star_border, size: 20, semanticLabel: 'Starred'),
          ),
          if (data.habitica.isConnected)
            _Tab(
              isShown: shown.isHabits,
              onTap: () => onShow(const Shown.habits()),
              child: const Text('Habits'),
            ),
          for (final list in data.lists)
            DraggableList(
              key: ValueKey(list.id),
              data: data,
              list: list,
              axis: Axis.horizontal,
              child: _Tab(
                isShown: shown.listId == list.id,
                onTap: () => onShow(Shown.list(list.id)),
                child: Text(list.title),
              ),
            ),
          IconButton(
            tooltip: 'New list',
            icon: Icon(Icons.add, size: 20, color: context.palette.soft),
            onPressed: onNewList,
          ),
        ],
      ),
    ),
  );
}

class _Tab extends StatefulWidget {
  const _Tab({required this.isShown, required this.onTap, required this.child});

  final bool isShown;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  @override
  void initState() {
    super.initState();
    if (widget.isShown) _scrollIntoView();
  }

  @override
  void didUpdateWidget(_Tab old) {
    super.didUpdateWidget(old);
    if (widget.isShown && !old.isShown) _scrollIntoView();
  }

  /// A new list comes last, where its tab can be off the screen.
  void _scrollIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colour = widget.isShown ? palette.accent : palette.soft;
    return Semantics(
      selected: widget.isShown,
      button: true,
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(width: 3, color: widget.isShown ? colour : Colors.transparent),
            ),
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: colour),
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colour),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The same choices under each other, with how many open tasks each has.
class SideLists extends StatelessWidget {
  const SideLists({
    super.key,
    required this.data,
    required this.shown,
    required this.onShow,
    required this.onNewList,
  });

  final TasksData data;
  final Shown shown;
  final ValueChanged<Shown> onShow;
  final VoidCallback onNewList;

  @override
  Widget build(BuildContext context) {
    final lists = data.lists;
    var openCount = 0;
    for (final list in lists) {
      openCount += data.countOpen(list.id);
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 14, bottom: 16),
          child: Heading('Kevin Tasks', size: 24),
        ),
        _buildRow(Icons.star_border, 'Starred', data.starredTasks.length, const Shown.starred()),
        if (data.habitica.isConnected) _buildRow(Icons.bolt, 'Habits', null, const Shown.habits()),
        _buildRow(Icons.list, 'All lists', openCount, const Shown.allLists()),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 4),
          child: Text(
            'Lists',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: context.palette.soft,
            ),
          ),
        ),
        for (final list in lists)
          DraggableList(
            key: ValueKey(list.id),
            data: data,
            list: list,
            axis: Axis.vertical,
            child: _buildRow(Icons.list, list.title, data.countOpen(list.id), Shown.list(list.id)),
          ),
        PlainButton(icon: Icons.add, label: 'New list', onPressed: onNewList),
      ],
    );
  }

  Widget _buildRow(IconData icon, String words, int? count, Shown target) => _SideRow(
    icon: icon,
    words: words,
    count: count,
    isShown: target == shown,
    onTap: () => onShow(target),
  );
}

class _SideRow extends StatelessWidget {
  const _SideRow({
    required this.icon,
    required this.words,
    required this.count,
    required this.isShown,
    required this.onTap,
  });

  final IconData icon;
  final String words;

  /// Null for what has no open tasks.
  final int? count;
  final bool isShown;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final count = this.count;
    final ink = isShown ? palette.tintInk : palette.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isShown ? palette.tint : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          selected: isShown,
          selectedColor: ink,
          textColor: ink,
          iconColor: ink,
          minTileHeight: 46,
          horizontalTitleGap: 12,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: Icon(icon, size: 20),
          title: Text(
            words,
            style: TextStyle(fontSize: 16, fontWeight: isShown ? FontWeight.w800 : FontWeight.w600),
          ),
          trailing: count == null
              ? null
              : Text('$count', style: TextStyle(fontSize: 14, color: isShown ? ink : palette.soft)),
          onTap: onTap,
        ),
      ),
    );
  }
}
