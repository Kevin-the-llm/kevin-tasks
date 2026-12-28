"""Tests for how a task maps to Habitica, and how edits are merged. The tables are
those of the design."""

import dataclasses
import datetime
import unittest

from kevintasks.habitica.mapping import (
    ChecklistItem,
    SharedFields,
    from_habitica,
    item_id_of,
    kind_of,
    to_habitica,
    write_day_change,
    write_fields,
    write_schedule,
)
from kevintasks.habitica.merge import merge
from kevintasks.habitica.schedule import (
    daily_from_rule,
    first_date_from,
    rule_from_daily,
    schedule_of_daily,
    schedule_of_rule,
)
from kevintasks.models import Task
from kevintasks.repeats import next_date
from tests.fake_habitica import WEEKDAYS, is_due

PARIS = "Europe/Paris"
MILK = "00000000-0000-4000-8000-000000000001"
MONDAY = datetime.date(2027, 1, 4)

# Every rule that has a Daily: one of each kind, with and without an interval.
RULES_WITH_DAILY = (
    ("FREQ=DAILY", {"frequency": "daily", "everyX": 1}),
    ("FREQ=DAILY;INTERVAL=3", {"frequency": "daily", "everyX": 3}),
    ("FREQ=WEEKLY;BYDAY=MO,TH", {"frequency": "weekly", "everyX": 1}),
    ("FREQ=WEEKLY", {"frequency": "weekly", "everyX": 1}),
    ("FREQ=WEEKLY;INTERVAL=2;BYDAY=FR", {"frequency": "weekly", "everyX": 2}),
    ("FREQ=WEEKLY;INTERVAL=2;BYDAY=SU", {"frequency": "weekly", "everyX": 2}),
    ("FREQ=MONTHLY;BYMONTHDAY=31", {"frequency": "monthly", "daysOfMonth": [31], "weeksOfMonth": []}),
    ("FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=1", {"frequency": "monthly", "daysOfMonth": [1]}),
    ("FREQ=MONTHLY", {"frequency": "monthly", "daysOfMonth": [4]}),
    ("FREQ=MONTHLY;BYDAY=2TU", {"frequency": "monthly", "daysOfMonth": [], "weeksOfMonth": [1]}),
    ("FREQ=MONTHLY;INTERVAL=3;BYDAY=4SA", {"frequency": "monthly", "weeksOfMonth": [3]}),
    ("FREQ=YEARLY", {"frequency": "yearly", "everyX": 1}),
    ("FREQ=YEARLY;INTERVAL=2", {"frequency": "yearly", "everyX": 2}),
)

RULES_WITHOUT_DAILY = (
    "FREQ=MONTHLY;BYMONTHDAY=-1",
    "FREQ=MONTHLY;BYDAY=-1FR",
    "FREQ=MONTHLY;BYDAY=5MO",
    "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH",
    "FREQ=DAILY;UNTIL=20270301",
    "FREQ=DAILY;COUNT=5",
)


def make_daily(weekdays=WEEKDAYS, **fields):
    """Returns the schedule of a Daily as Habitica has it."""
    return {
        "type": "daily", "text": "Run", "frequency": "weekly", "everyX": 1, "daysOfMonth": [],
        "weeksOfMonth": [], "repeat": {name: name in weekdays for name in WEEKDAYS},
        "startDate": "2027-01-04T11:00:00.000Z", **fields}


def list_dates(rule, repeat_start, last_day):
    """Returns every date by a rule until a day."""
    dates = []
    date = first_date_from(rule, repeat_start, repeat_start)
    while date <= last_day:
        dates.append(date)
        date = next_date(rule, repeat_start, date, date)
    return dates


