"""Turns a repeat rule into the schedule of a Daily, and back.

Both sides count some rules differently. Those have no Daily.
"""

import dataclasses

from ..repeats import ONE_DAY, next_date, read_rule

# In the order of date.weekday(): our name, and the one of Habitica.
WEEKDAY_CODES = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")
HABITICA_WEEKDAYS = ("m", "t", "w", "th", "f", "s", "su")

# Our rules take no more.
LONGEST_INTERVAL = 999
MONTHS_PER_YEAR = 12
SHORTEST_MONTH = 28


@dataclasses.dataclass(frozen=True)
class Schedule:
    """On which dates something repeats, written the same way for the same dates.

    phase says which ones of an interval count, like the odd weeks."""

    rule: str
    phase: str


def daily_from_rule(rule, repeat_start):
    """Returns the fields of the Daily for a rule, or None when it has to be a To Do.

    The start date is not one of them."""
    parts = read_rule(rule)
    if "COUNT" in parts or "UNTIL" in parts:
        return None
    interval = int(parts.get("INTERVAL", "1"))
    if parts["FREQ"] == "DAILY":
        return _make_daily("daily", interval)
    if parts["FREQ"] == "WEEKLY":
        return _make_weekly_daily(parts, interval, repeat_start)
    if parts["FREQ"] == "MONTHLY":
        return _make_monthly_daily(parts, interval, repeat_start)
    if _is_leap_day(repeat_start):
        return None
    return _make_daily("yearly", interval)


def _make_daily(frequency, interval, weekday_codes=WEEKDAY_CODES, days=(), weeks=()):
    """Returns the fields of a Daily. Habitica takes a weekday that is left out as on,
    so all seven are there."""
    repeat = {}
    for code, habitica_weekday in zip(WEEKDAY_CODES, HABITICA_WEEKDAYS):
        repeat[habitica_weekday] = code in weekday_codes
    return {
        "frequency": frequency,
        "everyX": interval,
        "repeat": repeat,
        "daysOfMonth": list(days),
        "weeksOfMonth": list(weeks),
    }


def _make_weekly_daily(parts, interval, repeat_start):
    """Returns the Daily for some weekdays, or None."""
    weekday_codes = parts.get("BYDAY", WEEKDAY_CODES[repeat_start.weekday()]).split(",")
    if interval > 1 and len(weekday_codes) > 1:
        return None
    return _make_daily("weekly", interval, weekday_codes)


def _make_monthly_daily(parts, interval, repeat_start):
    """Returns the Daily for a day of the month, or for one like the second Tuesday,
    or None."""
    if "BYDAY" in parts:
        week_of_month, weekday_code = parts["BYDAY"][:-2], parts["BYDAY"][-2:]
        if week_of_month not in ("1", "2", "3", "4"):
            return None
        # Habitica counts the weeks from 0.
        return _make_daily("monthly", interval, [weekday_code], weeks=[int(week_of_month) - 1])
    day_of_month = int(parts.get("BYMONTHDAY", repeat_start.day))
    if day_of_month < 1:
        return None
    return _make_daily("monthly", interval, days=[day_of_month])


def rule_from_daily(daily, start_date):
    """Returns the rule and the day that it counts from, or None when no rule of ours
    has the same dates. start_date is the Daily's, where the person is."""
    interval = daily["everyX"]
    if not isinstance(interval, int) or not 1 <= interval <= LONGEST_INTERVAL:
        return None
    if daily["frequency"] == "daily":
        return _write_rule("DAILY", interval), start_date
    if daily["frequency"] == "weekly":
        return _read_weekly_daily(daily, interval, start_date)
    if daily["frequency"] == "monthly":
        return _read_monthly_daily(daily, interval, start_date)
    if daily["frequency"] != "yearly" or _is_leap_day(start_date):
        return None
    return _write_rule("YEARLY", interval), start_date


