"""Tests for the calls about tasks. The rules are those of the design."""

import tempfile
import unittest
import unittest.mock
from pathlib import Path

from kevintasks.models import Task
from kevintasks.store import tasks as task_store
from kevintasks.store.changes import ChangeStore
from kevintasks.store.crypto import Keyring
from kevintasks.store.database import Database
from kevintasks.store.lists import ListStore
from tests.service_for_tests import STORE_KEY, run_housekeeping
from tests.test_lists_api import GROCERIES_ID, ListsTestCase

START = 1_800_000_000
DAY = 24 * 60 * 60


def make_id(number):
    """Returns a UUID that is easy to read in a failed test."""
    return f"00000000-0000-4000-8000-{number:012d}"


MILK, BREAD, TRIP, TICKETS, HOTEL = (make_id(number) for number in range(1, 6))


class TasksTestCase(ListsTestCase):
    """Alex has the default list and Groceries. The clock stands still."""

    def setUp(self):
        super().setUp()
        self.store = self.service.services.tasks
        self.now = START
        self.store.clock = lambda: self.now
        self.list_id = self.everything()[0].id
        self.make_list()

    def make_task(self, task_id=MILK, title="Milk", token="alex", **fields):
        body = {"id": task_id, "list_id": self.list_id, "title": title, **fields}
        return self.call_ok("POST", "/v1/tasks", body, schema="Task", token=token)

    def change(self, task_id, **fields):
        return self.call_ok("PATCH", f"/v1/tasks/{task_id}", fields, schema="Task")

    def act(self, task_id, action, body=None):
        """Makes one of the calls that answer with every task that changed."""
        answer = self.call_ok("POST", f"/v1/tasks/{task_id}/{action}", body, schema="Tasks")
        return {task["id"]: task for task in answer["tasks"]}

    def complete(self, task_id, date=None):
        return self.act(task_id, "complete", {"date": date})

    def delete(self, task_id):
        self.call_ok("DELETE", f"/v1/tasks/{task_id}", schema="Done")

    def move(self, task_id, previous_id=None, parent_id=None, list_id=None):
        body = {"list_id": list_id or self.list_id, "parent_id": parent_id, "previous_id": previous_id}
        return self.call_ok("POST", f"/v1/tasks/{task_id}/move", body, schema="Task")

    def kept(self, task_id):
        """Returns the task as the store has it."""
        return self.store.get(self.user_id, task_id)

    @property
    def user_id(self):
        return "u_alex@example.com"

    def is_open(self, task_id):
        return self.kept(task_id).completed_at is None

    def group(self, list_id=None, parent_id=None):
        """Returns the ids of a group in their order."""
        return [task.id for task in self.store.list_group(list_id or self.list_id, parent_id)]

    def make_trip(self):
        """Makes a task with two subtasks. Tickets comes first."""
        self.make_task(TRIP, "Trip")
        self.make_task(HOTEL, "Hotel", parent_id=TRIP)
        self.make_task(TICKETS, "Tickets", parent_id=TRIP)


