"""Tests for the calls about repeating tasks."""

import datetime
import unittest
import uuid

from tests.test_tasks_api import BREAD, DAY, HOTEL, MILK, TICKETS, TRIP, TasksTestCase

MONDAY = "2027-01-04"
TUESDAY = "2027-01-05"
WEDNESDAY = "2027-01-06"


def moment_of(text):
    """Returns a moment in seconds."""
    return int(datetime.datetime.fromisoformat(text).timestamp())


class RepeatingTestCase(TasksTestCase):
    """It is noon on Monday. The task repeats every day from today."""

    def setUp(self):
        super().setUp()
        self.now = moment_of(f"{MONDAY}T12:00:00+01:00")
        self.make_task(date=MONDAY, time="18:00", rrule="FREQ=DAILY", notes="Two", starred=True)
        self.copy_id = str(uuid.uuid5(uuid.UUID(MILK), MONDAY))

    def skip(self, task_id, date):
        return self.act(task_id, "skip", {"date": date})


class FinishTest(RepeatingTestCase):
    def test_a_finished_copy_stays_and_the_task_moves_on(self):
        before = self.kept(MILK)
        changed = self.complete(MILK, MONDAY)
        self.assertEqual(set(changed), {MILK, self.copy_id})
        self.assertEqual((changed[MILK]["date"], changed[MILK]["completed_at"]), (TUESDAY, None))
        copy = self.kept(self.copy_id)
        self.assertEqual(
            (copy.title, copy.notes, copy.starred_at, copy.list_id, copy.position, copy.date, copy.time),
            (before.title, before.notes, before.starred_at, before.list_id, before.position, MONDAY, "18:00"))
        self.assertEqual((copy.rrule, copy.series_id, copy.series_next_date), (None, MILK, TUESDAY))
        self.assertEqual(copy.completed_at, self.now)

    def test_two_devices_finish_the_same_date_once(self):
        self.complete(MILK, MONDAY)
        self.assertEqual(self.complete(MILK, MONDAY)[MILK]["date"], TUESDAY)
        self.assertEqual(len(self.group()), 2)

    def test_the_rhythm_stays_after_a_late_finish(self):
        self.change(MILK, rrule="FREQ=DAILY;INTERVAL=3")
        self.now += 4 * DAY
        self.assertEqual(self.complete(MILK, MONDAY)[MILK]["date"], "2027-01-10")

    def test_after_the_last_date_the_task_itself_is_finished(self):
        self.change(MILK, rrule="FREQ=DAILY;COUNT=2")
        self.complete(MILK, MONDAY)
        self.assertEqual(set(self.complete(MILK, TUESDAY)), {MILK})
        self.assertFalse(self.is_open(MILK))
        self.assertEqual(self.act(MILK, "reopen")[MILK]["date"], TUESDAY)

    def test_today_is_the_persons_day_and_not_the_servers(self):
        # It is Wednesday already in Auckland, and still Tuesday in London.
        self.now = moment_of(f"{TUESDAY}T12:00:00+00:00")
        self.make_task(BREAD, date=MONDAY, rrule="FREQ=DAILY")
        self.call_ok("PUT", "/v1/settings", {"time_zone": "Europe/London"})
        self.assertEqual(self.complete(MILK, MONDAY)[MILK]["date"], TUESDAY)
        self.call_ok("PUT", "/v1/settings", {"time_zone": "Pacific/Auckland"})
        self.assertEqual(self.complete(BREAD, MONDAY)[BREAD]["date"], WEDNESDAY)

    def test_a_date_that_was_finished_before_has_one_copy(self):
        self.complete(MILK, MONDAY)
        self.delete(self.copy_id)
        self.change(MILK, date=MONDAY, title="Oat milk")
        self.complete(MILK, MONDAY)
        self.assertEqual(self.kept(self.copy_id).title, "Oat milk")


