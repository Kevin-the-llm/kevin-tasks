"""Tests for keeping Dailies in step, and for what a missed one costs.

run_cron() of the made-up Habitica is what opening Habitica on a new day does.
"""

import datetime
import pathlib
import zoneinfo

import kevintasks
from tests.test_habitica_sync import READS, SyncTestCase
from tests.test_tasks_api import BREAD, HOTEL, MILK

FRIDAY, SATURDAY, SUNDAY, MONDAY, TUESDAY, WEDNESDAY, THURSDAY = (
    f"2027-01-{day}" for day in range(15, 22))
EVERY_DAY = "FREQ=DAILY"
ON_FRIDAYS = "FREQ=WEEKLY;BYDAY=FR"
ON_THURSDAYS = "FREQ=WEEKLY;BYDAY=TH"

# Has no Daily, because a Daily never ends.
FIVE_TIMES = "FREQ=DAILY;COUNT=5"


class DailiesTestCase(SyncTestCase):
    """It is Friday morning."""

    def setUp(self):
        super().setUp()
        self.live_in("Europe/Paris")
        self.go_to(FRIDAY, 9)

    def live_in(self, time_zone):
        self.call_ok("PUT", "/v1/settings", {"time_zone": time_zone})
        self.zone = zoneinfo.ZoneInfo(time_zone)
        self.habitica.zone = self.zone

    def go_to(self, day, hour):
        """Sets the clocks of both sides to an hour of the person's day."""
        moment = datetime.datetime.fromisoformat(day).replace(hour=hour, tzinfo=self.zone)
        self.set_time(int(moment.timestamp()))

    def open_habitica(self):
        """The person opens Habitica, which clears the Dailies on a new day."""
        self.habitica.run_cron()

    def make_daily(self, rule=EVERY_DAY, date=FRIDAY, title="Milk"):
        """Makes a repeating task that both sides have. Returns its Daily."""
        self.open_habitica()
        self.make_task(MILK, title, rrule=rule, date=date)
        self.sync()
        item = self.habitica.find(f"kevin-{MILK}")
        self.assertEqual(item["type"], "daily")
        return item

    def date(self):
        return self.kept(MILK).date

    def finish(self):
        """Finishes the current date here. Returns the id of its finished copy."""
        [copy_id] = [task_id for task_id in self.complete(MILK, self.date()) if task_id != MILK]
        return copy_id

    def start_of(self, item):
        """Returns the day that a Daily starts, where the person is."""
        moment = datetime.datetime.fromisoformat(item["startDate"])
        return moment.astimezone(self.zone).date().isoformat()

    def assert_missed(self, count):
        self.assertEqual(self.habitica.missed_count, count)
        self.assertEqual(self.habitica.stats["hp"], 50 - 2 * count)

    def assert_settled(self):
        """Another round has nothing to send."""
        self.assertEqual(self.sync(), READS)
        self.assertEqual(self.send_recent(), [])
        self.assertEqual(self.sync(), READS)


