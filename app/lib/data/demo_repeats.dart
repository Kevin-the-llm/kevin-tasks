// The next date of a repeating task, where the app can't wait for the server: in the
// demo, and for a task that starts to repeat after an import. It knows only the rules
// that the picker makes.
import 'days.dart';
import 'repeat_rule.dart';

/// No rule has a longer gap: 29 February can be 8 years away, and a rule can take
/// every 999th year.
const _mostEmptyPeriods = 50;

/// The date after [currentDate] by [rule], which counts from [repeatStart]. It is
/// never before [today]. Null after the last one.
DateTime? nextDate(RepeatRule rule, DateTime repeatStart, DateTime currentDate, DateTime today) {
  final yesterday = addDays(today, -1);
  final earliest = currentDate.isAfter(yesterday) ? currentDate : yesterday;
  final until = rule.until, most = rule.count;
  var count = 0;
  var emptyPeriods = 0;
  for (var period = 0; emptyPeriods < _mostEmptyPeriods; period++) {
    emptyPeriods++;
    for (final day in _daysOfPeriod(rule, repeatStart, period)) {
      if (day.isBefore(repeatStart)) continue;
      emptyPeriods = 0;
      count++;
      final isOver = (most != null && count > most) || (until != null && day.isAfter(until));
      if (isOver) return null;
      if (day.isAfter(earliest)) return day;
    }
  }
  return null;
}

/// The first day of the day, week, month or year that a rule gets to after
/// [period] steps.
DateTime _firstDayOfPeriod(RepeatRule rule, DateTime firstDay, int period) {
  final steps = period * rule.interval;
  return switch (rule.unit) {
    RepeatUnit.day => addDays(firstDay, steps),
    RepeatUnit.week => addDays(mondayOf(firstDay), steps * DateTime.daysPerWeek),
    RepeatUnit.month => addMonths(firstDay, steps),
    RepeatUnit.year => DateTime.utc(firstDay.year + steps),
  };
}

/// The days that the rule takes in that period, the earliest first.
List<DateTime> _daysOfPeriod(RepeatRule rule, DateTime firstDay, int period) {
  final periodStart = _firstDayOfPeriod(rule, firstDay, period);
  switch (rule.unit) {
    case RepeatUnit.day:
      return [periodStart];
    case RepeatUnit.week:
      final weekdays = rule.weekdays.isEmpty ? {firstDay.weekday} : rule.weekdays;
      final days = <DateTime>[];
      for (var index = 0; index < DateTime.daysPerWeek; index++) {
        final day = addDays(periodStart, index);
        if (weekdays.contains(day.weekday)) days.add(day);
      }
      return days;
    case RepeatUnit.month:
      return _dayOfMonth(rule, firstDay, periodStart);
    case RepeatUnit.year:
      final day = DateTime.utc(periodStart.year, firstDay.month, firstDay.day);
      // 29 February is only in leap years.
      return day.day == firstDay.day ? [day] : [];
  }
}

/// The one day that a monthly rule takes, or none in a month without it.
List<DateTime> _dayOfMonth(RepeatRule rule, DateTime firstDay, DateTime month) {
  final lastDay = addDays(addMonths(month, 1), -1);
  final weekOfMonth = rule.weekOfMonth;
  if (weekOfMonth == null) {
    final monthDay = rule.monthDay ?? firstDay.day;
    if (monthDay == last) return [lastDay];
    return monthDay > lastDay.day ? [] : [addDays(month, monthDay - 1)];
  }
  final weekday = rule.weekdays.single;
  if (weekOfMonth == last) {
    return [addDays(lastDay, -((lastDay.weekday - weekday) % DateTime.daysPerWeek))];
  }
  final firstOfWeekday = addDays(month, (weekday - month.weekday) % DateTime.daysPerWeek);
  final day = addDays(firstOfWeekday, (weekOfMonth - 1) * DateTime.daysPerWeek);
  return day.month == month.month ? [day] : [];
}
