import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/models.dart';
import 'package:kevintasks/data/task_order.dart';

Task _task(
  String id, {
  String? title,
  int position = 0,
  String? date,
  String? time,
  String? deadline,
  int? starMinute,
}) => Task.fromJson({
  ...Task(id: id, listId: 'list', position: position, title: title ?? id).toJson(),
  'date': date,
  'time': time,
  'deadline': deadline,
  'starred_at': starMinute == null ? null : '2027-01-04T12:$starMinute:00Z',
});

void _expectOrder(ListSort sort, List<Task> tasks, List<String> ids) {
  expect([for (final task in sortTasks(tasks, sort)) task.id], ids);
  expect([for (final task in sortTasks(tasks.reversed, sort)) task.id], ids);
}

void main() {
  test('the own order goes by position', () {
    _expectOrder(
      ListSort.mine,
      [
        _task('second', position: 20),
        _task('first', position: 10),
        _task('third', position: 30, starMinute: 10),
      ],
      ['first', 'second', 'third'],
    );
  });

  test('by date: a time comes before none on the same day, and no date is last', () {
    _expectOrder(
      ListSort.date,
      [
        _task('no date', position: 1),
        _task('today', position: 2, date: '2027-01-04'),
        _task('today late', position: 3, date: '2027-01-04', time: '18:00'),
        _task('today early', position: 4, date: '2027-01-04', time: '09:00'),
        _task('yesterday', position: 5, date: '2027-01-03'),
        _task('also today', position: 6, date: '2027-01-04'),
      ],
      ['yesterday', 'today early', 'today late', 'today', 'also today', 'no date'],
    );
  });

  test('by deadline: none is last', () {
    _expectOrder(
      ListSort.deadline,
      [
        _task('none', position: 1, date: '2027-01-01'),
        _task('later', position: 2, deadline: '2027-02-01'),
        _task('soon', position: 3, deadline: '2027-01-05'),
        _task('also soon', position: 4, deadline: '2027-01-05'),
      ],
      ['soon', 'also soon', 'later', 'none'],
    );
  });

  test('by star: the newest star first, then the rest', () {
    _expectOrder(
      ListSort.starred,
      [
        _task('plain', position: 1),
        _task('old star', position: 2, starMinute: 10),
        _task('new star', position: 3, starMinute: 20),
        _task('also plain', position: 4),
      ],
      ['new star', 'old star', 'plain', 'also plain'],
    );
  });

  test('by title: capitals make no difference', () {
    _expectOrder(
      ListSort.title,
      [
        _task('1', title: 'banana', position: 1),
        _task('2', title: 'Cherry', position: 2),
        _task('3', title: 'Apple', position: 3),
        _task('4', title: 'apple', position: 4),
      ],
      ['3', '4', '1', '2'],
    );
  });
}
