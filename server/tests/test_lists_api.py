"""Tests for the calls about lists."""

import unittest
import uuid

from kevintasks.store import lists
from tests.service_for_tests import ALEX, SAM
from tests.test_api import ApiTestCase

GROCERIES_ID = "11111111-1111-4111-8111-111111111111"
WORK_ID = "22222222-2222-4222-8222-222222222222"


class ListsTestCase(ApiTestCase):
    """Alex and Sam have both used the app before."""

    def setUp(self):
        super().setUp()
        self.call_ok("GET", "/v1/me")
        self.call_ok("GET", "/v1/me", token="sam")

    def everything(self, user_id=ALEX.id):
        """Returns what the store has for a person."""
        return self.service.services.lists.everything(user_id)

    def titles(self):
        return [task_list.title for task_list in self.everything()]

    def make_list(self, list_id=GROCERIES_ID, title="Groceries", token="alex"):
        return self.call_ok("POST", "/v1/lists", {"id": list_id, "title": title}, schema="List", token=token)


class ListsTest(ListsTestCase):
    def test_everyone_starts_with_a_default_list(self):
        [default_list] = self.everything()
        self.assertEqual((default_list.title, default_list.is_default), ("My Tasks", True))
        self.call_ok("GET", "/v1/me")
        self.assertEqual(self.everything(), [default_list])

    def test_a_new_list_is_last(self):
        self.make_list(title=" Groceries ")
        self.make_list(WORK_ID, "Work")
        self.assertEqual(self.titles(), ["My Tasks", "Groceries", "Work"])

    def test_a_list_can_be_renamed_and_sorted(self):
        self.make_list()
        path = f"/v1/lists/{GROCERIES_ID}"
        self.call_ok("PATCH", path, {"title": "Food"})
        changed = self.call_ok("PATCH", path, {"sort": "date"}, schema="List")
        self.assertEqual((changed["title"], changed["sort"], changed["revision"]), ("Food", "date", 3))

    def test_a_list_can_be_kept_out_of_habitica(self):
        self.assertIs(self.make_list()["is_in_habitica"], True)
        path = f"/v1/lists/{GROCERIES_ID}"
        self.assertIs(self.call_ok("PATCH", path, {"is_in_habitica": False})["is_in_habitica"], False)
        self.assertIs(self.call_ok("PATCH", path, {"title": "Food"})["is_in_habitica"], False)

    def test_the_list_for_new_tasks_from_habitica_stays_in_it(self):
        self.make_list()
        with self.service.database.transaction():
            self.service.database.execute(
                "INSERT INTO habitica_accounts VALUES (?, 'on', ?, '2027-01-04', NULL, NULL, x'')",
                (ALEX.id, GROCERIES_ID))
        path = f"/v1/lists/{GROCERIES_ID}"
        for method, body in (("PATCH", {"is_in_habitica": False}), ("DELETE", None)):
            with self.subTest(method=method):
                status, answer = self.service.call(method, path, body)
                self.assertEqual((status, answer["code"]), (409, "habitica_list"))
        self.call_ok("PATCH", path, {"title": "Food"})

    def test_making_the_same_list_again_changes_nothing(self):
        self.make_list()
        self.assertEqual(self.make_list(title="Other")["title"], "Groceries")
        status, _answer = self.service.call("POST", "/v1/lists", {"id": GROCERIES_ID, "title": "x"})
        self.assertEqual(status, 200)

    def test_a_person_without_lists_gets_one(self):
        with self.service.database.transaction():
            self.service.database.execute("DELETE FROM lists")
        self.call_ok("GET", "/v1/me")
        [default_list] = self.everything()
        self.assertTrue(default_list.is_default)

    def test_the_default_list_stays(self):
        [default_list] = self.everything()
        self.assert_refused(409, "DELETE", f"/v1/lists/{default_list.id}", code="default_list")

    def test_deleting_a_list_deletes_its_tasks(self):
        self.make_list()
        self.service.database.execute(
            "INSERT INTO tasks (id, owner_id, list_id, position, revision, data) VALUES ('t', ?, ?, 1, 1, '')",
            (ALEX.id, GROCERIES_ID))
        self.call_ok("DELETE", f"/v1/lists/{GROCERIES_ID}", schema="Done")
        self.assertEqual(self.titles(), ["My Tasks"])
        self.assertEqual(self.service.database.rows("SELECT id FROM tasks"), [])

    def test_two_people_never_see_each_others_lists(self):
        self.make_list()
        path = f"/v1/lists/{GROCERIES_ID}"
        self.assertEqual(len(self.everything(SAM.id)), 1)
        for method, call_path, body in [
            ("POST", "/v1/lists", {"id": GROCERIES_ID, "title": "Mine"}),
            ("PATCH", path, {"title": "Mine"}),
            ("POST", path + "/move", {"previous_id": None}),
            ("DELETE", path, None),
        ]:
            with self.subTest(method=method, path=call_path):
                self.assert_refused(404, method, call_path, body, token="sam")
        self.assertEqual(self.titles(), ["My Tasks", "Groceries"])

    def test_wrong_values_are_refused(self):
        for body in ({"title": "x"}, {"id": "1", "title": "x"}, {"id": WORK_ID}, {"id": WORK_ID, "title": " "},
                     {"id": WORK_ID, "title": "x" * 201}):
            with self.subTest(body=str(body)[:60]):
                self.assert_refused(400, "POST", "/v1/lists", body)
        self.make_list()
        self.assert_refused(400, "PATCH", f"/v1/lists/{GROCERIES_ID}", {"sort": "size"})

    def test_there_can_be_too_many(self):
        self.addCleanup(setattr, lists, "MOST_LISTS", lists.MOST_LISTS)
        lists.MOST_LISTS = 1
        self.assert_refused(409, "POST", "/v1/lists", {"id": WORK_ID, "title": "Work"}, code="too_many")

    def test_a_title_is_not_readable_in_the_store(self):
        self.make_list()
        [row] = self.service.database.rows("SELECT * FROM lists WHERE id = ?", (GROCERIES_ID,))
        for value in tuple(row):
            self.assertNotIn(b"Groceries", str(value).encode())


class MoveTest(ListsTestCase):
    def move(self, list_id, previous_id):
        return self.call_ok(
            "POST", f"/v1/lists/{list_id}/move", {"previous_id": previous_id}, schema="List")

    def test_to_the_first_place_and_back(self):
        [default_list] = self.everything()
        self.make_list()
        self.move(GROCERIES_ID, None)
        self.assertEqual(self.titles(), ["Groceries", "My Tasks"])
        self.move(GROCERIES_ID, default_list.id)
        self.assertEqual(self.titles(), ["My Tasks", "Groceries"])

    def test_many_moves_into_the_same_gap_keep_the_order(self):
        [default_list] = self.everything()
        list_ids = [str(uuid.UUID(int=number, version=4)) for number in range(1, 21)]
        for number, list_id in enumerate(list_ids):
            self.make_list(list_id, str(number))
        for list_id in list_ids:
            self.move(list_id, default_list.id)
        expected_titles = [str(number) for number in reversed(range(20))]
        self.assertEqual(self.titles(), ["My Tasks", *expected_titles])

    def test_after_a_list_that_is_not_there(self):
        [default_list] = self.everything()
        self.assert_refused(404, "POST", f"/v1/lists/{default_list.id}/move", {"previous_id": WORK_ID})
        self.assert_refused(400, "POST", f"/v1/lists/{default_list.id}/move", {})


if __name__ == "__main__":
    unittest.main()
