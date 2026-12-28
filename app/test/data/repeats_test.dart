import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/days.dart';
import 'package:kevintasks/data/demo_repeats.dart';
import 'package:kevintasks/data/repeat_rule.dart';

/// Rule, repeat_start, current date, today and next date. The server's tests have
/// the same ones.
const _examples = [
  ('FREQ=DAILY', '2027-01-04', '2027-01-04', '2027-01-04', '2027-01-05'),
  ('FREQ=DAILY', '2027-01-04', '2027-01-04', '2027-01-06', '2027-01-06'),
  ('FREQ=DAILY;INTERVAL=3', '2027-01-04', '2027-01-04', '2027-01-08', '2027-01-10'),
  ('FREQ=WEEKLY;BYDAY=MO,TH', '2027-01-04', '2027-01-04', '2027-01-04', '2027-01-07'),
  ('FREQ=WEEKLY;INTERVAL=2;BYDAY=FR', '2027-01-08', '2027-01-08', '2027-01-06', '2027-01-22'),
  ('FREQ=MONTHLY;BYMONTHDAY=31', '2027-01-31', '2027-01-31', '2027-01-31', '2027-03-31'),
  ('FREQ=MONTHLY;BYMONTHDAY=-1', '2027-01-31', '2027-01-31', '2027-01-31', '2027-02-28'),
  ('FREQ=MONTHLY;BYDAY=-1FR', '2027-01-29', '2027-01-29', '2027-01-29', '2027-02-26'),
  ('FREQ=YEARLY', '2028-02-29', '2028-02-29', '2028-02-29', '2032-02-29'),
  ('FREQ=DAILY;COUNT=2', '2027-01-04', '2027-01-05', '2027-01-05', null),
  ('FREQ=DAILY;UNTIL=20270105', '2027-01-04', '2027-01-05', '2027-01-05', null),
];

void main() {
  for (final (text, start, current, today, expected) in _examples) {
    final rule = RepeatRule.read(text)!;

    test('$text on $current, when it is $today', () {
      final next = nextDate(rule, readDay(start), readDay(current), readDay(today));

      expect(next, expected == null ? null : readDay(expected));
      expect(rule.write(), text);
    });
  }

  test('a rule that the picker does not know stays as it is', () {
    for (final text in ['FREQ=HOURLY', 'FREQ=DAILY;BYHOUR=5', 'FREQ=WEEKLY;WKST=SU', 'words']) {
      expect(RepeatRule.read(text), isNull, reason: text);
    }
  });

  test('a rule for day 31 of one month a year leaves the day out', () {
    const rule = RepeatRule(unit: RepeatUnit.month, interval: 12, monthDay: 31);
    expect(rule.write(), 'FREQ=MONTHLY;INTERVAL=12');
  });

  test('a rule moves along to the new day', () {
    final monday = readDay('2027-01-04'), tuesday = readDay('2027-01-12');
    String move(String text) => RepeatRule.read(text)!.movedWith(monday, tuesday).write();

    expect(move('FREQ=WEEKLY;BYDAY=MO,TH'), 'FREQ=WEEKLY;BYDAY=TU,TH');
    expect(move('FREQ=MONTHLY;BYDAY=1MO'), 'FREQ=MONTHLY;BYDAY=2TU');

    final firstMonday = RepeatRule.read('FREQ=MONTHLY;BYDAY=1MO')!;
    final moved = firstMonday.movedWith(monday, readDay('2027-01-29'));
    expect(moved.write(), 'FREQ=MONTHLY;BYDAY=-1FR');
  });
}