class HealthTest(DailiesTestCase):
    """Each row of "How Dailies and health work"."""

    def test_finished_on_its_day(self):
        item = self.make_daily()
        self.finish()
        self.assertIn(("POST", f"/tasks/{item['id']}/score/up"), self.send_recent())
        self.assertTrue(item["completed"])
        self.assertEqual(self.date(), SATURDAY)
        self.assert_settled()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.assert_missed(0)
        self.sync()
        self.assertFalse(item["completed"])
        self.assertEqual(self.date(), SATURDAY)
        self.assert_settled()

    def test_finished_before_its_day(self):
        item = self.make_daily(ON_THURSDAYS, THURSDAY)
        self.go_to(TUESDAY, 9)
        self.open_habitica()
        self.finish()
        self.sync()
        self.assertFalse(item["completed"])
        self.assertEqual(self.date(), "2027-01-28")
        self.assert_settled()
        self.go_to(THURSDAY, 9)
        self.open_habitica()
        self.sync()
        self.assertTrue(item["completed"])
        self.go_to("2027-01-22", 9)
        self.open_habitica()
        self.assert_missed(0)

    def test_finished_yesterday_and_the_reset_is_pending(self):
        item = self.make_daily()
        self.finish()
        self.go_to(SATURDAY, 9)
        self.sync()
        self.assertTrue(item["completed"])
        self.assertEqual(self.date(), SATURDAY)
        self.open_habitica()
        self.assert_missed(0)
        self.sync()
        self.assertFalse(item["completed"])
        self.assert_settled()

    def test_finished_today_and_the_reset_is_pending(self):
        item = self.make_daily()
        self.finish()
        self.sync()
        self.go_to(SATURDAY, 9)
        self.finish()
        self.sync()
        self.open_habitica()
        self.assert_missed(0)
        self.sync()
        self.assertTrue(item["completed"])
        self.go_to(SUNDAY, 9)
        self.open_habitica()
        self.assert_missed(0)

    def test_both_days_finished_while_the_reset_is_pending(self):
        item = self.make_daily()
        self.finish()
        self.go_to(SATURDAY, 9)
        self.finish()
        self.sync()
        self.assertTrue(item["completed"])
        self.open_habitica()
        self.sync()
        self.assertTrue(item["completed"])
        self.assertEqual(self.habitica.stats["gp"], 2)
        self.assert_missed(0)
        self.assert_settled()

    def test_missed(self):
        item = self.make_daily()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.assert_missed(1)
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertFalse(item["completed"])
        self.assertEqual(self.group(), [MILK])
        self.assert_settled()

    def test_a_date_that_was_missed_opens_the_subtasks(self):
        self.open_habitica()
        self.make_task(MILK, "Milk", rrule=EVERY_DAY, date=FRIDAY)
        self.make_task(HOTEL, "Hotel", parent_id=MILK)
        self.sync()
        self.complete(HOTEL)
        self.sync()
        [entry] = self.habitica.find_text("Milk")["checklist"]
        self.assertTrue(entry["completed"])
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.sync()
        self.assertTrue(self.is_open(HOTEL))
        self.assert_settled()

    def test_skipped(self):
        item = self.make_daily()
        self.act(MILK, "skip", {"date": FRIDAY})
        self.send_recent()
        self.assertEqual(self.start_of(item), SATURDAY)
        self.assert_settled()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.assert_missed(0)
        self.go_to(SUNDAY, 9)
        self.open_habitica()
        self.assert_missed(1)

    def test_skipped_a_week(self):
        item = self.make_daily(ON_FRIDAYS)
        self.act(MILK, "skip", {"date": FRIDAY})
        self.sync()
        self.assertEqual(self.start_of(item), "2027-01-22")
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.assert_missed(0)

    def test_ticked_there(self):
        item = self.make_daily()
        self.habitica.tick(item)
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertEqual(len(self.group()), 2)
        self.assert_settled()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.sync()
        self.assert_missed(0)
        self.assertEqual(self.date(), SATURDAY)

    def test_ticked_there_after_midnight(self):
        item = self.make_daily()
        self.habitica.tick(item)
        self.go_to(SATURDAY, 9)
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertEqual(len(self.group()), 2)
        self.open_habitica()
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assert_settled()

    def test_unticked_there_on_the_same_day(self):
        item = self.make_daily()
        self.habitica.tick(item)
        self.sync()
        self.habitica.untick(item)
        self.sync()
        self.assertEqual(self.date(), FRIDAY)
        self.assertEqual(self.group(), [MILK])
        self.assertFalse(item["completed"])
        self.assert_settled()

    def test_a_tick_from_here_is_taken_back_there(self):
        item = self.make_daily()
        self.finish()
        self.sync()
        self.habitica.untick(item)
        self.sync()
        self.assertEqual(self.date(), FRIDAY)
        self.assert_settled()


class ReopenTest(DailiesTestCase):
    def test_reopened_on_the_same_day(self):
        item = self.make_daily()
        copy_id = self.finish()
        self.sync()
        self.act(copy_id, "reopen")
        self.send_recent()
        self.assertFalse(item["completed"])
        self.assertEqual(self.date(), FRIDAY)
        self.assertEqual(self.habitica.stats["gp"], 0)
        self.assert_settled()

    def test_reopened_before_the_tick_went_out(self):
        item = self.make_daily(ON_THURSDAYS, THURSDAY)
        copy_id = self.finish()
        self.sync()
        self.act(copy_id, "reopen")
        self.sync()
        self.assertEqual(self.date(), THURSDAY)
        self.go_to(THURSDAY, 9)
        self.open_habitica()
        self.sync()
        self.assertFalse(item["completed"])

    def test_reopened_after_the_reset(self):
        item = self.make_daily()
        copy_id = self.finish()
        self.sync()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.sync()
        self.act(copy_id, "reopen")
        calls = self.sync()
        self.assertNotIn(("POST", f"/tasks/{item['id']}/score/down"), calls)
        self.assertFalse(item["completed"])

    def test_finished_reopened_and_finished_again(self):
        item = self.make_daily()
        self.act(self.finish(), "reopen")
        self.finish()
        self.sync()
        self.assertTrue(item["completed"])
        self.assertEqual(self.habitica.stats["gp"], 1)
        self.assert_settled()


