// Where a list can go among the others. Null means that it can't, or that it is
// there already.
import 'models.dart';
import 'tasks_data.dart';

/// The place right after another list, or the first one without [previousId].
typedef ListPlace = ({String? previousId});

class ListMoves {
  const ListMoves(this.data);

  final TasksData data;

  int _indexOf(String listId) => data.lists.indexWhere((list) => list.id == listId);

  ListPlace? earlier(TaskList list) {
    final index = _indexOf(list.id);
    return index < 1 ? null : beside(list, data.lists[index - 1], isAfter: false);
  }

  ListPlace? later(TaskList list) {
    final index = _indexOf(list.id);
    if (index < 0 || index == data.lists.length - 1) return null;
    return beside(list, data.lists[index + 1], isAfter: true);
  }

  /// The place for [list] right before or after [target].
  ListPlace? beside(TaskList list, TaskList target, {required bool isAfter}) {
    // Another device can have deleted either one while it was held.
    final index = _indexOf(list.id);
    final targetIndex = _indexOf(target.id);
    if (index < 0 || targetIndex < 0 || index == targetIndex) return null;
    final newNeighbourIndex = isAfter ? targetIndex + 1 : targetIndex - 1;
    if (newNeighbourIndex == index) return null;
    if (isAfter) return (previousId: target.id);
    return (previousId: targetIndex == 0 ? null : data.lists[targetIndex - 1].id);
  }
}
