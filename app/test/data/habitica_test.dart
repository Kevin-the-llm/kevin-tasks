// Which repeating tasks are Dailies. The cases are those of the server's
// tests/test_habitica_rules.py.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/habitica.dart';
import 'package:kevintasks/data/models.dart';

Task _makeTask(String? rrule, String date) => Task.fromJson({
  'id': 'a',
  'list_id': 'b',
  'parent_id': null,
  'position': 1,
  'title': 'Milk',
  'notes': '',
  'links': const <Object>[],
  'date': writeDay(DateTime.parse('${date}T00:00:00Z')),
  'time': null,
  'deadline': null,
  'rrule': rrule,
  'difficulty': 'easy',
  'starred_at': null,
  'completed_at': null,
  'revision': 1,
});

void main() {
  for (final (rrule, date) in [
    ('FREQ=DAILY;INTERVAL=3', '2027-01-04'),
    ('FREQ=WEEKLY;BYDAY=MO,TH', '2027-01-04'),
    ('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO', '2027-01-04'),
    ('FREQ=MONTHLY;BYMONTHDAY=31', '2027-01-31'),
    ('FREQ=MONTHLY;BYDAY=2TU', '2027-01-12'),
    ('FREQ=YEARLY', '2027-01-04'),
  ]) {
    test('$rrule is a Daily', () => expect(isDaily(_makeTask(rrule, date)), isTrue));
  }

  for (final (rrule, date) in [
    (null, '2027-01-04'),
    ('FREQ=DAILY;COUNT=5', '2027-01-04'),
    ('FREQ=DAILY;UNTIL=20270201', '2027-01-04'),
    ('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH', '2027-01-04'),
    ('FREQ=MONTHLY;BYMONTHDAY=-1', '2027-01-31'),
    ('FREQ=MONTHLY;BYDAY=-1FR', '2027-01-29'),
    ('FREQ=YEARLY', '2028-02-29'),
  ]) {
    test('$rrule on $date is a To Do', () => expect(isDaily(_makeTask(rrule, date)), isFalse));
  }
}