class DaysTest(DailiesTestCase):
    def test_a_day_that_starts_at_four(self):
        self.habitica.day_start = 4
        item = self.make_daily()
        self.sync()
        # At Habitica it is still Friday.
        self.go_to(SATURDAY, 2)
        self.sync()
        self.assertEqual(self.date(), FRIDAY)
        self.finish()
        self.sync()
        self.assertTrue(item["completed"])
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.assert_missed(0)
        self.sync()
        self.assertFalse(item["completed"])
        self.assertEqual(self.date(), SATURDAY)
        self.assert_settled()

    def test_west_of_utc(self):
        self.live_in("America/Los_Angeles")
        self.go_to(FRIDAY, 9)
        item = self.make_daily()
        self.assertEqual(self.start_of(item), FRIDAY)
        # In UTC it is Saturday by now.
        self.go_to(FRIDAY, 22)
        self.sync()
        self.finish()
        self.sync()
        self.assertTrue(item["completed"])
        self.assertEqual(self.date(), SATURDAY)
        self.go_to(SATURDAY, 1)
        self.open_habitica()
        self.sync()
        self.assertFalse(item["completed"])
        self.assert_missed(0)
        self.assert_settled()

    def test_three_days_without_opening_habitica(self):
        item = self.make_daily()
        self.finish()
        self.sync()
        for day in (SATURDAY, SUNDAY):
            self.go_to(day, 9)
            self.finish()
            self.sync()
        self.go_to(MONDAY, 9)
        self.sync()
        self.open_habitica()
        self.assert_missed(0)
        self.sync()
        self.assertFalse(item["completed"])
        self.assertEqual(self.date(), MONDAY)
        self.assert_settled()

    def test_three_missed_days(self):
        self.make_daily()
        self.go_to(MONDAY, 9)
        self.sync()
        self.assertEqual(self.date(), MONDAY)
        self.open_habitica()
        self.assert_missed(3)
        self.sync()
        self.assert_settled()

    def test_a_date_that_is_finished_too_late(self):
        item = self.make_daily()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        # The app still showed Friday.
        self.finish()
        self.sync()
        self.assertTrue(item["completed"])
        self.assert_settled()

    def test_a_reset_in_the_middle_of_a_round(self):
        item = self.make_daily()
        self.finish()
        self.sync()
        self.go_to(SATURDAY, 9)

        def reset(_method, path):
            if path == "/tasks/user":
                self.habitica.before_call = None
                self.open_habitica()

        self.habitica.before_call = reset
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertEqual(self.account.state, "on")
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertEqual(len(self.group()), 2)
        self.assertFalse(item["completed"])
        self.assert_settled()

    def test_a_reset_before_a_waiting_tick_goes_out(self):
        item = self.make_daily()
        self.finish()
        self.go_to(SATURDAY, 9)

        def reset(_method, path):
            if path == "/tasks/user":
                self.habitica.before_call = None
                self.open_habitica()

        self.habitica.before_call = reset
        self.sync()
        # The tick was for Friday, so it can't count for Saturday.
        self.assertFalse(item["completed"])
        self.sync()
        self.assertFalse(item["completed"])
        self.assert_settled()

    def test_nothing_but_ticks_goes_out_while_a_reset_is_pending(self):
        item = self.make_daily()
        self.go_to(SATURDAY, 9)
        self.change(MILK, title="Oat milk")
        self.assertEqual(self.sync(), READS)
        self.open_habitica()
        self.sync()
        self.assertEqual(item["text"], "Oat milk")