class LateFinishTest(RepeatingTestCase):
    """A phone that was away sends what the person finished there."""

    def finish_on_phone(self, task_id, date, finished_at):
        return self.act(task_id, "complete", {"date": date, "finished_at": finished_at})

    def test_the_moment_on_the_phone_counts(self):
        self.now += DAY
        self.finish_on_phone(MILK, MONDAY, "2027-01-04T17:30:00Z")
        self.assertEqual(self.kept(self.copy_id).completed_at, moment_of("2027-01-04T17:30:00Z"))
        self.make_task(BREAD)
        self.finish_on_phone(BREAD, None, "2027-01-04T17:45:00Z")
        self.assertEqual(self.kept(BREAD).completed_at, moment_of("2027-01-04T17:45:00Z"))

    def test_a_wrong_clock_does_not_count(self):
        self.make_task(BREAD)
        self.make_task(TICKETS)
        self.finish_on_phone(BREAD, None, "2027-01-04T11:00:01Z")
        self.finish_on_phone(TICKETS, None, "2026-12-28T10:59:59Z")
        self.assertEqual(self.kept(BREAD).completed_at, self.now)
        self.assertEqual(self.kept(TICKETS).completed_at, self.now)
        for wrong_moment in ("yesterday", "2027-01-04", 5):
            body = {"date": None, "finished_at": wrong_moment}
            self.assert_refused(400, "POST", f"/v1/tasks/{MILK}/complete", body)

    def test_a_date_that_was_skipped_meanwhile_gets_its_copy(self):
        self.skip(MILK, MONDAY)
        changed = self.complete(MILK, MONDAY)
        self.assertEqual(set(changed), {MILK, self.copy_id})
        self.assertEqual(self.kept(MILK).date, TUESDAY)
        copy = self.kept(self.copy_id)
        self.assertEqual((copy.date, copy.series_id, copy.completed_at), (MONDAY, MILK, self.now))

    def test_opening_that_copy_leaves_the_series_alone(self):
        self.skip(MILK, MONDAY)
        self.complete(MILK, MONDAY)
        self.act(self.copy_id, "reopen")
        self.assertTrue(self.is_open(self.copy_id))
        self.assertEqual(self.kept(MILK).date, TUESDAY)

    def test_a_deleted_copy_does_not_come_back(self):
        self.complete(MILK, MONDAY)
        self.delete(self.copy_id)
        self.assertEqual(set(self.complete(MILK, MONDAY)), {MILK})

    def test_no_copy_for_a_date_that_the_series_did_not_pass(self):
        self.change(MILK, date=WEDNESDAY)
        for date in (MONDAY, "2027-01-20", None):
            with self.subTest(date=date):
                self.assertEqual(set(self.complete(MILK, date)), {MILK})


class SkipTest(RepeatingTestCase):
    def test_the_task_moves_on_without_a_copy(self):
        self.assertEqual(self.skip(MILK, MONDAY)[MILK]["date"], TUESDAY)
        self.assertEqual(self.group(), [MILK])

    def test_another_device_was_first(self):
        self.skip(MILK, MONDAY)
        self.assertEqual(self.skip(MILK, MONDAY)[MILK]["date"], TUESDAY)

    def test_the_last_date_finishes_the_task(self):
        self.change(MILK, rrule="FREQ=DAILY;COUNT=1")
        self.assertIsNotNone(self.skip(MILK, MONDAY)[MILK]["completed_at"])

    def test_a_task_that_does_not_repeat_is_refused(self):
        self.make_task(BREAD)
        self.assert_refused(400, "POST", f"/v1/tasks/{BREAD}/skip", {"date": None})


