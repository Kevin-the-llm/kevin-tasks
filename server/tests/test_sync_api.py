"""Tests for the calls that keep an app up to date, and for safe retries."""

import http.client
import time
import unittest
import unittest.mock
from concurrent.futures import ThreadPoolExecutor

from kevintasks.store import changes
from tests.service_for_tests import run_housekeeping
from tests.test_lists_api import GROCERIES_ID
from tests.test_tasks_api import BREAD, DAY, MILK, TasksTestCase

TASK_PATH = f"/v1/tasks/{MILK}"


class SyncTestCase(TasksTestCase):
    """An app that has seen everything until now."""

    def setUp(self):
        super().setUp()
        self.make_task()
        self.cursor = self.sync(None)["cursor"]

    def sync(self, cursor, token="alex"):
        path = "/v1/sync"
        if cursor is not None:
            path += f"?cursor={cursor}"
        return self.call_ok("GET", path, schema="Changes", token=token)

    def sync_again(self):
        """Asks what is new since the last time."""
        answer = self.sync(self.cursor)
        self.cursor = answer["cursor"]
        self.assertFalse(answer["reset"])
        return answer


class SyncTest(SyncTestCase):
    def test_the_first_time_the_app_starts_from_nothing(self):
        answer = self.sync(None)
        self.assertTrue(answer["reset"])
        self.assertEqual([task_list["title"] for task_list in answer["lists"]], ["My Tasks", "Groceries"])
        self.assertEqual([task["title"] for task in answer["tasks"]], ["Milk"])

    def test_a_new_copy_has_the_open_tasks_and_those_finished_lately(self):
        self.complete(MILK)
        self.now += 90 * DAY
        self.assertEqual(len(self.sync(None)["tasks"]), 1)
        self.now += 1
        self.make_task(BREAD, "Bread")
        self.assertEqual([task["title"] for task in self.sync(None)["tasks"]], ["Bread"])

    def test_nothing_new(self):
        answer = self.sync_again()
        self.assertEqual((answer["task_ids"], answer["list_ids"]), ([], []))

    def test_changed_tasks_come_in_full(self):
        self.make_task(BREAD, "Bread")
        self.change(MILK, title="Oat milk")
        self.change(MILK, notes="Two")
        answer = self.sync_again()
        self.assertEqual(sorted(answer["task_ids"]), [MILK, BREAD])
        self.assertEqual({task["title"] for task in answer["tasks"]}, {"Oat milk", "Bread"})
        self.assertEqual(self.sync_again()["task_ids"], [])

    def test_a_deleted_task_comes_as_its_id_only(self):
        self.delete(MILK)
        answer = self.sync_again()
        self.assertEqual((answer["task_ids"], answer["tasks"]), ([MILK], []))

    def test_a_deleted_list_comes_as_its_id_only(self):
        self.call_ok("DELETE", f"/v1/lists/{GROCERIES_ID}")
        answer = self.sync_again()
        self.assertEqual(answer["list_ids"], [GROCERIES_ID])
        self.assertEqual([task_list["title"] for task_list in answer["lists"]], ["My Tasks"])

    def test_settings_come_every_time(self):
        self.call_ok("PUT", "/v1/settings", {"day_reminder_time": "07:30"})
        cursor = self.cursor
        answer = self.sync_again()
        self.assertGreater(int(answer["cursor"]), int(cursor))
        self.assertEqual(answer["settings"]["day_reminder_time"], "07:30")

    def test_nobody_hears_of_someone_elses_tasks(self):
        first_answer = self.sync(None, token="sam")
        self.assertEqual((first_answer["tasks"], len(first_answer["lists"])), ([], 1))
        self.make_task(BREAD)
        answer = self.sync(first_answer["cursor"], token="sam")
        self.assertEqual((answer["task_ids"], answer["tasks"], answer["list_ids"]), ([], [], []))

    def test_a_cursor_that_does_not_fit_starts_again(self):
        self.assertTrue(self.sync(int(self.cursor) + 100)["reset"])
        self.service.services.changes.clock = lambda: 4_000_000_000
        run_housekeeping(self.service)
        self.assertFalse(self.sync(self.cursor)["reset"])
        self.assertTrue(self.sync(0)["reset"])

    def test_too_many_changes_start_again(self):
        self.make_task(BREAD)
        with unittest.mock.patch.object(changes, "MOST_CHANGES", 0):
            self.assertTrue(self.sync(self.cursor)["reset"])

    def test_wrong_cursors_are_refused(self):
        for query in ("cursor=x", "cursor=-1", "cursor=", "cursor=1&cursor=2"):
            with self.subTest(query=query):
                self.assert_refused(400, "GET", f"/v1/sync?{query}")


