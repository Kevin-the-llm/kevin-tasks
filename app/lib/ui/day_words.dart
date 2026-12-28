// Days and times in words.
import 'package:material_ui/material_ui.dart';

import '../data/days.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The name of a weekday from 1 for Monday to 7 for Sunday.
String weekdayName(int weekday) => _weekdayNames[weekday - 1];

/// Like "January".
String monthName(DateTime day) => _monthNames[day.month - 1];

/// Like "Monday 4 January".
String fullDay(DateTime day) => '${weekdayName(day.weekday)} ${day.day} ${monthName(day)}';

/// Like "8 Jan", with the year when it is not the one of [today].
String shortDate(DateTime day, DateTime today) {
  final year = day.year == today.year ? '' : ' ${day.year}';
  return '${day.day} ${monthName(day).substring(0, 3)}$year';
}

/// Like "Sat 9 Jan".
String shortDay(DateTime day, DateTime today) =>
    '${weekdayName(day.weekday).substring(0, 3)} ${shortDate(day, today)}';

/// Like "Today" or "Sat 9 Jan".
String nearDay(DateTime day, DateTime today) {
  if (day == addDays(today, -1)) return 'Yesterday';
  if (day == today) return 'Today';
  if (day == addDays(today, 1)) return 'Tomorrow';
  return shortDay(day, today);
}

/// Writes a time of the API, like 18:00, the way the device does: "6:00 pm" or
/// "18:00".
String clockWords(BuildContext context, String time) {
  if (MediaQuery.alwaysUse24HourFormatOf(context)) return time;
  final [hours, minutes] = time.split(':');
  final hour = int.parse(hours);
  final half = hour < 12 ? 'am' : 'pm';
  return '${hour % 12 == 0 ? 12 : hour % 12}:$minutes $half';
}