class ReopenTest(RepeatingTestCase):
    def test_right_away_the_task_goes_back(self):
        self.complete(MILK, MONDAY)
        changed = self.act(self.copy_id, "reopen")
        self.assertEqual({task_id: task["date"] for task_id, task in changed.items()}, {MILK: MONDAY})
        self.assertEqual(self.group(), [MILK])
        self.assert_refused(404, "POST", f"/v1/tasks/{self.copy_id}/restore")
        self.assertIn(self.copy_id, self.complete(MILK, MONDAY))

    def test_after_the_task_moved_on_the_copy_is_a_task_of_its_own(self):
        self.complete(MILK, MONDAY)
        self.skip(MILK, TUESDAY)
        self.assertEqual(set(self.act(self.copy_id, "reopen")), {self.copy_id})
        self.assertEqual(self.kept(MILK).date, WEDNESDAY)
        copy = self.kept(self.copy_id)
        self.assertEqual((copy.completed_at, copy.series_id, copy.date), (None, None, MONDAY))

    def test_a_copy_that_was_opened_again_keeps_its_changes(self):
        self.complete(MILK, MONDAY)
        self.skip(MILK, TUESDAY)
        self.act(self.copy_id, "reopen")
        self.change(self.copy_id, title="Milk for the cake")
        self.change(MILK, date=MONDAY)
        self.complete(MILK, MONDAY)
        self.assertEqual(self.kept(self.copy_id).title, "Milk for the cake")
        self.assertTrue(self.is_open(self.copy_id))
        self.assertEqual(self.kept(MILK).date, TUESDAY)

    def test_without_the_repeating_task_the_copy_is_a_task_of_its_own(self):
        self.complete(MILK, MONDAY)
        self.delete(MILK)
        self.act(self.copy_id, "reopen")
        self.assertTrue(self.is_open(self.copy_id))

    def test_a_copy_that_got_a_subtask_is_a_task_of_its_own(self):
        self.complete(MILK, MONDAY)
        self.make_task(TICKETS, parent_id=self.copy_id)
        self.complete(self.copy_id)
        self.act(self.copy_id, "reopen")
        self.assertEqual(self.group(parent_id=self.copy_id), [TICKETS])
        self.assertEqual(self.kept(MILK).date, TUESDAY)

    def test_other_devices_hear_that_the_copy_is_gone(self):
        self.complete(MILK, MONDAY)
        cursor = self.call_ok("GET", "/v1/sync")["cursor"]
        self.act(self.copy_id, "reopen")
        answer = self.call_ok("GET", f"/v1/sync?cursor={cursor}")
        self.assertEqual(sorted(answer["task_ids"]), sorted([self.copy_id, MILK]))
        self.assertEqual([task["id"] for task in answer["tasks"]], [MILK])


class RuleTest(RepeatingTestCase):
    def test_a_rule_counts_from_the_date_of_the_task(self):
        self.assertEqual(self.kept(MILK).repeat_start, MONDAY)
        self.complete(MILK, MONDAY)
        self.change(MILK, title="Oat milk", rrule="FREQ=DAILY")
        self.assertEqual(self.kept(MILK).repeat_start, MONDAY)
        self.change(MILK, date="2027-01-08")
        self.assertEqual(self.kept(MILK).repeat_start, "2027-01-08")
        self.change(MILK, rrule=None)
        self.assertIsNone(self.kept(MILK).repeat_start)
        self.change(MILK, rrule="FREQ=WEEKLY")
        self.assertEqual(self.kept(MILK).repeat_start, "2027-01-08")

    def test_needs_date(self):
        self.assert_refused(409, "PATCH", f"/v1/tasks/{MILK}", {"date": None, "time": None}, code="needs_date")

    def test_repeats_with_deadline(self):
        self.assert_refused(
            409, "PATCH", f"/v1/tasks/{MILK}", {"deadline": MONDAY}, code="repeats_with_deadline")

    def test_subtask_repeats(self):
        self.make_trip()
        rule = {"date": MONDAY, "rrule": "FREQ=DAILY"}
        self.assert_refused(409, "PATCH", f"/v1/tasks/{TICKETS}", rule, code="subtask_repeats")
        body = {"id": BREAD, "list_id": self.list_id, "title": "Bread", "parent_id": TRIP, **rule}
        self.assert_refused(409, "POST", "/v1/tasks", body, code="subtask_repeats")
        place = {"list_id": self.list_id, "parent_id": TRIP, "previous_id": None}
        self.assert_refused(409, "POST", f"/v1/tasks/{MILK}/move", place, code="subtask_repeats")

    def test_a_task_with_subtasks_can_repeat(self):
        self.make_trip()
        self.change(TRIP, date=MONDAY, rrule="FREQ=DAILY")
        self.make_task(BREAD)
        self.move(BREAD, parent_id=TRIP)
        self.assertEqual(self.group(parent_id=TRIP), [BREAD, TICKETS, HOTEL])


