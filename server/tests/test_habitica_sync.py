"""Tests for keeping To Dos in step with a made-up Habitica."""

import datetime
import threading
import time
import unittest
import unittest.mock

from kevintasks.habitica.syncer import HabiticaSyncer, PersonSyncer
from tests.fake_habitica import API_TOKEN, MAKER, PLAYER_ID, make_http_error
from tests.test_habitica_api import HabiticaTestCase
from tests.test_tasks_api import BREAD, DAY, GROCERIES_ID, HOTEL, MILK, TICKETS, TRIP, make_id

READS = [("GET", "/user"), ("GET", "/tasks/user")]


class SyncTestCase(HabiticaTestCase):
    """The account is connected. Rounds run when the test says so."""

    def setUp(self):
        super().setUp()
        self.pauses = []
        self.person_syncer = PersonSyncer(self.user_id, self.service.services, self.pauses.append)
        self.set_time(self.now)
        self.connect()
        self.sync()

    def set_time(self, now):
        """Sets the clocks of both sides."""
        self.now = now
        self.habitica.now = datetime.datetime.fromtimestamp(now, datetime.UTC)

    def sync(self):
        """Runs a whole round, a little later. Returns its calls to Habitica."""
        self.set_time(self.now + 1)
        self.habitica.calls.clear()
        self.person_syncer.run_round()
        return list(self.habitica.calls)

    def send_recent(self):
        """Sends what changed a moment ago. Returns the calls to Habitica."""
        self.habitica.calls.clear()
        self.person_syncer.send_recent()
        return list(self.habitica.calls)

    @property
    def account(self):
        return self.service.services.habitica_accounts.find(self.user_id)

    def titles(self):
        """Returns the titles of our open tasks, in their order."""
        titles = []
        for task_id in self.group():
            if self.is_open(task_id):
                titles.append(self.kept(task_id).title)
        return titles

    def texts(self):
        """Returns the titles of what is open at Habitica."""
        return sorted(item["text"] for item in self.habitica.items.values() if not item["completed"])

    def make_linked(self, task_id=MILK, title="Milk", **fields):
        """Makes a task that both sides have. Returns the item at Habitica."""
        self.make_task(task_id, title, **fields)
        self.sync()
        return self.habitica.find(f"kevin-{task_id}")


class NewTasksTest(SyncTestCase):
    def test_a_task_goes_to_habitica(self):
        self.make_task(MILK, notes="Two", date="2027-01-20", difficulty="hard")
        self.make_task(BREAD, "Oat", parent_id=MILK)
        self.sync()
        item = self.habitica.find(f"kevin-{MILK}")
        self.assertEqual(
            (item["text"], item["notes"], item["date"], item["priority"]),
            ("Milk", "Two", "2027-01-20T11:00:00.000Z", 2))
        self.assertEqual(item["checklist"], [{"id": BREAD, "text": "Oat", "completed": False}])

    def test_a_to_do_comes_here(self):
        for name in ("First", "Second"):
            self.habitica.add(name)
        item = self.habitica.find_text("First")
        item["checklist"] = [
            {"id": make_id(51), "text": "One", "completed": True},
            {"id": make_id(52), "text": "Two", "completed": False}]
        self.sync()
        self.assertEqual(self.titles(), ["First", "Second"])
        self.assertEqual(self.group(parent_id=item["id"]), [make_id(51), make_id(52)])
        self.assertFalse(self.is_open(make_id(51)))
        self.assertTrue(self.is_open(make_id(52)))

    def test_only_what_is_the_persons_own_comes_here(self):
        self.habitica.add("Challenge", challenge={"id": "c"})
        self.habitica.add("Group", group={"id": "g"})
        self.habitica.add("Habit", type="habit")
        self.habitica.add("Reward", type="reward")
        self.sync()
        self.assertEqual(self.titles(), [])

    def test_two_rounds_without_a_change_only_read(self):
        self.make_task(MILK, "Milk")
        self.make_task(BREAD, "Oat", parent_id=MILK)
        self.habitica.add("Tea", notes="Green")
        finished = self.make_linked(TICKETS, "Tickets")
        self.complete(TICKETS)
        self.sync()
        self.assertTrue(finished["completed"])
        for _round in range(2):
            self.assertEqual(self.sync(), READS)
            self.assertEqual(self.send_recent(), [])

    def test_the_list_for_new_tasks(self):
        self.call_ok("PATCH", "/v1/habitica", {"new_tasks_list_id": GROCERIES_ID})
        item = self.habitica.add("Tea")
        self.sync()
        self.assertEqual(self.group(GROCERIES_ID), [item["id"]])

    def test_tasks_finished_before_are_not_sent(self):
        self.make_task(MILK)
        self.complete(MILK)
        self.sync()
        self.assertEqual(self.habitica.items, {})

    def test_many_new_tasks_go_in_lists_of_50(self):
        for number in range(100, 220):
            self.make_task(make_id(number), f"Task {number}")
        calls = self.sync()
        self.assertEqual(calls.count(("POST", "/tasks/user")), 3)
        self.assertEqual(len(self.habitica.items), 120)
        self.assertEqual(self.pauses, [30, 30])

    def test_one_that_habitica_refuses_does_not_stop_the_others(self):
        self.habitica.add("Old", alias=f"kevin-{BREAD}", challenge={"id": "c"})
        self.make_task(MILK, "Milk")
        self.make_task(BREAD, "Bread")
        self.sync()
        self.assertEqual(self.habitica.find(f"kevin-{MILK}")["text"], "Milk")

    def test_a_stop_after_sending_a_new_task(self):
        self.make_task(MILK, "Milk")
        self.sync()
        self.service.database.execute("DELETE FROM habitica_links")
        self.make_task(BREAD, "Bread")
        self.sync()
        self.assertEqual(self.texts(), ["Bread", "Milk"])
        self.assertEqual(self.titles(), ["Bread", "Milk"])