class NewTaskTest(TasksTestCase):
    def test_a_task_with_everything(self):
        link = {"url": "https://example.com/a", "title": "A"}
        task = self.make_task(
            notes="Two bottles", links=[link], date="2027-01-04", time="18:00", deadline="2027-01-08",
            difficulty="hard", starred=True, tags=["Wall"])
        self.assertEqual(task, {
            "id": MILK, "list_id": self.list_id, "parent_id": None, "position": 1024, "title": "Milk",
            "notes": "Two bottles", "links": [link], "tags": ["Wall"],
            "date": "2027-01-04", "time": "18:00", "deadline": "2027-01-08", "rrule": None, "difficulty": "hard",
            "starred_at": "2027-01-15T08:00:00Z",
            "completed_at": None, "revision": 1})

    def test_a_task_is_easy_until_the_person_says_otherwise(self):
        self.assertEqual(self.make_task()["difficulty"], "easy")
        self.assertEqual(self.change(MILK, difficulty="trivial")["difficulty"], "trivial")
        self.assert_refused(400, "PATCH", f"/v1/tasks/{MILK}", {"difficulty": "impossible"})

    def test_tags_replace_the_old_ones(self):
        self.assertEqual(self.make_task()["tags"], [])
        self.assertEqual(self.change(MILK, tags=[" Wall ", "Shop", "wall"])["tags"], ["Wall", "Shop"])
        self.assertEqual(self.change(MILK, title="Oat milk")["tags"], ["Wall", "Shop"])
        self.assertEqual(self.change(MILK, tags=[])["tags"], [])

    def test_new_tasks_go_on_top(self):
        self.make_task(MILK)
        self.make_task(BREAD)
        self.assertEqual(self.group(), [BREAD, MILK])

    def test_making_the_same_task_again_changes_nothing(self):
        first = self.make_task()
        body = {"id": MILK, "list_id": self.list_id, "title": "Other"}
        self.assertEqual(self.service.call("POST", "/v1/tasks", body), (200, first))

    def test_the_id_of_somebody_elses_task(self):
        self.make_task()
        [sams_list] = self.service.services.lists.everything("u_sam@example.com")
        body = {"id": MILK, "list_id": sams_list.id, "title": "Mine"}
        self.assert_refused(404, "POST", "/v1/tasks", body, token="sam")

    def test_wrong_fields_are_refused(self):
        for fields in (
                {"title": "x" * 1025}, {"title": None}, {"notes": "x" * 8193}, {"date": "2027-1-4"},
                {"date": "2027-02-30"}, {"date": "0001-01-01"}, {"time": "9:00", "date": "2027-01-04"},
                {"deadline": "soon"}, {"starred": 1}, {"links": [{"url": "javascript:alert(1)", "title": ""}]},
                {"links": [{"url": "https://example.com"}]}, {"links": ["https://example.com"]},
                {"links": [{"url": "https://e.com", "title": ""}] * 21}, {"parent_id": "x"}, {"id": "x"},
                {"tags": "Wall"}, {"tags": [" "]}, {"tags": ["x" * 51]}, {"tags": ["x"] * 21},
                {"rrule": "FREQ=HOURLY", "date": "2027-01-04"}):
            with self.subTest(fields=str(fields)[:60]):
                body = {"id": MILK, "list_id": self.list_id, "title": "Milk", **fields}
                self.assert_refused(400, "POST", "/v1/tasks", body)

    def test_a_list_or_parent_that_is_not_there(self):
        body = {"id": MILK, "list_id": make_id(99), "title": "Milk"}
        self.assert_refused(404, "POST", "/v1/tasks", body)
        self.assert_refused(404, "POST", "/v1/tasks", {**body, "list_id": self.list_id, "parent_id": make_id(98)})

    def test_too_deep(self):
        self.make_trip()
        body = {"id": MILK, "list_id": self.list_id, "title": "Milk", "parent_id": TICKETS}
        self.assert_refused(409, "POST", "/v1/tasks", body, code="too_deep")

    def test_needs_date(self):
        body = {"id": MILK, "list_id": self.list_id, "title": "Milk", "time": "18:00"}
        self.assert_refused(409, "POST", "/v1/tasks", body, code="needs_date")

    def test_too_many(self):
        for limit in ("MOST_TASKS", "MOST_OPEN_TASKS_IN_LIST"):
            with self.subTest(limit=limit), unittest.mock.patch.object(task_store, limit, 0):
                body = {"id": MILK, "list_id": self.list_id, "title": "Milk"}
                self.assert_refused(409, "POST", "/v1/tasks", body, code="too_many")

    def test_too_many_with_the_subtasks_that_come_along(self):
        self.make_trip()
        body = {"list_id": GROCERIES_ID, "parent_id": None, "previous_id": None}
        with unittest.mock.patch.object(task_store, "MOST_OPEN_TASKS_IN_LIST", 2):
            self.assert_refused(409, "POST", f"/v1/tasks/{TRIP}/move", body, code="too_many")
            self.delete(TRIP)
            self.assert_refused(409, "POST", f"/v1/tasks/{TRIP}/restore", code="too_many")
        self.act(TRIP, "restore")
        self.move(TRIP, list_id=GROCERIES_ID)

    def test_a_finished_task_goes_into_a_list_that_is_too_long(self):
        self.make_task(TRIP, list_id=GROCERIES_ID)
        self.make_task()
        self.complete(MILK)
        with unittest.mock.patch.object(task_store, "MOST_OPEN_TASKS_IN_LIST", 0):
            self.assertEqual(self.move(MILK, list_id=GROCERIES_ID)["list_id"], GROCERIES_ID)
            self.delete(MILK)
            self.act(MILK, "restore")
        self.assertFalse(self.is_open(MILK))

    def test_a_new_subtask_opens_its_finished_parent(self):
        self.make_task(TRIP)
        self.complete(TRIP)
        subtask = self.make_task(TICKETS, parent_id=TRIP, list_id=GROCERIES_ID)
        self.assertEqual(subtask["list_id"], self.list_id)
        self.assertTrue(self.is_open(TRIP))


