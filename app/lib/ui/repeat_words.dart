// Repeat rules in words.
import '../data/repeat_rule.dart';
import 'day_words.dart';

const _weekWords = {1: 'first', 2: 'second', 3: 'third', 4: 'fourth', 5: 'fifth', last: 'last'};

/// Like "Every week on Monday, until 31 January 2027". [start] is the task's
/// date.
String repeatWords(String rrule, DateTime start) {
  final rule = RepeatRule.read(rrule);
  if (rule == null) return "Repeats by a rule that this version can't show";
  final until = rule.until;
  final count = rule.count;
  var end = '';
  if (until != null) end = ', until ${until.day} ${monthName(until)} ${until.year}';
  if (count != null) end = count == 1 ? ', once' : ', $count times';
  return '${_every(rule)}${_on(rule, start)}$end';
}

String _every(RepeatRule rule) {
  final isEveryWorkday = rule.weekdays.length == 5 && workdays.containsAll(rule.weekdays);
  if (isEveryWorkday && rule.interval == 1) return 'Every weekday';
  if (rule.interval == 1) return 'Every ${rule.unit.name}';
  return 'Every ${rule.interval} ${rule.unit.name}s';
}

String _on(RepeatRule rule, DateTime start) {
  switch (rule.unit) {
    case RepeatUnit.day:
      return '';
    case RepeatUnit.week:
      if (_every(rule) == 'Every weekday') return '';
      final weekdays = rule.weekdays.isEmpty ? [start.weekday] : rule.weekdays.toList();
      weekdays.sort();
      return ' on ${_join([for (final weekday in weekdays) weekdayName(weekday)])}';
    case RepeatUnit.month:
      return ' on ${monthDayWords(rule, start)}';
    case RepeatUnit.year:
      return ' on ${start.day} ${monthName(start)}';
  }
}

/// The day of a monthly rule, like "day 14" or "the second Tuesday".
String monthDayWords(RepeatRule rule, DateTime start) {
  if (rule.weekOfMonth != null) {
    return 'the ${_weekWords[rule.weekOfMonth]} ${weekdayName(rule.weekdays.single)}';
  }
  final monthDay = rule.monthDay ?? start.day;
  return monthDay == last ? 'the last day' : 'day $monthDay';
}

/// Like "Monday, Wednesday and Friday".
String _join(List<String> words) {
  if (words.length == 1) return words.single;
  return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
}