class LiveTest(SyncTestCase):
    def open_live(self, last_event_id=None, token="alex"):
        """Opens a live connection. Returns its answer."""
        headers = {"Authorization": "Bearer " + token}
        if last_event_id is not None:
            headers["Last-Event-ID"] = str(last_event_id)
        connection = http.client.HTTPConnection("127.0.0.1", self.service.server.server_port, timeout=10)
        connection.request("GET", "/v1/live", headers=headers)
        response = connection.getresponse()
        # Closing both ends the server's thread at its next write.
        self.addCleanup(response.close)
        self.addCleanup(connection.close)
        return response

    def read_event(self, response):
        """Returns the lines of the next event."""
        lines = []
        while line := response.readline().decode().strip():
            lines.append(line)
        return lines

    def test_a_change_is_told_within_a_second(self):
        response = self.open_live(self.cursor)
        self.assertEqual(response.getheader("Content-Type"), "text/event-stream")
        self.make_task(BREAD)
        changed_at = time.monotonic()
        [event_id, kind, data] = self.read_event(response)
        self.assertLess(time.monotonic() - changed_at, 1)
        self.assertEqual((kind, data), ("event: changed", "data: {}"))
        self.assertEqual(event_id, f"id: {self.sync_again()['cursor']}")

    def test_what_was_missed_comes_first(self):
        self.make_task(BREAD)
        self.assertEqual(self.read_event(self.open_live(self.cursor))[1], "event: changed")

    def test_an_app_that_saw_another_store_is_told_at_once(self):
        event = self.read_event(self.open_live(int(self.cursor) + 1000))
        self.assertEqual(event[:2], [f"id: {self.cursor}", "event: changed"])

    def test_other_people_are_not_told(self):
        self.service.services.keepalive_seconds = 0.2
        response = self.open_live(token="sam")
        self.make_task(BREAD)
        self.assertEqual(self.read_event(response), [": still here"])

    def test_a_revoked_login_ends_the_connection(self):
        self.service.services.keepalive_seconds = 0.05
        response = self.open_live()
        del self.service.auth.people_by_token["alex"]
        self.assertLess(response.read().count(b"still here"), 10)

    def test_one_person_can_not_take_all_connections(self):
        for _number in range(10):
            self.assertEqual(self.open_live().status, 200)
        self.assertEqual(self.open_live().status, 503)
        self.assertEqual(self.open_live(token="sam").status, 200)


class RetryTest(SyncTestCase):
    def call_with_key(self, key, method, path, body=None, token="alex"):
        return self.service.call(method, path, body, token=token, headers={"Idempotency-Key": key})

    def test_a_write_that_is_sent_again_waits_for_the_first(self):
        body = {"title": "Oat milk"}
        with ThreadPoolExecutor() as pool, self.service.database.transaction():
            # Both wait here, as if a third write took long.
            calls = [pool.submit(self.call_with_key, "k1", "PATCH", TASK_PATH, body) for _try in range(2)]
            time.sleep(0.2)
        first_answer, second_answer = [call.result() for call in calls]
        self.assertEqual((first_answer[0], first_answer[1]["revision"]), (200, 2))
        self.assertEqual(second_answer, first_answer)

    def test_a_refused_write_is_tried_anew(self):
        self.assertEqual(self.call_with_key("k1", "PATCH", TASK_PATH, {"date": "x"})[0], 400)
        self.assertEqual(self.call_with_key("k1", "PATCH", TASK_PATH, {"date": "2027-01-04"})[0], 200)

    def test_a_key_belongs_to_one_write(self):
        for title in ("Oat milk", "Soy milk"):
            status, task = self.call_with_key("k1", "PATCH", TASK_PATH, {"title": title})
            self.assertEqual((status, task["title"]), (200, title))

    def test_a_key_belongs_to_one_person(self):
        self.assertEqual(self.call_with_key("k1", "DELETE", TASK_PATH)[0], 200)
        self.assertEqual(self.call_with_key("k1", "DELETE", TASK_PATH, token="sam")[0], 404)

    def test_answers_are_forgotten_after_a_week(self):
        self.call_with_key("k1", "DELETE", TASK_PATH)
        self.service.services.answers.clock = lambda: 4_000_000_000
        run_housekeeping(self.service)
        self.assertIsNone(self.service.database.row("SELECT 1 FROM answers"))

    def test_a_strange_key_is_refused(self):
        self.assertEqual(self.call_with_key("k" * 101, "DELETE", TASK_PATH)[0], 400)


if __name__ == "__main__":
    unittest.main()