class RulesForChangesTest(TasksTestCase):
    def test_rule_1_the_last_change_to_a_field_wins(self):
        self.make_task(notes="Two")
        self.change(MILK, title="Oat milk")
        task = self.change(MILK, notes="Three")
        self.assertEqual((task["title"], task["notes"], task["revision"]), ("Oat milk", "Three", 3))

    def test_rule_1_a_change_is_checked_as_the_task_would_be_afterwards(self):
        self.make_task(date="2027-01-04", time="18:00")
        self.assert_refused(409, "PATCH", f"/v1/tasks/{MILK}", {"date": None}, code="needs_date")
        task = self.change(MILK, date=None, time=None)
        self.assertEqual((task["date"], task["time"]), (None, None))
        self.assert_refused(409, "PATCH", f"/v1/tasks/{MILK}", {"time": "18:00"}, code="needs_date")

    def test_rule_1_a_star_keeps_its_moment(self):
        self.make_task(starred=True)
        self.now += 60
        self.assertEqual(self.change(MILK, starred=True)["starred_at"], "2027-01-15T08:00:00Z")
        self.assertIsNone(self.change(MILK, starred=False)["starred_at"])
        self.assertEqual(self.change(MILK, starred=True)["starred_at"], "2027-01-15T08:01:00Z")

    def test_rule_2_a_deleted_task_is_not_found(self):
        self.make_task()
        self.delete(MILK)
        path = f"/v1/tasks/{MILK}"
        for method, call_path, body in [
            ("PATCH", path, {"title": "x"}), ("DELETE", path, None), ("POST", path + "/complete", {"date": None}),
            ("POST", path + "/reopen", None),
            ("POST", path + "/move", {"list_id": self.list_id, "parent_id": None, "previous_id": None}),
            ("POST", "/v1/tasks", {"id": MILK, "list_id": self.list_id, "title": "Milk"}),
        ]:
            with self.subTest(method=method, path=call_path):
                self.assert_refused(404, method, call_path, body)

    def test_rule_3_finishing_a_task_finishes_its_open_subtasks(self):
        self.make_trip()
        self.complete(HOTEL)
        self.now += 60
        self.assertEqual(set(self.complete(TRIP)), {TRIP, TICKETS})
        self.assertEqual(self.kept(TRIP).completed_at, self.kept(TICKETS).completed_at)
        self.assertEqual(set(self.act(TRIP, "reopen")), {TRIP, TICKETS})
        self.assertFalse(self.is_open(HOTEL))

    def test_rule_3_finishing_twice_changes_nothing(self):
        self.make_task()
        first = self.complete(MILK)
        self.now += 60
        self.assertEqual(self.complete(MILK), first)
        self.act(MILK, "reopen")
        self.assertEqual(self.act(MILK, "reopen")[MILK]["revision"], 3)

    def test_rule_4_reopening_a_subtask_reopens_its_parent(self):
        self.make_trip()
        self.complete(TRIP)
        self.assertEqual(set(self.act(TICKETS, "reopen")), {TRIP, TICKETS})
        self.assertFalse(self.is_open(HOTEL))

    def test_rule_5_deleting_and_restoring_takes_the_subtasks_along(self):
        self.make_trip()
        self.delete(HOTEL)
        self.now += 60
        self.delete(TRIP)
        self.assertEqual(self.group(), [])
        self.assertEqual(set(self.act(TRIP, "restore")), {TRIP, TICKETS})
        self.assertEqual(self.group(parent_id=TRIP), [TICKETS])
        self.assertEqual(set(self.act(TRIP, "restore")), {TRIP})

    def test_rule_5_a_subtask_comes_back_only_under_its_parent(self):
        self.make_trip()
        self.delete(TICKETS)
        self.now += 60
        self.complete(TRIP)
        self.act(TICKETS, "restore")
        self.assertTrue(self.is_open(TRIP))
        self.delete(TRIP)
        self.assert_refused(404, "POST", f"/v1/tasks/{TICKETS}/restore")

    def test_rule_6_moving_to_another_list_takes_the_subtasks_along(self):
        self.make_trip()
        moved = self.move(TRIP, list_id=GROCERIES_ID)
        self.assertEqual(moved["list_id"], GROCERIES_ID)
        self.assertEqual(self.kept(TICKETS).list_id, GROCERIES_ID)
        self.assertEqual(self.group(GROCERIES_ID, TRIP), [TICKETS, HOTEL])

    def test_rule_6_a_deleted_subtask_comes_back_in_the_new_list_of_its_parent(self):
        self.make_trip()
        self.delete(TICKETS)
        self.move(TRIP, list_id=GROCERIES_ID)
        self.act(TICKETS, "restore")
        self.assertEqual(self.group(GROCERIES_ID, TRIP), [TICKETS, HOTEL])

    def test_rule_7_sending_a_write_twice_does_it_once(self):
        self.make_task()
        headers = {"Idempotency-Key": "k1"}
        path = f"/v1/tasks/{MILK}"
        first = self.service.call("PATCH", path, {"title": "Oat milk"}, headers=headers)
        self.change(MILK, title="Soy milk")
        self.assertEqual(self.service.call("PATCH", path, {"title": "Oat milk"}, headers=headers), first)
        self.assertEqual(self.kept(MILK).title, "Soy milk")


