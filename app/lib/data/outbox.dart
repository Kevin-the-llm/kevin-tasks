// The changes that home doesn't have yet, in the order they were made. They are
// drawn over what home last said, so taking one away is all that an undo needs.
import 'pending_change.dart';
import 'task_book.dart';
import 'tasks_api.dart';

class Outbox {
  Outbox(this.api);

  final TasksApi api;

  final List<PendingChange> _changes = [];

  /// The changes that home still has to get.
  Iterable<PendingChange> get waiting => _changes.where((change) => !change.isDone);

  /// The changes to draw, also those that home has but the app hasn't seen yet.
  Iterable<PendingChange> get changes => _changes;

  void add(PendingChange change) => _changes.add(change);

  /// Takes a change back that never went out. Returns whether that worked.
  bool takeBack(PendingChange change) => !change.wasSent && _changes.remove(change);

  /// True when a later change opens again what [change] finished.
  bool isUndone(PendingChange change) => _changes.any((later) => later.undoes(change));

  /// Draws every change in [book], in their order.
  void drawIn(TaskBook book) {
    for (final change in _changes) {
      try {
        change.drawIn(book);
      } on TasksRefused {
        // Home will refuse it too, or it is about something that is gone.
      }
    }
  }

  /// Sends what is waiting, one at a time. Returns why home will never take some
  /// of it. Throws NotHome when the rest has to wait.
  Future<List<TasksRefused>> send() async {
    final refusals = <TasksRefused>[];
    for (final change in waiting.toList()) {
      // It went away with a change that it needs.
      if (!_changes.contains(change)) continue;
      change.wasSent = true;
      try {
        await change.sendTo(api);
        change.isDone = true;
        _aimUndo(change);
      } on TasksRefused catch (refusal) {
        if (refusal.isTemporary) throw const NotHome();
        _drop(change);
        refusals.add(refusal);
      }
    }
    return refusals;
  }

  /// Lets an undo that was made before home answered open what [sent] finished.
  void _aimUndo(PendingChange sent) {
    for (final change in _changes) {
      if (change.undoes(sent)) change.targetId = sent.finishedId;
    }
  }

  /// Takes a change away, and those that can't work without it.
  void _drop(PendingChange dropped) {
    _changes.remove(dropped);
    final needing = [
      for (final change in _changes)
        if (change.needs(dropped)) change,
    ];
    needing.forEach(_drop);
  }

  /// Takes away what home has, once the app has seen it come back.
  void forgetDone() => _changes.removeWhere((change) => change.isDone);
}
