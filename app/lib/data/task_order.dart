// The orders that a list can be in. Tasks that are equal in one keep the order of
// the person.
import 'models.dart';
import 'task_book.dart';

/// Sorts tasks that have no parent. Subtasks always keep the order of the person.
List<Task> sortTasks(Iterable<Task> tasks, ListSort sort) => tasks.toList()
  ..sort(switch (sort) {
    ListSort.mine => comparePositions,
    ListSort.date => _compareDates,
    ListSort.deadline => _compareDeadlines,
    ListSort.starred => _compareStars,
    ListSort.title => _compareTitles,
  });

/// The earliest first. On one day, those without a time come last.
int _compareDates(Task one, Task other) {
  var result = _compareOptional(one.date, other.date);
  if (result == 0) result = _compareOptional(one.time, other.time);
  return result != 0 ? result : comparePositions(one, other);
}

int _compareDeadlines(Task one, Task other) {
  final byDeadline = _compareOptional(one.deadline, other.deadline);
  return byDeadline != 0 ? byDeadline : comparePositions(one, other);
}

/// The newest star first, then those without one.
int _compareStars(Task one, Task other) {
  if (one.isStarred && other.isStarred) {
    final byStar = other.starredAt!.compareTo(one.starredAt!);
    return byStar != 0 ? byStar : comparePositions(one, other);
  }
  if (one.isStarred != other.isStarred) return one.isStarred ? -1 : 1;
  return comparePositions(one, other);
}

int _compareTitles(Task one, Task other) {
  final byTitle = one.title.trim().toLowerCase().compareTo(other.title.trim().toLowerCase());
  return byTitle != 0 ? byTitle : comparePositions(one, other);
}

/// What is missing comes last.
int _compareOptional<T extends Comparable<T>>(T? one, T? other) {
  if (one == null && other == null) return 0;
  if (one == null) return 1;
  if (other == null) return -1;
  return one.compareTo(other);
}