class ScheduleTest(DailiesTestCase):
    def test_a_new_daily_here(self):
        item = self.make_daily(ON_FRIDAYS)
        self.assertEqual(
            (item["frequency"], item["repeat"]["f"], item["repeat"]["m"]), ("weekly", True, False))
        self.assertEqual(self.start_of(item), FRIDAY)
        self.assert_settled()

    def test_an_old_date_does_not_cost_health(self):
        item = self.make_daily(EVERY_DAY, "2027-01-02")
        self.assertEqual(self.start_of(item), FRIDAY)
        self.assertEqual(self.date(), FRIDAY)
        self.assert_settled()

    def test_a_new_daily_there(self):
        self.open_habitica()
        item = self.habitica.add(
            "Water plants", type="daily", startDate="2027-01-03T23:00:00.000Z", everyX=1,
            repeat={"m": True, "t": False, "w": False, "th": True, "f": False, "s": False, "su": False})
        self.sync()
        task = self.kept(item["id"])
        self.assertEqual((task.rrule, task.date), ("FREQ=WEEKLY;BYDAY=MO,TH", MONDAY))
        self.assert_settled()

    def test_a_new_daily_that_is_done_today(self):
        self.open_habitica()
        item = self.habitica.add("Water plants", type="daily")
        self.habitica.tick(item)
        self.sync()
        self.assertEqual(self.kept(item["id"]).date, SATURDAY)
        self.assertTrue(item["completed"])
        self.assert_settled()

    def test_another_rule_here(self):
        item = self.make_daily()
        self.change(MILK, rrule="FREQ=DAILY;INTERVAL=3")
        self.send_recent()
        self.assertEqual((item["frequency"], item["everyX"]), ("daily", 3))
        self.assert_settled()

    def test_another_rule_there(self):
        item = self.make_daily()
        item["repeat"] = {**item["repeat"], "f": False, "s": False, "su": False}
        item["frequency"] = "weekly"
        self.sync()
        task = self.kept(MILK)
        self.assertEqual((task.rrule, task.date), ("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH", MONDAY))
        self.assert_settled()

    def test_a_later_start_there(self):
        item = self.make_daily()
        item["startDate"] = "2027-01-18T11:00:00.000Z"
        self.sync()
        self.assertEqual(self.date(), MONDAY)
        self.assertEqual(self.start_of(item), MONDAY)
        self.assert_settled()

    def test_another_date_here(self):
        item = self.make_daily()
        self.change(MILK, date=TUESDAY)
        self.sync()
        self.assertEqual(self.start_of(item), TUESDAY)
        self.assert_settled()

    def test_a_schedule_there_that_does_not_fit(self):
        item = self.make_daily()
        item["frequency"], item["daysOfMonth"] = "monthly", [1, 15]
        self.change(MILK, title="Oat milk")
        self.assertEqual(self.sync(), READS)
        self.assertEqual(self.kept(MILK).rrule, EVERY_DAY)
        self.assertEqual(item["text"], "Milk")
        [left_out] = self.account.not_copied
        self.assertEqual(left_out["title"], "Milk")
        item["daysOfMonth"] = [15]
        self.sync()
        self.assertEqual(self.kept(MILK).rrule, "FREQ=MONTHLY;BYMONTHDAY=15")
        self.assertEqual(self.account.not_copied, ())

    def test_a_new_daily_there_that_does_not_fit(self):
        self.habitica.add("Rent", type="daily", frequency="monthly", daysOfMonth=[1, 15])
        self.sync()
        self.assertEqual(self.group(), [])
        [left_out] = self.account.not_copied
        self.assertEqual(
            left_out["reason"], "It repeats on several days of the month, which isn't possible here.")

    def test_a_rule_that_stops_to_fit_and_fits_again(self):
        daily = self.make_daily()
        self.change(MILK, rrule=FIVE_TIMES)
        self.sync()
        self.assertNotIn(daily["id"], self.habitica.items)
        self.assertEqual(self.habitica.find_text("Milk")["type"], "todo")
        self.assert_settled()
        self.change(MILK, rrule=EVERY_DAY)
        self.sync()
        self.assertEqual(self.habitica.find_text("Milk")["type"], "daily")
        self.assert_settled()

    def test_a_task_that_starts_and_stops_to_repeat(self):
        self.make_task(MILK, "Milk", date=FRIDAY)
        self.sync()
        self.assertEqual(self.habitica.find_text("Milk")["type"], "todo")
        self.change(MILK, rrule=EVERY_DAY)
        self.send_recent()
        self.assertEqual(self.habitica.find_text("Milk")["type"], "daily")
        self.change(MILK, rrule=None)
        self.send_recent()
        self.assertEqual(self.habitica.find_text("Milk")["type"], "todo")
        self.assert_settled()

    def test_deleted_here(self):
        self.make_daily()
        self.finish()
        self.sync()
        self.delete(MILK)
        self.sync()
        self.assertEqual(self.habitica.items, {})

    def test_deleted_there_while_it_was_done(self):
        item = self.make_daily()
        self.finish()
        self.sync()
        del self.habitica.items[item["id"]]
        self.sync()
        self.assertNotIn(MILK, self.group())
        self.assertEqual(len(self.group()), 1)
        self.assertEqual(self.habitica.items, {})