class OpenOnBothSidesTest(SyncTestCase):
    def test_edits_on_both_sides(self):
        item = self.make_linked(notes="Two")
        self.change(MILK, title="Soy milk")
        item["text"], item["notes"], item["date"] = "Oat milk", "Three", "2027-02-01T11:00:00.000Z"
        self.sync()
        task = self.kept(MILK)
        self.assertEqual((task.title, task.notes, task.date), ("Soy milk", "Three", "2027-02-01"))
        self.assertEqual((item["text"], item["notes"]), ("Soy milk", "Three"))

    def test_only_what_changed_is_sent(self):
        item = self.make_linked(notes="Two")
        self.change(MILK, title="Soy milk")

        def edit_at_the_same_moment(method, _path):
            if method == "PUT":
                self.assertEqual(item["text"], "Milk")
                item["notes"] = "Three"

        self.habitica.before_call = edit_at_the_same_moment
        self.sync()
        self.assertEqual((item["text"], item["notes"]), ("Soy milk", "Three"))
        self.assertEqual(self.kept(MILK).notes, "Three")

    def test_an_edit_here_while_a_change_goes_out(self):
        item = self.make_linked()
        self.change(MILK, title="Soy milk")

        def edit_at_the_same_moment(method, _path):
            if method == "PUT":
                self.habitica.before_call = None
                self.change(MILK, title="Rice milk")

        self.habitica.before_call = edit_at_the_same_moment
        self.sync()
        self.assertEqual(self.kept(MILK).title, "Rice milk")
        self.sync()
        self.assertEqual(item["text"], "Rice milk")

    def test_a_text_that_habitica_writes_in_another_way(self):
        item = self.make_linked()
        self.change(MILK, title="Milk  ")
        change = self.habitica._change

        def change_and_trim(changed_item, fields):
            change(changed_item, fields)
            changed_item["text"] = changed_item["text"].strip()

        self.habitica._change = change_and_trim
        self.sync()
        self.assertEqual((item["text"], self.kept(MILK).title), ("Milk", "Milk"))
        self.assertEqual(self.sync(), READS)

    def test_checklists(self):
        self.make_task(MILK, "Milk")
        self.make_task(HOTEL, "Hotel", parent_id=MILK)
        self.make_task(TICKETS, "Tickets", parent_id=MILK)
        self.sync()
        item = self.habitica.find(f"kevin-{MILK}")
        self.complete(HOTEL)
        item["checklist"][0]["completed"] = True
        item["checklist"].insert(0, {"id": make_id(51), "text": "Pack", "completed": False})
        self.sync()
        self.assertEqual(self.group(parent_id=MILK), [TICKETS, HOTEL, make_id(51)])
        self.assertFalse(self.is_open(HOTEL) or self.is_open(TICKETS))
        self.assertEqual([entry["completed"] for entry in item["checklist"]], [True, True, False])

        del item["checklist"][0]
        self.change(HOTEL, title="Hostel")
        self.sync()
        self.assertEqual(self.group(parent_id=MILK), [HOTEL, make_id(51)])
        self.assertEqual([entry["text"] for entry in item["checklist"]], ["Hostel", "Pack"])

    def test_a_subtask_comes_back(self):
        self.make_task(MILK, "Milk")
        self.make_task(HOTEL, "Hotel", parent_id=MILK)
        self.sync()
        item = self.habitica.find(f"kevin-{MILK}")
        [entry], item["checklist"] = item["checklist"], []
        self.sync()
        self.assertEqual(self.group(parent_id=MILK), [])
        item["checklist"] = [entry]
        self.sync()
        self.assertEqual(self.group(parent_id=MILK), [HOTEL])

    def test_a_task_that_becomes_a_subtask(self):
        self.make_linked(BREAD, "Bread")
        item = self.make_linked()
        self.move(BREAD, parent_id=MILK)
        self.sync()
        self.assertEqual(self.texts(), ["Milk"])
        self.assertEqual([entry["text"] for entry in item["checklist"]], ["Bread"])