class MoveTest(TasksTestCase):
    def test_among_other_tasks(self):
        for task_id in (TRIP, BREAD, MILK):
            self.make_task(task_id)
        self.move(MILK, previous_id=BREAD)
        self.assertEqual(self.group(), [BREAD, MILK, TRIP])
        self.move(TRIP)
        self.assertEqual(self.group(), [TRIP, BREAD, MILK])

    def test_many_moves_into_the_same_gap_keep_the_order(self):
        task_ids = [make_id(number) for number in range(10, 30)]
        for task_id in task_ids:
            self.make_task(task_id)
        self.make_task(MILK)
        for task_id in task_ids:
            self.move(task_id, previous_id=MILK)
        self.assertEqual(self.group(), [MILK, *reversed(task_ids)])

    def test_under_a_parent_and_out_again(self):
        self.make_trip()
        self.make_task(MILK)
        self.move(MILK, parent_id=TRIP, previous_id=TICKETS)
        self.assertEqual(self.group(parent_id=TRIP), [TICKETS, MILK, HOTEL])
        self.move(MILK, previous_id=TRIP)
        self.assertEqual(self.group(), [TRIP, MILK])

    def test_an_open_task_opens_its_new_parent(self):
        self.make_task(TRIP)
        self.make_task(MILK)
        self.complete(TRIP)
        self.move(MILK, parent_id=TRIP)
        self.assertTrue(self.is_open(TRIP))

    def test_a_parent_that_a_task_can_not_have(self):
        self.make_trip()
        self.make_task(MILK)
        for task_id, parent_id in [(MILK, TICKETS), (TRIP, MILK), (MILK, MILK)]:
            with self.subTest(task_id=task_id, parent_id=parent_id):
                body = {"list_id": self.list_id, "parent_id": parent_id, "previous_id": None}
                self.assert_refused(409, "POST", f"/v1/tasks/{task_id}/move", body, code="too_deep")

    def test_after_a_task_of_another_group(self):
        self.make_trip()
        self.make_task(MILK)
        body = {"list_id": self.list_id, "parent_id": None, "previous_id": TICKETS}
        self.assert_refused(404, "POST", f"/v1/tasks/{MILK}/move", body)