class ScheduleTest(unittest.TestCase):
    def test_rules_that_become_dailies(self):
        for rule, expected_fields in RULES_WITH_DAILY:
            with self.subTest(rule=rule):
                daily = daily_from_rule(rule, MONDAY)
                self.assertEqual(daily, daily | expected_fields)
                self.assertEqual(set(daily["repeat"]), set(WEEKDAYS))
        self.assertEqual(
            daily_from_rule("FREQ=MONTHLY;BYDAY=2TU", MONDAY)["repeat"],
            dict.fromkeys(WEEKDAYS, False) | {"t": True})

    def test_rules_that_stay_to_dos(self):
        for rule in RULES_WITHOUT_DAILY:
            with self.subTest(rule=rule):
                self.assertIsNone(daily_from_rule(rule, MONDAY))
        self.assertIsNone(daily_from_rule("FREQ=YEARLY", datetime.date(2028, 2, 29)))

    def test_both_sides_have_the_same_dates(self):
        last_day = MONDAY + datetime.timedelta(days=800)
        for repeat_start in (MONDAY, datetime.date(2027, 1, 7), datetime.date(2027, 1, 20)):
            for rule, _fields in RULES_WITH_DAILY:
                with self.subTest(rule=rule, repeat_start=repeat_start):
                    dates = list_dates(rule, repeat_start, last_day)
                    self.assertTrue(dates)
                    task = Task(id=MILK, list_id="", rrule=rule, repeat_start=repeat_start.isoformat())
                    daily = make_daily(**write_schedule(task, dates[0], PARIS))
                    self.assertEqual(self.list_due_days(daily, dates[0], last_day), dates)
                    rule_back, start_back = rule_from_daily(daily, dates[0])
                    self.assertEqual(list_dates(rule_back, start_back, last_day), dates)
                    self.assertEqual(
                        schedule_of_daily(daily, dates[0]), schedule_of_rule(rule, repeat_start))

    def list_due_days(self, daily, first_day, last_day):
        """Returns the days that the made-up Habitica asks for a Daily."""
        zone = datetime.timezone(datetime.timedelta(hours=1))
        due_days = []
        for number in range((last_day - first_day).days + 1):
            day = first_day + datetime.timedelta(days=number)
            if is_due(daily, day, zone):
                due_days.append(day)
        return due_days

    def test_a_weekly_daily_begins_at_its_first_weekday(self):
        daily = make_daily(weekdays=("f",), everyX=2)
        self.assertEqual(
            rule_from_daily(daily, MONDAY),
            ("FREQ=WEEKLY;INTERVAL=2;BYDAY=FR", datetime.date(2027, 1, 8)))

    def test_dailies_that_no_rule_fits(self):
        for daily in (
                make_daily(everyX=0),
                make_daily(weekdays=()),
                make_daily(weekdays=("m", "t"), everyX=2),
                make_daily(frequency="monthly", daysOfMonth=[1, 15]),
                make_daily(frequency="monthly", weekdays=("m", "t"), weeksOfMonth=[0]),
                make_daily(frequency="monthly", weekdays=("m",), weeksOfMonth=[0, 2]),
                make_daily(frequency="monthly", weekdays=("m",), weeksOfMonth=[4]),
                make_daily(frequency="monthly", daysOfMonth=[31], everyX=12),
                make_daily(everyX=1000)):
            with self.subTest(daily=daily):
                self.assertIsNone(rule_from_daily(daily, MONDAY))
        self.assertIsNone(rule_from_daily(make_daily(frequency="yearly"), datetime.date(2028, 2, 29)))

    def test_a_moved_start_is_another_schedule_only_with_an_interval(self):
        tuesday = datetime.date(2027, 1, 5)
        self.assertEqual(schedule_of_rule("FREQ=DAILY", MONDAY), schedule_of_rule("FREQ=DAILY", tuesday))
        rule = "FREQ=DAILY;INTERVAL=2"
        self.assertNotEqual(schedule_of_rule(rule, MONDAY), schedule_of_rule(rule, tuesday))


class MappingTest(unittest.TestCase):
    def make_task(self, **fields):
        return Task(id=MILK, list_id="", **{"title": "Milk", **fields})

    def read(self, **fields):
        return from_habitica({"type": "todo", "text": "Milk", **fields}, PARIS)

    def test_a_to_do(self):
        subtasks = [
            Task(id="a", list_id="", title="Oat", completed_at=1), Task(id="b", list_id="", title="")]
        shared = to_habitica(self.make_task(notes="Two", date="2027-01-04", difficulty="hard"), subtasks)
        written = write_fields(shared, ("title", "notes", "day", "difficulty", "checklist"), PARIS)
        self.assertEqual(written, {
            "text": "Milk", "notes": "Two", "date": "2027-01-04T11:00:00.000Z", "priority": 2,
            "checklist": [
                {"id": "a", "text": "Oat", "completed": True},
                {"id": "b", "text": "(No title)", "completed": False}]})
        self.assertEqual(self.read(**written), shared)

    def test_the_deadline_comes_before_the_date(self):
        task = self.make_task(date="2027-01-04", deadline="2027-01-08")
        self.assertEqual(to_habitica(task, []).day, "2027-01-08")

    def test_only_the_day_is_read_back(self):
        for moment, day in (
                ("2027-01-03T23:00:00.000Z", "2027-01-04"), ("2027-07-04T21:59:00.000Z", "2027-07-04"),
                (None, None), ("", None)):
            with self.subTest(moment=moment):
                self.assertEqual(self.read(date=moment).day, day)

    def test_a_changed_day_goes_back_to_its_field(self):
        task = self.make_task(date="2027-01-04", time="18:00", deadline="2027-01-08")
        self.assertEqual(
            write_day_change(task, "2027-01-09", "deadline"), {"deadline": "2027-01-09"})
        self.assertEqual(write_day_change(task, None, "deadline"), {"deadline": None})
        self.assertEqual(write_day_change(task, None, "date"), {"date": None, "time": None})
        self.assertEqual(
            write_day_change(self.make_task(), "2027-01-09", None), {"date": "2027-01-09"})

    def test_difficulties(self):
        for priority, difficulty in ((0.1, "trivial"), (1, "easy"), (1.5, "medium"), (2, "hard"),
                                     (None, "easy")):
            with self.subTest(priority=priority):
                self.assertEqual(self.read(priority=priority).difficulty, difficulty)

    def test_a_long_text_is_no_change(self):
        shared = self.read(text="x" * 2000, notes="y" * 9000)
        self.assertEqual((len(shared.title), len(shared.notes)), (1024, 8192))

    def test_a_task_without_a_title(self):
        self.assertEqual(to_habitica(self.make_task(title=""), []).title, "(No title)")

    def test_a_repeating_task_is_a_daily_when_its_rule_fits(self):
        task = self.make_task(date="2027-01-04", repeat_start="2027-01-04", rrule="FREQ=DAILY")
        shared = to_habitica(task, [])
        self.assertEqual((kind_of(task), item_id_of(task), shared.day), ("daily", MILK, None))
        daily = {"type": "daily", "text": "Milk", **write_schedule(task, MONDAY, PARIS)}
        in_habitica = from_habitica(daily, PARIS)
        self.assertEqual(in_habitica, dataclasses.replace(shared, day="2027-01-04"))

    def test_other_repeating_tasks_have_a_to_do_for_each_date(self):
        task = self.make_task(
            date="2027-01-31", repeat_start="2027-01-31", rrule="FREQ=MONTHLY;BYMONTHDAY=-1")
        next_task = self.make_task(
            date="2027-02-28", repeat_start="2027-01-31", rrule="FREQ=MONTHLY;BYMONTHDAY=-1")
        self.assertEqual((kind_of(task), to_habitica(task, []).day), ("todo", "2027-01-31"))
        self.assertNotIn(item_id_of(task), (MILK, item_id_of(next_task)))