class FinishTest(SyncTestCase):
    """Each row of the design's two tables."""

    def test_finished_here(self):
        item = self.make_linked()
        self.complete(MILK)
        self.assertIn(("POST", f"/tasks/{item['id']}/score/up"), self.sync())
        self.assertTrue(item["completed"])
        self.assertEqual(self.account.gold, 1)
        self.assertEqual(self.sync(), READS)

    def test_finished_here_and_edited_there(self):
        item = self.make_linked()
        self.complete(MILK)
        item["text"] = "Oat milk"
        self.sync()
        self.assertTrue(item["completed"])
        self.assertEqual(self.kept(MILK).title, "Oat milk")
        self.assertFalse(self.is_open(MILK))

    def test_open_subtasks_are_ticked_before_the_task(self):
        self.make_task(MILK, "Milk")
        self.make_task(HOTEL, "Hotel", parent_id=MILK)
        self.sync()
        self.complete(MILK)
        self.sync()
        item = self.habitica.find(f"kevin-{MILK}")
        self.assertTrue(item["completed"] and item["checklist"][0]["completed"])

    def test_finished_there(self):
        item = self.make_linked()
        item["notes"] = "Three"
        self.habitica.tick(item)
        self.sync()
        self.assertFalse(self.is_open(MILK))
        self.assertEqual(self.kept(MILK).notes, "Three")
        self.assertEqual(self.sync(), READS)

    def test_finished_on_both_sides(self):
        item = self.make_linked()
        self.habitica.tick(item)
        self.complete(MILK)
        self.sync()
        self.assertEqual(self.habitica.stats["gp"], 1)
        self.assertEqual(self.sync(), READS)

    def test_reopened_there(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        self.habitica.untick(item)
        self.sync()
        self.assertTrue(self.is_open(MILK))
        self.assertFalse(item["completed"])

    def test_reopened_there_after_it_was_deleted_here(self):
        item = self.habitica.add("Tea", checklist=[{"id": BREAD, "text": "Green", "completed": False}])
        self.sync()
        self.complete(item["id"])
        self.sync()
        self.delete(item["id"])
        self.sync()
        self.habitica.untick(item)
        item["text"] = "Good tea"
        item["checklist"][0]["completed"] = False
        self.sync()
        self.send_recent()
        self.sync()
        self.assertEqual((item["completed"], item["text"]), (False, "Good tea"))
        self.assertEqual(self.habitica.stats["gp"], 0)
        self.assertEqual(self.titles(), ["Good tea"])
        self.assertTrue(self.is_open(BREAD))

    def test_reopened_there_after_its_list_was_turned_off(self):
        item = self.habitica.add("Tea")
        self.sync()
        self.move(item["id"], list_id=GROCERIES_ID)
        self.complete(item["id"])
        self.sync()
        self.call_ok("PATCH", f"/v1/lists/{GROCERIES_ID}", {"is_in_habitica": False})
        self.sync()
        self.habitica.untick(item)
        self.sync()
        self.sync()
        self.assertEqual(self.texts(), ["Tea"])
        self.assertEqual(self.titles(), ["Tea"])

    def test_reopened_here(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        self.act(MILK, "reopen")
        self.change(MILK, title="Oat milk")
        self.sync()
        self.assertEqual((item["completed"], item["text"]), (False, "Oat milk"))
        self.assertTrue(self.is_open(MILK))
        self.assertEqual(self.habitica.stats["gp"], 0)

    def test_reopened_on_both_sides(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        self.habitica.untick(item)
        self.act(MILK, "reopen")
        self.sync()
        self.complete(MILK)
        self.sync()
        self.assertTrue(item["completed"])

    def test_deleted_here(self):
        self.make_linked()
        self.delete(MILK)
        self.sync()
        self.assertEqual(self.habitica.items, {})
        self.assertEqual(self.sync(), READS)

    def test_deleted_here_after_it_was_finished(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        self.delete(MILK)
        self.sync()
        self.assertIn(item["id"], self.habitica.items)

    def test_a_list_that_is_turned_off(self):
        self.make_linked()
        self.make_task(BREAD, "Bread")
        self.move(BREAD, list_id=GROCERIES_ID)
        self.sync()
        self.call_ok("PATCH", f"/v1/lists/{GROCERIES_ID}", {"is_in_habitica": False})
        self.sync()
        self.assertEqual(self.texts(), ["Milk"])
        self.assertTrue(self.is_open(BREAD))
        self.call_ok("PATCH", f"/v1/lists/{GROCERIES_ID}", {"is_in_habitica": True})
        self.sync()
        self.assertEqual(self.texts(), ["Bread", "Milk"])

    def test_deleted_there(self):
        item = self.make_linked()
        self.change(MILK, title="Oat milk")
        del self.habitica.items[item["id"]]
        self.sync()
        self.assertEqual(self.group(), [])
        self.assertIn(MILK, self.act(MILK, "restore"))

    def test_deleted_there_during_a_long_pause(self):
        item = self.make_linked()
        del self.habitica.items[item["id"]]
        self.set_time(self.now + 26 * DAY)
        self.sync()
        self.assertTrue(self.is_open(MILK))
        self.assertEqual(self.texts(), ["Milk"])

    def test_a_finished_one_that_habitica_forgot(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        del self.habitica.items[item["id"]]
        self.assertEqual(self.sync(), READS)
        self.act(MILK, "reopen")
        self.sync()
        self.assertEqual(self.texts(), ["Milk"])


class RecentChangesTest(SyncTestCase):
    """What the person just did goes out without a whole round."""

    def test_only_the_changed_tasks_are_read(self):
        self.make_linked(BREAD, "Bread")
        item = self.make_linked()
        self.send_recent()
        self.complete(MILK)
        self.assertEqual(
            self.send_recent(),
            [("GET", f"/tasks/{item['id']}"), ("POST", f"/tasks/{item['id']}/score/up")])
        self.assertEqual(self.pauses, [])
        self.assertEqual(self.send_recent(), [])

    def test_new_changed_and_deleted_tasks(self):
        self.send_recent()
        self.make_task(MILK, "Milk")
        self.assertEqual(self.send_recent(), [("POST", "/tasks/user")])
        self.make_task(HOTEL, "Oat", parent_id=MILK)
        self.send_recent()
        [item] = self.habitica.items.values()
        self.assertEqual(item["checklist"][0]["text"], "Oat")
        self.act(MILK, "complete", {"date": None})
        self.send_recent()
        self.act(MILK, "reopen")
        self.send_recent()
        self.assertFalse(item["completed"])
        self.delete(MILK)
        self.send_recent()
        self.assertEqual(self.habitica.items, {})

    def test_changes_that_could_not_go_out(self):
        self.send_recent()
        self.habitica.is_down = True
        self.make_task(MILK, "Milk")
        self.send_recent()
        self.assertEqual(self.account.state, "unreachable")
        self.habitica.is_down = False
        self.send_recent()
        self.assertEqual(self.texts(), ["Milk"])

    def test_a_round_does_not_undo_what_goes_out_during_a_pause(self):
        items = [self.make_linked(make_id(number), f"Task {number}") for number in range(100, 103)]
        for number in range(100, 103):
            self.change(make_id(number), notes="New")

        def finish_all(_seconds):
            for number in range(100, 103):
                if self.is_open(make_id(number)):
                    self.complete(make_id(number))
            self.person_syncer.send_recent()

        self.person_syncer._pause = finish_all
        self.sync()
        self.assertTrue(all(item["completed"] for item in items))
        self.assertFalse(any(self.is_open(make_id(number)) for number in range(100, 103)))


class ProblemsTest(SyncTestCase):
    def test_a_stop_between_ticking_and_storing(self):
        item = self.make_linked()
        self.complete(MILK)
        links = self.service.services.habitica_links
        links.change(links.find(MILK), pending_score="up")
        self.habitica.tick(item)
        self.sync()
        self.assertEqual(self.habitica.stats["gp"], 1)
        self.assertTrue(links.find(MILK).is_done)
        self.assertIsNone(links.find(MILK).pending_score)

    def test_a_stop_between_taking_a_tick_back_and_storing(self):
        item = self.make_linked()
        self.complete(MILK)
        self.sync()
        self.act(MILK, "reopen")
        links = self.service.services.habitica_links
        links.change(links.find(MILK), pending_score="down")
        self.habitica.untick(item)
        self.complete(MILK)
        self.sync()
        self.assertTrue(item["completed"])
        self.assertFalse(self.is_open(MILK))

    def test_an_answer_to_a_tick_that_never_came(self):
        item = self.make_linked()
        self.complete(MILK)

        def fail_after_the_tick(method, path):
            if path.endswith("/score/up"):
                self.habitica.before_call = None
                self.habitica.tick(item)
                raise make_http_error(500)

        self.habitica.before_call = fail_after_the_tick
        self.sync()
        self.assertEqual(self.account.state, "unreachable")
        self.sync()
        self.assertEqual((self.account.state, self.habitica.stats["gp"]), ("on", 1))

    def test_habitica_is_down_for_an_hour(self):
        item = self.make_linked()
        self.habitica.is_down = True
        self.complete(MILK)
        self.make_task(BREAD, "Bread")
        for _round in range(12):
            self.set_time(self.now + 300)
            self.sync()
        self.assertEqual(self.account.state, "unreachable")
        self.habitica.is_down = False
        self.sync()
        self.assertEqual(self.account.state, "on")
        self.assertTrue(item["completed"])
        self.assertEqual(self.texts(), ["Bread"])

    def test_a_login_that_ended(self):
        self.make_linked()
        self.habitica.next_errors = [401]
        self.sync()
        self.assertEqual(self.account.state, "refused")
        self.assertEqual(self.send_recent(), [])

    def test_an_account_that_was_reset(self):
        for number in range(100, 120):
            self.make_task(make_id(number), f"Task {number}")
        self.sync()
        self.habitica.items.clear()
        self.sync()
        self.assertEqual((self.account.state, self.account.missing_count), ("asks", 20))
        self.assertEqual(len(self.titles()), 20)

        self.call_ok("POST", "/v1/habitica/missing", {"action": "send_again"})
        self.sync()
        self.assertEqual(len(self.habitica.items), 20)
        self.assertEqual(self.account.state, "on")

        self.habitica.items.clear()
        self.sync()
        self.call_ok("POST", "/v1/habitica/missing", {"action": "delete"})
        self.sync()
        self.assertEqual((self.titles(), self.account.state), ([], "on"))

    def test_ten_deleted_tasks_are_no_question(self):
        for number in range(100, 110):
            self.make_task(make_id(number), f"Task {number}")
        self.sync()
        self.habitica.items.clear()
        self.sync()
        self.assertEqual((self.account.state, self.titles()), ("on", []))

    def test_no_room(self):
        self.habitica.add("Tea")
        with unittest.mock.patch("kevintasks.store.tasks.MOST_TASKS", 0):
            self.sync()
        self.assertEqual(
            self.call_ok("GET", "/v1/habitica", schema="Habitica")["not_copied"],
            [{"title": "Tea", "reason": "There is no room for more tasks here."}])
        self.sync()
        self.assertEqual((self.titles(), self.account.not_copied), (["Tea"], ()))

    def test_disconnecting_during_a_round(self):
        for number in range(100, 103):
            self.make_linked(make_id(number), f"Task {number}")
        for number in range(100, 103):
            self.change(make_id(number), notes="New")

        def disconnect(_seconds):
            self.service.services.habitica_accounts.remove(self.user_id)

        self.person_syncer._pause = disconnect
        self.sync()
        self.assertIsNone(self.account)
        notes = [item["notes"] for item in self.habitica.items.values()]
        self.assertEqual(notes.count("New"), 1)


class FirstRoundTest(HabiticaTestCase):
    def test_the_same_title_on_both_sides(self):
        milk = self.habitica.add("Milk", notes="One")
        self.habitica.add("Bread")
        self.habitica.add("Bread")
        self.make_task(MILK, "Milk", notes="Two")
        self.make_task(BREAD, "Bread")
        self.connect()
        person_syncer = PersonSyncer(self.user_id, self.service.services, lambda _seconds: None)
        person_syncer.run_round()
        self.assertEqual(milk["notes"], "Two")
        texts = sorted(item["text"] for item in self.habitica.items.values())
        self.assertEqual(texts, ["Bread", "Bread", "Bread", "Milk"])
        self.assertEqual(len(self.group()), 4)
        self.habitica.calls.clear()
        person_syncer.run_round()
        self.assertEqual(self.habitica.calls, READS)


class DisconnectTest(SyncTestCase):
    def test_what_came_from_here_goes(self):
        self.make_linked()
        self.habitica.add("Tea")
        self.sync()
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": True})
        self.sync()
        self.assertEqual(self.texts(), ["Tea"])
        self.assertEqual(sorted(self.titles()), ["Milk", "Tea"])
        self.assertIsNone(self.account)

    def test_what_the_person_made_there_stays(self):
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": False})
        self.make_task(MILK, "Milk")
        self.habitica.add("Milk")
        tea = self.habitica.add("Tea")
        self.connect()
        self.sync()
        self.complete(tea["id"])
        self.sync()
        self.delete(tea["id"])
        self.sync()
        self.habitica.untick(tea)
        self.sync()
        self.assertEqual(sorted(self.titles()), ["Milk", "Tea"])
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": True})
        self.sync()
        self.assertEqual(self.texts(), ["Milk", "Tea"])

    def test_connecting_again_meanwhile_keeps_the_rest(self):
        self.make_linked()
        self.make_linked(BREAD, "Bread")
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": True})

        def connect_again(_method, _path):
            self.habitica.before_call = None
            self.connect()

        self.habitica.before_call = connect_again
        self.sync()
        self.assertEqual(len(self.texts()), 1)
        self.assertEqual(self.account.state, "on")
        self.sync()
        self.assertEqual(self.account.state, "on")


class ThreadTest(HabiticaTestCase):
    """The real threads, with a Habitica that takes its time."""

    def setUp(self):
        super().setUp()
        services = self.service.services
        services.habitica_syncer = HabiticaSyncer(services)
        self.addCleanup(services.habitica_syncer.stop)

    def wait_for(self, is_done):
        """Waits until something is done on another thread."""
        give_up_at = time.monotonic() + 10
        while not is_done():
            self.assertLess(time.monotonic(), give_up_at, "It took too long")
            time.sleep(0.01)

    def find_account(self):
        return self.service.services.habitica_accounts.find(self.user_id)

    def test_changes_go_out_by_themselves(self):
        self.connect()
        self.wait_for(lambda: self.find_account().last_sync_at is not None)
        self.make_task(MILK, "Milk")
        self.wait_for(lambda: self.habitica.items)
        self.complete(MILK)
        [item] = self.habitica.items.values()
        self.wait_for(lambda: item["completed"])

    def test_the_app_never_waits_for_habitica(self):
        can_answer = threading.Event()
        self.connect()
        self.wait_for(lambda: self.find_account().last_sync_at is not None)
        self.habitica.before_call = lambda _method, _path: can_answer.wait(10)
        started_at = time.monotonic()
        self.make_task(MILK, "Milk")
        self.complete(MILK)
        self.assertLess(time.monotonic() - started_at, 2)
        self.assertEqual(self.habitica.items, {})
        can_answer.set()

    def test_the_thread_ends_with_the_account(self):
        self.connect()
        syncer = self.service.services.habitica_syncer
        person_syncer = syncer._by_user_id[self.user_id]
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": True})
        self.wait_for(lambda: not person_syncer.is_alive())
        self.assertIsNone(self.find_account())


if __name__ == "__main__":
    unittest.main()