def explain_no_rule(daily):
    """Returns why no rule fits a Daily, in words for the person."""
    if daily["everyX"] == 0 or (daily["frequency"] == "weekly" and not _read_weekdays(daily)):
        return "It never comes back in Habitica."
    if daily["frequency"] == "monthly":
        return "It repeats on several days of the month, which isn't possible here."
    if daily["frequency"] == "weekly" and daily["everyX"] > 1:
        return "It repeats on several weekdays but not every week, which isn't possible here."
    return "It repeats in a way that isn't possible here."


def _read_weekly_daily(daily, interval, start_date):
    """Returns the rule for some weekdays and its first date, or None."""
    weekday_codes = _read_weekdays(daily)
    if not weekday_codes or (interval > 1 and len(weekday_codes) > 1):
        return None
    first_date = start_date
    while WEEKDAY_CODES[first_date.weekday()] not in weekday_codes:
        first_date += ONE_DAY
    return _write_rule("WEEKLY", interval, BYDAY=",".join(weekday_codes)), first_date


def _read_monthly_daily(daily, interval, start_date):
    """Returns the rule for a day of the month or one weekday of it, or None."""
    weeks = daily.get("weeksOfMonth") or []
    days = daily.get("daysOfMonth") or []
    if weeks:
        weekday_codes = _read_weekdays(daily)
        if len(weeks) != 1 or len(weekday_codes) != 1 or weeks[0] > 3:
            return None
        return _write_rule("MONTHLY", interval, BYDAY=f"{weeks[0] + 1}{weekday_codes[0]}"), start_date
    if len(days) != 1:
        return None
    # Once a year, in a month that may never have this day.
    if days[0] > SHORTEST_MONTH and interval % MONTHS_PER_YEAR == 0:
        return None
    return _write_rule("MONTHLY", interval, BYMONTHDAY=days[0]), start_date


def _read_weekdays(daily):
    """Returns the codes of the weekdays that are on. One that is left out is on."""
    repeat = daily.get("repeat") or {}
    weekday_codes = []
    for code, habitica_weekday in zip(WEEKDAY_CODES, HABITICA_WEEKDAYS):
        if repeat.get(habitica_weekday, True):
            weekday_codes.append(code)
    return weekday_codes


def _write_rule(frequency, interval, **parts):
    """Returns a rule as the app writes it."""
    rule = f"FREQ={frequency}"
    if interval > 1:
        rule += f";INTERVAL={interval}"
    for name, value in parts.items():
        rule += f";{name}={value}"
    return rule


def schedule_of_rule(rule, repeat_start):
    """Returns the Schedule of a repeating task, or None when it can't be a Daily."""
    daily = daily_from_rule(rule, repeat_start)
    if daily is None:
        return None
    return schedule_of_daily(daily, first_date_from(rule, repeat_start, repeat_start))


def schedule_of_daily(daily, start_date):
    """Returns the Schedule of a Daily, or None when no rule of ours fits."""
    found = rule_from_daily(daily, start_date)
    if found is None:
        return None
    rule, first_date = found
    return Schedule(rule, _name_phase(daily["frequency"], daily["everyX"], first_date))


def _name_phase(frequency, interval, first_date):
    """Returns which days, weeks, months or years of an interval count."""
    if frequency == "daily":
        return str(first_date.toordinal() % interval)
    if frequency == "weekly":
        # With an interval there is one weekday only, so whole weeks lie in between.
        return "0" if interval == 1 else str(first_date.toordinal() // 7 % interval)
    if frequency == "monthly":
        return str((first_date.year * MONTHS_PER_YEAR + first_date.month) % interval)
    return f"{first_date.year % interval} {first_date.month}-{first_date.day}"


def _is_leap_day(date):
    """Returns whether a date is 29 February."""
    return (date.month, date.day) == (2, 29)


def first_date_from(rule, repeat_start, earliest):
    """Returns the first date by a rule that is not before earliest."""
    return next_date(rule, repeat_start, earliest - ONE_DAY, earliest)
