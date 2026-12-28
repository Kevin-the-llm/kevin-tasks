"""Repeating tasks: which date comes next.

A rule is the RRULE of RFC 5545, like FREQ=WEEKLY;BYDAY=MO. UNTIL is a day that
counts itself.
"""

import datetime

from dateutil.rrule import rrulestr

RULE_DAY_FORMAT = "%Y%m%d"
ONE_DAY = datetime.timedelta(days=1)


def read_rule(rule):
    """Returns the parts of a rule by name. Raises ValueError for other text."""
    parts = {}
    for text in rule.split(";"):
        name, equals, value = text.partition("=")
        if not equals or not value or name in parts:
            raise ValueError("not a repeat rule")
        parts[name] = value
    return parts


def next_date(rule, repeat_start, current_date, today):
    """Returns the date after current_date by the rule, or None after the last.

    It is never before today, so a task that waited for weeks doesn't have to be
    finished once for each of them."""
    earliest = max(current_date, today - ONE_DAY)
    occurrences = rrulestr(rule, dtstart=_midnight(repeat_start))
    occurrence = occurrences.after(_midnight(earliest))
    if occurrence is None:
        return None
    return occurrence.date()


def latest_date(rule, repeat_start, last_date):
    """Returns the last date by the rule until last_date, or None when it hasn't begun."""
    occurrences = rrulestr(rule, dtstart=_midnight(repeat_start))
    occurrence = occurrences.before(_midnight(last_date), inc=True)
    return None if occurrence is None else occurrence.date()


def _midnight(date):
    """Returns the start of a day. dateutil works with datetimes only."""
    return datetime.datetime.combine(date, datetime.time.min)
