"""Tests for the Habits of a connected account."""

import contextlib
import io
import json
import unittest

from tests.fake_habitica import API_TOKEN
from tests.test_habitica_api import LOGIN, HabiticaTestCase

HABITS = "/v1/habitica/habits"
NO_SUCH_ID = "55555555-5555-4555-8555-555555555555"
CALLS = (
    ("GET", HABITS, None),
    ("POST", HABITS, {"title": "Drink water"}),
    ("PATCH", f"{HABITS}/{NO_SUCH_ID}", {"title": "Drink tea"}),
    ("DELETE", f"{HABITS}/{NO_SUCH_ID}", None),
    ("POST", f"{HABITS}/{NO_SUCH_ID}/score", {"direction": "up"}),
)


class HabitsTest(HabiticaTestCase):
    def list_habits(self):
        return self.call_ok("GET", HABITS, schema="Habits")["habits"]

    def score(self, item, direction):
        path = f"{HABITS}/{item['id']}/score"
        return self.call_ok("POST", path, {"direction": direction}, schema="Habitica")

    def test_they_need_a_connected_account(self):
        for method, path, body in CALLS:
            with self.subTest(method=method, path=path):
                self.assert_refused(404, method, path, body)
        self.assertEqual(self.habitica.calls, [])
        self.service.services.habitica_client = None
        for method, path, body in CALLS:
            with self.subTest(method=method, path=path, client=None):
                self.assert_refused(404, method, path, body)

    def test_only_habits_are_listed(self):
        self.connect()
        self.habitica.add("Tea")
        self.habitica.add("Run", type="daily")
        self.habitica.add("Drink water", type="habit", counterUp=3, down=False)
        self.habitica.add(
            "Take the stairs", type="habit", priority=1.5, frequency="weekly", challenge={"id": "c"})
        [water, stairs] = self.list_habits()
        self.assertEqual(
            (water["title"], water["plus_count"], water["has_minus"], water["is_own"]),
            ("Drink water", 3, False, True))
        self.assertEqual(
            (stairs["resets"], stairs["difficulty"], stairs["is_own"]), ("weekly", "medium", False))

    def test_a_habit_is_made_changed_and_deleted_at_habitica(self):
        self.connect()
        fields = {
            "title": " Drink water ", "notes": "A glass", "has_plus": True, "has_minus": False,
            "resets": "weekly", "difficulty": "hard"}
        habit = self.call_ok("POST", HABITS, fields, schema="Habit")
        item = self.habitica.find_text("Drink water")
        self.assertEqual(
            (item["type"], item["notes"], item["up"], item["down"], item["frequency"], item["priority"]),
            ("habit", "A glass", True, False, "weekly", 2))

        path = f"{HABITS}/{habit['id']}"
        changed = self.call_ok("PATCH", path, {"title": "Drink tea", "has_minus": True}, schema="Habit")
        self.assertEqual((changed["title"], changed["has_minus"]), ("Drink tea", True))
        self.assertEqual((item["text"], item["notes"], item["down"]), ("Drink tea", "A glass", True))

        self.call_ok("DELETE", path, schema="Done")
        self.assertEqual(self.list_habits(), [])
        self.assert_refused(404, "DELETE", path)

    def test_every_tap_counts(self):
        self.connect()
        item = self.habitica.add("Drink water", type="habit")
        self.score(item, "up")
        account = self.score(item, "up")
        self.assertEqual((account["experience"], account["gold"]), (20, 2))
        account = self.score(item, "down")
        self.assertEqual((account["health"], account["gold"]), (48, 2))
        [habit] = self.list_habits()
        self.assertEqual((habit["plus_count"], habit["minus_count"]), (2, 1))
        self.assertEqual(self.call_ok("GET", "/v1/habitica")["health"], 48)

    def test_other_devices_hear_of_the_reward(self):
        self.connect()
        item = self.habitica.add("Drink water", type="habit")
        cursor = self.call_ok("GET", "/v1/sync")["cursor"]
        self.score(item, "up")
        self.assertGreater(self.call_ok("GET", "/v1/sync")["cursor"], cursor)

    def test_wrong_fields(self):
        self.connect()
        for fields in (
                {}, {"title": " "}, {"title": "Tea", "resets": "yearly"},
                {"title": "Tea", "has_plus": "yes"}, {"title": "Tea", "difficulty": "huge"}):
            with self.subTest(fields=fields):
                self.assert_refused(400, "POST", HABITS, fields)
        self.assert_refused(400, "POST", f"{HABITS}/{NO_SUCH_ID}/score", {"direction": "left"})
        self.assertEqual(self.habitica.items, {})

    def test_a_habit_that_is_gone(self):
        self.connect()
        for method, path, body in CALLS[2:]:
            with self.subTest(method=method, path=path):
                self.assert_refused(404, method, path, body)

    def test_other_tasks_are_left_alone(self):
        self.connect()
        for kind in ("todo", "daily"):
            item = self.habitica.add("Tea", type=kind)
            before = dict(item)
            for method, path, body in CALLS[2:]:
                with self.subTest(kind=kind, method=method, path=path):
                    self.assert_refused(404, method, path.replace(NO_SUCH_ID, item["id"]), body)
            self.assertEqual(self.habitica.items[item["id"]], before)

    def test_a_habit_of_a_challenge_can_only_be_scored(self):
        self.connect()
        item = self.habitica.add("Take the stairs", type="habit", challenge={"id": "c"})
        path = f"{HABITS}/{item['id']}"
        self.assert_refused(409, "PATCH", path, {"title": "Tea"}, code="shared_habit")
        self.assert_refused(409, "DELETE", path, code="shared_habit")
        self.score(item, "up")
        self.assertEqual((item["text"], item["counterUp"]), ("Take the stairs", 1))

    def test_a_tap_on_a_known_habit_is_one_call(self):
        self.connect()
        item = self.habitica.add("Drink water", type="habit")
        self.list_habits()
        self.habitica.calls.clear()
        self.score(item, "up")
        self.assertEqual(self.habitica.calls, [("POST", f"/tasks/{item['id']}/score/up")])

    def test_problems_of_habitica(self):
        self.connect()
        item = self.habitica.add("Drink water", type="habit")
        path = f"{HABITS}/{item['id']}/score"
        self.list_habits()
        # The second one answers the question whether the login is still right.
        self.habitica.next_errors = [401, 401]
        self.assert_refused(400, "POST", path, {"direction": "up"}, code="habitica_refused")
        self.habitica.is_down = True
        self.assert_refused(502, "POST", path, {"direction": "up"}, code="habitica_down")
        self.assert_refused(502, "GET", HABITS, code="habitica_down")
        self.assertEqual(item["counterUp"], 0)

    def test_nobody_waits_long_for_room_under_the_limit(self):
        self.connect()
        # Connecting was the first of 20 calls.
        for _call in range(19):
            self.service.services.habitica_client.read_user(LOGIN)
        self.assert_refused(502, "GET", HABITS, code="habitica_down")
        self.assertEqual(self.clock.seconds, 1000)

    def test_the_words_of_a_habit_are_in_no_log(self):
        self.connect()
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            self.call_ok("POST", HABITS, {"title": "Drink water"})
            answer = json.dumps(self.list_habits())
        self.assertIn("/v1/habitica/habits", output.getvalue())
        for secret in ("Drink water", API_TOKEN):
            self.assertNotIn(secret, output.getvalue())
        self.assertNotIn(API_TOKEN, answer)


if __name__ == "__main__":
    unittest.main()