class SubtasksTest(RepeatingTestCase):
    """The trip repeats every day. Tickets was ticked an hour ago, and Hotel is open."""

    def setUp(self):
        super().setUp()
        self.make_trip()
        self.change(TRIP, date=MONDAY, rrule="FREQ=DAILY")
        self.ticked_at = self.now
        self.complete(TICKETS)
        self.now += 60 * 60
        self.trip_copy, self.tickets_copy, self.hotel_copy = (
            str(uuid.uuid5(uuid.UUID(task_id), MONDAY)) for task_id in (TRIP, TICKETS, HOTEL))

    def assert_trip(self, date, ticked):
        """Checks the date of the trip, and which of its subtasks are finished."""
        self.assertEqual(self.kept(TRIP).date, date)
        self.assertEqual({task_id for task_id in (TICKETS, HOTEL) if not self.is_open(task_id)}, ticked)

    def test_finish(self):
        changed = self.complete(TRIP, MONDAY)
        self.assertEqual(
            set(changed), {TRIP, TICKETS, self.trip_copy, self.tickets_copy, self.hotel_copy})
        self.assertEqual(self.group(parent_id=self.trip_copy), [self.tickets_copy, self.hotel_copy])
        self.assertEqual(self.kept(self.tickets_copy).completed_at, self.ticked_at)
        self.assertEqual(self.kept(self.hotel_copy).completed_at, self.now)
        self.assert_trip(TUESDAY, ticked=set())

    def test_skip(self):
        self.assertEqual(set(self.skip(TRIP, MONDAY)), {TRIP, TICKETS})
        self.assert_trip(TUESDAY, ticked=set())

    def test_reopen_brings_back_what_was_ticked(self):
        self.complete(TRIP, MONDAY)
        self.complete(HOTEL)
        self.assertEqual(set(self.act(self.trip_copy, "reopen")), {TRIP, TICKETS, HOTEL})
        self.assert_trip(MONDAY, ticked={TICKETS})
        self.assertEqual(self.kept(TICKETS).completed_at, self.ticked_at)
        self.assertEqual(self.group(parent_id=self.trip_copy), [])
        self.assertNotIn(self.trip_copy, self.group())

    def test_reopen_after_a_subtask_of_the_copy_was_deleted(self):
        self.complete(TRIP, MONDAY)
        self.delete(self.hotel_copy)
        self.act(self.trip_copy, "reopen")
        self.assert_trip(MONDAY, ticked={TICKETS})

    def test_a_subtask_that_the_series_lost_makes_the_copy_a_task_of_its_own(self):
        self.complete(TRIP, MONDAY)
        self.delete(HOTEL)
        self.act(self.trip_copy, "reopen")
        self.assertTrue(self.is_open(self.trip_copy))
        self.assertTrue(self.is_open(self.hotel_copy))
        self.assertFalse(self.is_open(self.tickets_copy))
        self.assertEqual(self.kept(TRIP).date, TUESDAY)

    def test_the_last_date(self):
        self.change(TRIP, rrule="FREQ=DAILY;COUNT=1")
        self.assertEqual(set(self.complete(TRIP, MONDAY)), {TRIP, HOTEL})
        self.assert_trip(MONDAY, ticked={TICKETS, HOTEL})
        self.act(TRIP, "reopen")
        self.assert_trip(MONDAY, ticked={TICKETS})
        self.assertEqual(set(self.skip(TRIP, MONDAY)), {TRIP, HOTEL})

    def test_a_copy_of_its_own_is_not_written_over(self):
        self.complete(TRIP, MONDAY)
        self.skip(TRIP, TUESDAY)
        self.act(self.trip_copy, "reopen")
        self.change(TRIP, date=MONDAY)
        self.complete(TRIP, MONDAY)
        self.assertEqual(self.group(parent_id=self.trip_copy), [self.tickets_copy, self.hotel_copy])
        self.assertEqual(self.kept(self.tickets_copy).completed_at, self.ticked_at)

    def test_a_date_that_was_skipped_meanwhile_gets_copies_too(self):
        self.skip(TRIP, MONDAY)
        self.complete(TRIP, MONDAY)
        self.assertEqual(self.group(parent_id=self.trip_copy), [self.tickets_copy, self.hotel_copy])
        self.assertEqual(self.kept(self.tickets_copy).completed_at, self.now)
        self.assert_trip(TUESDAY, ticked=set())


if __name__ == "__main__":
    unittest.main()
