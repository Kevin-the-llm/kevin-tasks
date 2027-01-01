// Days and clock times.
//
// A DateTime in UTC stands for what a clock on the wall shows, so 14:00 is
// 14:00 whatever zone the device is in. A day is its 00:00. Adding a day never
// runs into a clock change that way.

DateTime dayOf(DateTime clockTime) => DateTime.utc(clockTime.year, clockTime.month, clockTime.day);

/// The day [count] days after [day], or before it when negative.
DateTime addDays(DateTime day, int count) => DateTime.utc(day.year, day.month, day.day + count);

/// The first day of the month [count] months after [day]'s month.
DateTime addMonths(DateTime day, int count) => DateTime.utc(day.year, day.month + count);

/// The Monday of [day]'s week.
DateTime mondayOf(DateTime day) => addDays(day, DateTime.monday - day.weekday);

/// A day as the API writes it, like 2026-12-25.
String writeDay(DateTime day) => day.toIso8601String().substring(0, 10);

/// Reads a day of the API.
DateTime readDay(String text) => DateTime.parse('${text}T00:00Z');

/// A moment as the API writes it, like 2026-12-25T13:00:00Z.
String writeMoment(DateTime moment) => '${moment.toUtc().toIso8601String().substring(0, 19)}Z';

/// The clock time of a moment where the device is, as a UTC date.
DateTime clockTimeOf(DateTime moment) {
  final local = moment.toLocal();
  return DateTime.utc(local.year, local.month, local.day, local.hour, local.minute, local.second);
}

/// The clock time on [day], like 18:00, as a UTC date. It is no moment yet: that
/// depends on where the person is.
DateTime atClockTime(DateTime day, String time) {
  final [hour, minute] = time.split(':');
  return day.add(Duration(hours: int.parse(hour), minutes: int.parse(minute)));
}

/// Like 2027-01-04T18:00:00.
String writeClockTime(DateTime clockTime) => clockTime.toIso8601String().substring(0, 19);