def item(name, is_ticked=False, text=None):
    """Returns a checklist item. Its text is its id, unless there is another."""
    return ChecklistItem(name, text or name, is_ticked)


class MergeTest(unittest.TestCase):
    def assert_merged(self, field, agreed, ours, theirs, result):
        """Checks what a field becomes, and which sides hear of it."""
        shared = SharedFields("Milk")
        sides = [SharedFields(**{**vars(shared), field: value}) for value in (agreed, ours, theirs)]
        for_kevin, for_habitica, new_agreed = merge(*sides)
        self.assertEqual(getattr(new_agreed, field), result)
        self.assertEqual(for_kevin, {} if ours == result else {field: result})
        self.assertEqual(for_habitica, {} if theirs == result else {field: result})

    def test_one_side_changed(self):
        self.assert_merged("title", "Milk", "Milk", "Oat milk", result="Oat milk")
        self.assert_merged("day", "2027-01-04", "2027-01-05", "2027-01-04", result="2027-01-05")

    def test_both_sides_changed(self):
        self.assert_merged("title", "Milk", "Soy milk", "Oat milk", result="Soy milk")
        self.assert_merged("title", "Milk", "Oat milk", "Oat milk", result="Oat milk")

    def test_nothing_changed(self):
        self.assert_merged("notes", "Two", "Two", "Two", result="Two")

    def test_checklists(self):
        a, b, c = item("a"), item("b"), item("c")
        a_ticked, a_renamed = item("a", is_ticked=True), item("a", text="A!")
        cases = {
            "an item here and a tick there": ((a,), (a, b), (a_ticked,), (a_ticked, b)),
            "an item on each side": ((a,), (a, b), (a, c), (a, b, c)),
            "deleted here": ((a, b), (b,), (a_ticked, b), (b,)),
            "deleted there": ((a, b), (a_renamed, b), (b,), (b,)),
            "another text here and a tick there": (
                (a,), (a_renamed,), (a_ticked,), (item("a", is_ticked=True, text="A!"),)),
            "a tick taken back here": ((a_ticked,), (a,), (a_ticked,), (a,)),
            "another order here": ((a, b), (b, a), (a, b), (b, a)),
            "another order there": ((a, b), (a, b), (b, a), (b, a)),
            "another order there and an item here": ((a, b), (a, b, c), (b, a), (b, a, c)),
        }
        for name, (agreed, ours, theirs, result) in cases.items():
            with self.subTest(name):
                self.assert_merged("checklist", agreed, ours, theirs, result)

    def test_two_tasks_that_were_never_compared(self):
        ours = SharedFields("Milk", notes="Two", checklist=(item("a"),))
        theirs = SharedFields("Milk", notes="One", day="2027-01-04", checklist=(item("b"),))
        for_kevin, for_habitica, new_agreed = merge(None, ours, theirs)
        self.assertEqual(new_agreed.checklist, (item("a"), item("b")))
        self.assertEqual(set(for_kevin), {"checklist"})
        self.assertEqual(for_habitica["notes"], "Two")
        self.assertIsNone(new_agreed.day)


if __name__ == "__main__":
    unittest.main()
