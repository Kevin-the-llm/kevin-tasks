"""Tests for which date of a repeating task comes next."""

import datetime
import unittest

from kevintasks.api import validate
from kevintasks.api.errors import ApiError
from kevintasks.repeats import next_date

# (rule, repeat_start, current date, today, next date), from the plan.
EXAMPLES = [
    ("FREQ=DAILY", "2027-01-04", "2027-01-04", "2027-01-04", "2027-01-05"),
    ("FREQ=DAILY", "2027-01-04", "2027-01-04", "2027-01-06", "2027-01-06"),
    ("FREQ=DAILY;INTERVAL=3", "2027-01-04", "2027-01-04", "2027-01-08", "2027-01-10"),
    ("FREQ=WEEKLY;BYDAY=MO,TH", "2027-01-04", "2027-01-04", "2027-01-04", "2027-01-07"),
    ("FREQ=WEEKLY;INTERVAL=2;BYDAY=FR", "2027-01-08", "2027-01-08", "2027-01-06", "2027-01-22"),
    ("FREQ=MONTHLY;BYMONTHDAY=31", "2027-01-31", "2027-01-31", "2027-01-31", "2027-03-31"),
    ("FREQ=MONTHLY;BYMONTHDAY=-1", "2027-01-31", "2027-01-31", "2027-01-31", "2027-02-28"),
    ("FREQ=MONTHLY;BYDAY=-1FR", "2027-01-29", "2027-01-29", "2027-01-29", "2027-02-26"),
    ("FREQ=YEARLY", "2028-02-29", "2028-02-29", "2028-02-29", "2032-02-29"),
    ("FREQ=DAILY;COUNT=2", "2027-01-04", "2027-01-05", "2027-01-05", None),
    # UNTIL counts itself.
    ("FREQ=DAILY;UNTIL=20270105", "2027-01-04", "2027-01-04", "2027-01-04", "2027-01-05"),
    ("FREQ=DAILY;UNTIL=20270105", "2027-01-04", "2027-01-05", "2027-01-05", None),
]

ALLOWED_RULES = [
    None, "FREQ=DAILY", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE", "FREQ=MONTHLY;BYMONTHDAY=-1",
    "FREQ=MONTHLY;BYDAY=5MO", "FREQ=YEARLY;UNTIL=20300101", "FREQ=DAILY;COUNT=10",
    "FREQ=MONTHLY;INTERVAL=12", "FREQ=MONTHLY;INTERVAL=6;BYMONTHDAY=31"]

REFUSED_RULES = [
    "", "DAILY", 5, "FREQ=HOURLY", "INTERVAL=2", "FREQ=DAILY;FREQ=DAILY", "FREQ=DAILY;INTERVAL=0",
    "FREQ=DAILY;BYHOUR=5", "FREQ=WEEKLY;WKST=SU", "FREQ=DAILY;COUNT=2;UNTIL=20270105",
    "FREQ=DAILY;UNTIL=20270230", "FREQ=DAILY;UNTIL=20270105T100000Z", "FREQ=DAILY;BYDAY=MO",
    "FREQ=WEEKLY;BYDAY=1MO", "FREQ=MONTHLY;BYDAY=MO", "FREQ=MONTHLY;BYDAY=1MO,TU",
    "FREQ=MONTHLY;BYDAY=1MO;BYMONTHDAY=5", "FREQ=MONTHLY;BYMONTHDAY=32", "FREQ=YEARLY;BYMONTHDAY=5",
    # In some months these have no dates at all.
    "FREQ=MONTHLY;INTERVAL=12;BYMONTHDAY=31", "FREQ=MONTHLY;INTERVAL=24;BYDAY=5MO",
    "FREQ=DAILY\nFREQ=DAILY"]


class NextDateTest(unittest.TestCase):
    def test_the_examples_of_the_plan(self):
        for rule, *dates, expected_date in EXAMPLES:
            with self.subTest(rule=rule, dates=dates):
                found_date = next_date(rule, *map(datetime.date.fromisoformat, dates))
                self.assertEqual(found_date and found_date.isoformat(), expected_date)


class RepeatRuleTest(unittest.TestCase):
    def test_rules_that_the_app_can_make(self):
        for rule in ALLOWED_RULES:
            with self.subTest(rule=rule):
                self.assertEqual(validate.repeat_rule("rrule", rule), rule)

    def test_other_rules_are_refused(self):
        for rule in REFUSED_RULES:
            with self.subTest(rule=rule), self.assertRaises(ApiError):
                validate.repeat_rule("rrule", rule)


if __name__ == "__main__":
    unittest.main()