class ChecklistTest(DailiesTestCase):
    def setUp(self):
        super().setUp()
        self.item = self.make_daily()
        self.make_task(HOTEL, "Hotel", parent_id=MILK)
        self.make_task(BREAD, "Bread", parent_id=MILK)
        self.sync()

    def ticks(self):
        return {entry["text"]: entry["completed"] for entry in self.item["checklist"]}

    def test_ticks_go_both_ways(self):
        self.complete(HOTEL)
        self.item["checklist"][0]["completed"] = True
        self.sync()
        self.assertEqual(self.ticks(), {"Hotel": True, "Bread": True})
        self.assertFalse(self.is_open(BREAD))
        self.assert_settled()

    def test_a_reset_opens_the_next_date(self):
        self.complete(HOTEL)
        self.complete(MILK, FRIDAY)
        self.sync()
        self.assertTrue(self.is_open(HOTEL))
        self.assert_settled()
        self.go_to(SATURDAY, 9)
        self.open_habitica()
        self.sync()
        self.assertEqual(self.ticks(), {"Hotel": False, "Bread": False})
        self.assert_settled()

    def test_a_subtask_that_was_ticked_before_the_reset(self):
        self.complete(MILK, FRIDAY)
        self.sync()
        self.go_to(SATURDAY, 9)
        self.complete(HOTEL)
        self.sync()
        self.open_habitica()
        self.sync()
        self.assertEqual(self.ticks(), {"Hotel": True, "Bread": False})
        self.assertFalse(self.is_open(HOTEL))
        self.assert_settled()

    def test_ticked_there_with_its_checklist(self):
        self.item["checklist"][0]["completed"] = True
        self.habitica.tick(self.item)
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertTrue(self.is_open(HOTEL) and self.is_open(BREAD))
        self.assert_settled()


class ToDoForEachDateTest(DailiesTestCase):
    def setUp(self):
        super().setUp()
        self.make_task(MILK, "Milk", rrule=FIVE_TIMES, date=FRIDAY)
        self.sync()
        self.item = self.habitica.find_text("Milk")

    def open_item(self):
        [item] = [item for item in self.habitica.items.values() if not item["completed"]]
        return item

    def day_of(self, item):
        return item["date"][:10]

    def test_finished_here(self):
        self.finish()
        self.send_recent()
        self.assertTrue(self.item["completed"])
        self.assertEqual((self.day_of(self.open_item()), self.date()), (SATURDAY, SATURDAY))
        self.assert_settled()

    def test_finished_there(self):
        self.habitica.tick(self.item)
        self.sync()
        self.assertEqual((self.day_of(self.open_item()), self.date()), (SATURDAY, SATURDAY))
        self.assert_settled()

    def test_reopened_here(self):
        copy_id = self.finish()
        self.sync()
        self.act(copy_id, "reopen")
        self.send_recent()
        self.assertEqual(self.date(), FRIDAY)
        self.assertEqual(self.day_of(self.open_item()), FRIDAY)
        self.assert_settled()

    def test_an_older_date_that_is_reopened(self):
        copy_id = self.finish()
        self.finish()
        self.sync()
        self.act(copy_id, "reopen")
        self.send_recent()
        self.assertFalse(self.item["completed"])
        self.assertEqual(self.date(), SUNDAY)
        self.assertEqual(self.texts(), ["Milk", "Milk"])
        self.assert_settled()

    def test_deleted_there(self):
        del self.habitica.items[self.item["id"]]
        self.sync()
        self.assertEqual(self.date(), SATURDAY)
        self.assertEqual(self.group(), [MILK])
        self.assertEqual(self.day_of(self.open_item()), SATURDAY)
        self.assert_settled()

    def test_skipped_here(self):
        self.act(MILK, "skip", {"date": FRIDAY})
        self.sync()
        self.assertEqual(self.day_of(self.open_item()), SATURDAY)
        self.assertEqual(len(self.habitica.items), 1)
        self.assert_settled()

    def test_a_day_that_was_changed_there_is_put_back(self):
        self.item["date"] = "2027-01-20T11:00:00.000Z"
        self.sync()
        self.assertEqual(self.day_of(self.item), FRIDAY)
        self.assertEqual(self.date(), FRIDAY)
        self.assert_settled()


class NoCronTest(DailiesTestCase):
    def test_the_sync_never_resets_the_dailies(self):
        for path in pathlib.Path(kevintasks.__file__).parent.rglob("*.py"):
            self.assertNotIn("/cron", path.read_text(), path)