class CompletedTest(TasksTestCase):
    def list_completed(self, before=None):
        path = f"/v1/completed?list_id={self.list_id}"
        if before is not None:
            path += f"&before={before}"
        return self.call_ok("GET", path, schema="Completed")

    def test_pages_with_the_last_one_first(self):
        task_ids = [make_id(number) for number in range(10, 15)]
        for index, task_id in enumerate(task_ids):
            self.make_task(task_id)
            # Two of them are finished in the same second.
            self.now = START + index // 2
            self.complete(task_id)
        self.make_task(MILK)
        found_ids = []
        with unittest.mock.patch.object(task_store, "COMPLETED_PER_PAGE", 2):
            page = self.list_completed()
            while page["next_before"] is not None:
                found_ids += [task["id"] for task in page["tasks"]]
                page = self.list_completed(page["next_before"])
        found_ids += [task["id"] for task in page["tasks"]]
        self.assertEqual(found_ids, list(reversed(task_ids)))

    def test_wrong_pages_are_refused(self):
        for before in ("x", f"x.{MILK}", "5.x", "5"):
            with self.subTest(before=before):
                self.assert_refused(400, "GET", f"/v1/completed?list_id={self.list_id}&before={before}")
        self.assert_refused(404, "GET", f"/v1/completed?list_id={make_id(99)}")

    def test_clearing_deletes_the_finished_ones_only(self):
        self.make_trip()
        self.make_task(MILK)
        self.complete(MILK)
        self.complete(HOTEL)
        answer = self.call_ok("POST", f"/v1/lists/{self.list_id}/clear-completed", schema="Cleared")
        self.assertEqual(answer, {"deleted_count": 2})
        self.assertEqual(self.group(), [TRIP])
        self.assertEqual(self.group(parent_id=TRIP), [TICKETS])
        self.act(MILK, "restore")
        self.assertFalse(self.is_open(MILK))


class PrivacyTest(TasksTestCase):
    def test_nobody_else_sees_or_changes_a_task(self):
        self.make_task()
        self.complete(MILK)
        path = f"/v1/tasks/{MILK}"
        for method, call_path, body in [
            ("PATCH", path, {"title": "x"}), ("DELETE", path, None), ("POST", path + "/complete", {"date": None}),
            ("POST", path + "/reopen", None), ("POST", path + "/restore", None),
            ("POST", path + "/move", {"list_id": self.list_id, "parent_id": None, "previous_id": None}),
            ("GET", f"/v1/completed?list_id={self.list_id}", None),
            ("POST", f"/v1/lists/{self.list_id}/clear-completed", None),
        ]:
            with self.subTest(method=method, path=call_path):
                self.assert_refused(404, method, call_path, body, token="sam")
        self.assertEqual(self.kept(MILK).title, "Milk")

    def test_a_task_can_not_go_to_somebody_elses_list(self):
        self.make_task()
        [sams_list] = self.service.services.lists.everything("u_sam@example.com")
        body = {"list_id": sams_list.id, "parent_id": None, "previous_id": None}
        self.assert_refused(404, "POST", f"/v1/tasks/{MILK}/move", body)


class HousekeepingTest(TasksTestCase):
    def test_a_deleted_task_is_gone_after_30_days(self):
        self.make_task()
        self.delete(MILK)
        self.now += 30 * DAY
        run_housekeeping(self.service)
        self.act(MILK, "restore")
        self.delete(MILK)
        self.now += 30 * DAY + 1
        run_housekeeping(self.service)
        self.assert_refused(404, "POST", f"/v1/tasks/{MILK}/restore")


class OldTaskTest(TasksTestCase):
    def test_a_task_from_before_there_were_tags(self):
        self.make_task(MILK, "Milk")
        database = self.service.services.tasks.database
        old_words = {"title": "Milk", "notes": "", "links": []}
        data = database.seal_json(old_words, task_store._data_place(MILK))
        database.execute("UPDATE tasks SET data = ? WHERE id = ?", (data, MILK))
        self.assertEqual(self.kept(MILK).tags, ())


class StoreFileTest(unittest.TestCase):
    def test_no_words_of_a_task_are_in_the_file(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "kevintasks.db"
        database = Database(str(path), Keyring(STORE_KEY))
        self.addCleanup(database.close)
        changes = ChangeStore(database)
        lists = ListStore(database, changes)
        lists.ensure_default("u_1")
        [default_list] = lists.everything("u_1")
        link = {"url": "https://secretlink.example", "title": "Secretname"}
        task_store.TaskStore(database, changes, lists).add(
            "u_1", Task(MILK, default_list.id, title="Secrettitle", notes="Secretnotes", links=(link,),
                        tags=("Secrettag",)))
        for file in path.parent.iterdir():
            content = file.read_bytes()
            for word in (b"Secrettitle", b"Secretnotes", b"secretlink", b"Secretname", b"Secrettag", b"My Tasks"):
                self.assertNotIn(word, content)


if __name__ == "__main__":
    unittest.main()
