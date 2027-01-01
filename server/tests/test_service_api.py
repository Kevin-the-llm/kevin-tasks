"""Tests for the calls that Kevin's other services make."""

import unittest

from tests.test_lists_api import GROCERIES_ID
from tests.test_tasks_api import BREAD, DAY, MILK, TICKETS, TRIP, TasksTestCase, make_id

SECRET = "made-up-service-secret"
TASKS = "/v1/service/tasks"
WEEK = f"{TASKS}?from=2027-01-15&to=2027-01-21"
TODAY = "2027-01-15"
YESTERDAY = "2027-01-14"


class ServiceApiTest(TasksTestCase):
    """The clock stands at 2027-01-15 in Paris."""

    def setUp(self):
        super().setUp()
        self.service.services.service_secret = SECRET

    def ask(self, method, path, body=None, email="alex@example.com", secret=SECRET, key="key-1"):
        """Makes one call as another service. Returns the status and the answer."""
        headers = {"X-MCP-Secret": secret, "X-User-Email": email}
        if key:
            headers["Idempotency-Key"] = key
        return self.service.call(method, path, body, token=None, headers=headers)

    def titles(self, path, email="alex@example.com"):
        status, answer = self.ask("GET", path, email=email)
        self.assertEqual(status, 200, answer)
        return [task["title"] for task in answer["tasks"]]

    def test_the_tasks_of_some_days(self):
        self.make_task(MILK, "Milk", date=TODAY, time="18:00")
        self.make_task(BREAD, "Bread", date=TODAY, deadline="2027-01-20")
        self.make_task(TRIP, "Trip", date="2027-01-22")
        self.make_task(make_id(8), "No date")
        self.make_task(make_id(9), "Finished", date=TODAY)
        self.complete(make_id(9))
        status, answer = self.ask("GET", WEEK)
        self.assertEqual(status, 200)
        self.assertEqual(answer["tasks"], [
            {"id": BREAD, "title": "Bread", "links": [], "list_title": "My Tasks", "is_default_list": True,
             "date": TODAY, "time": None, "deadline": "2027-01-20", "tags": [], "rrule": None,
             "completed_at": None},
            {"id": MILK, "title": "Milk", "links": [], "list_title": "My Tasks", "is_default_list": True,
             "date": TODAY, "time": "18:00", "deadline": None, "tags": [], "rrule": None,
             "completed_at": None},
        ])

    def test_late_tasks_go_by_the_day_where_the_person_is(self):
        self.make_task(MILK, "Milk", date=YESTERDAY)
        self.make_task(BREAD, "Bread", date=TODAY)
        self.assertEqual(self.titles(f"{TASKS}?late=true"), ["Milk"])
        self.now += DAY
        self.assertEqual(self.titles(f"{TASKS}?late=true"), ["Milk", "Bread"])

    def test_days_that_make_no_sense_are_refused(self):
        for query in ("", "?from=2027-01-01", "?from=2027-01-02&to=2027-01-01", "?late=false",
                      "?from=2027-01-01&to=2027-03-05", "?late=true&from=2027-01-01",
                      "?open=false", "?open=true&late=true", "?open=true&finished_since=2027-01-01T00:00:00Z",
                      "?finished_since=2027-01-01"):
            with self.subTest(query=query):
                self.assertEqual(self.ask("GET", TASKS + query)[0], 400)

    def test_a_new_task_goes_into_the_default_list_once(self):
        body = {"title": "Oat milk", "date": TODAY, "time": "09:00", "notes": "Two"}
        status, task = self.ask("POST", TASKS, body)
        self.assertEqual(status, 201)
        self.assertEqual((task["list_id"], task["title"], task["time"]), (self.list_id, "Oat milk", "09:00"))
        self.assertEqual(self.ask("POST", TASKS, body), (201, task))
        self.assertEqual(self.group(), [task["id"]])

        self.assertEqual(self.ask("DELETE", f"{TASKS}/{task['id']}", key="key-2")[0], 200)
        self.assertEqual(self.group(), [])

    def test_a_new_task_can_link_to_an_email(self):
        links = [{"url": "https://mail.example.com/#/email/m_1", "title": "Email from Dana"}]
        status, task = self.ask("POST", TASKS, {"title": "School form", "links": links})
        self.assertEqual((status, task["links"]), (201, links))
        _status, answer = self.ask("GET", f"{TASKS}?open=true")
        self.assertEqual(answer["tasks"][0]["links"], links)
        body = {"title": "School form", "links": [{"url": "javascript:alert(1)", "title": ""}]}
        self.assertEqual(self.ask("POST", TASKS, body, key="key-2")[0], 400)

    def test_a_new_task_can_repeat(self):
        rule = "FREQ=WEEKLY;BYDAY=FR"
        body = {"title": "Trash", "date": TODAY, "time": "17:00", "rrule": rule}
        status, task = self.ask("POST", TASKS, body)
        self.assertEqual((status, task["rrule"]), (201, rule))
        listed = self.ask("GET", WEEK)[1]["tasks"]
        self.assertEqual([(found["date"], found["rrule"]) for found in listed], [(TODAY, rule)])
        path = f"{TASKS}/{task['id']}/complete"
        self.assertEqual(self.ask("POST", path, {"date": TODAY}, key="key-2")[0], 200)
        self.assertEqual(self.kept(task["id"]).date, "2027-01-22")

    def test_a_repeat_rule_that_makes_no_sense_is_refused(self):
        for rule in ("every Friday", "FREQ=HOURLY", "FREQ=WEEKLY;BYDAY=1FR", ""):
            with self.subTest(rule=rule):
                body = {"title": "Trash", "date": TODAY, "rrule": rule}
                self.assertEqual(self.ask("POST", TASKS, body)[0], 400)
        self.assertEqual(self.ask("POST", TASKS, {"title": "Trash", "rrule": "FREQ=DAILY"})[0], 409)

    def test_all_open_tasks_come_with_or_without_a_date(self):
        self.make_task(MILK, "Milk", list_id=GROCERIES_ID)
        self.make_task(TRIP, "Trip", date=TODAY)
        self.make_task(TICKETS, "Tickets", parent_id=TRIP)
        self.make_task(BREAD, "Bread")
        self.complete(BREAD)
        status, answer = self.ask("GET", f"{TASKS}?open=true")
        self.assertEqual(status, 200)
        found = [(task["title"], task["is_default_list"], task["date"]) for task in answer["tasks"]]
        self.assertEqual(found, [("Trip", True, TODAY), ("Milk", False, None)])

    def test_tasks_that_were_finished_since_a_moment(self):
        self.make_task(MILK, "Milk")
        self.make_task(BREAD, "Bread")
        self.make_task(TRIP, "Trip")
        self.complete(MILK)
        self.now += DAY
        self.complete(BREAD)
        self.assertEqual(self.titles(f"{TASKS}?finished_since=2027-01-16T00:00:00Z"), ["Bread"])
        status, answer = self.ask("GET", f"{TASKS}?finished_since=2027-01-15T00:00:00Z")
        self.assertEqual(status, 200)
        self.assertEqual([task["title"] for task in answer["tasks"]], ["Bread", "Milk"])
        self.assertEqual(answer["tasks"][1]["completed_at"], "2027-01-15T08:00:00Z")

    def test_a_new_task_can_name_its_list(self):
        status, first = self.ask("POST", TASKS, {"title": "Shoes", "list_title": "Sam"}, key="key-1")
        self.assertEqual(status, 201)
        status, second = self.ask("POST", TASKS, {"title": "Hat", "list_title": " sam "}, key="key-2")
        self.assertEqual((status, second["list_id"]), (201, first["list_id"]))
        titles = [task_list.title for task_list in self.everything()]
        self.assertEqual(titles, ["My Tasks", "Groceries", "Sam"])
        self.assertEqual(self.ask("POST", TASKS, {"title": "Hat", "list_title": " "}, key="key-3")[0], 400)

    def test_tags_can_be_sent_and_changed(self):
        status, task = self.ask("POST", TASKS, {"title": "Shoes", "date": TODAY, "tags": ["Wall"]})
        self.assertEqual((status, task["tags"]), (201, ["Wall"]))
        _status, answer = self.ask("GET", f"{TASKS}?open=true")
        self.assertEqual(answer["tasks"][0]["tags"], ["Wall"])
        status, task = self.ask("PATCH", f"{TASKS}/{task['id']}", {"tags": []}, key="key-2")
        self.assertEqual((status, task["tags"], task["date"]), (200, [], TODAY))

    def test_a_new_task_has_no_tags(self):
        self.assertEqual(self.ask("POST", TASKS, {"title": "Shoes"})[1]["tags"], [])

    def test_a_refused_task_leaves_no_new_list(self):
        body = {"title": "Shoes", "time": "09:00", "list_title": "Sam"}
        self.assertEqual(self.ask("POST", TASKS, body)[0], 409)
        self.assertEqual([task_list.title for task_list in self.everything()], ["My Tasks", "Groceries"])

    def test_a_new_task_needs_a_key_and_a_title(self):
        self.assertEqual(self.ask("POST", TASKS, {"title": "Milk"}, key=None)[0], 400)
        self.assertEqual(self.ask("POST", TASKS, {"date": TODAY})[0], 400)
        self.assertEqual(self.ask("POST", TASKS, {"title": "Milk", "time": "09:00"})[0], 409)

    def test_a_task_is_finished_as_in_the_app(self):
        self.make_task(MILK, date=TODAY, rrule="FREQ=DAILY")
        status, answer = self.ask("POST", f"{TASKS}/{MILK}/complete", {"date": TODAY})
        self.assertEqual((status, len(answer["tasks"])), (200, 2))
        self.assertEqual(self.kept(MILK).date, "2027-01-16")

    def test_a_finished_repeating_task_goes_back_to_its_day(self):
        self.make_task(MILK, date=TODAY, rrule="FREQ=DAILY")
        _status, answer = self.ask("POST", f"{TASKS}/{MILK}/complete", {"date": TODAY}, key="key-1")
        finished_copy = answer["tasks"][0]
        self.assertIsNotNone(finished_copy["completed_at"])
        status, _answer = self.ask("POST", f"{TASKS}/{finished_copy['id']}/reopen", key="key-2")
        self.assertEqual(status, 200)
        self.assertEqual(self.kept(MILK).date, TODAY)
        self.assertEqual(self.group(), [MILK])

    def test_a_task_moves_to_another_day_and_time(self):
        self.make_task(MILK, "Milk", date=TODAY, time="18:00", notes="Two")
        status, task = self.ask("PATCH", f"{TASKS}/{MILK}", {"date": "2027-01-16", "time": "09:30"})
        self.assertEqual((status, task["date"], task["time"]), (200, "2027-01-16", "09:30"))
        status, task = self.ask("PATCH", f"{TASKS}/{MILK}", {"date": TODAY, "time": None}, key="key-2")
        self.assertEqual((status, task["date"], task["time"], task["notes"]), (200, TODAY, None, "Two"))

    def test_a_move_changes_nothing_else(self):
        self.make_task(MILK, "Milk", date=TODAY)
        body = {"date": TODAY, "time": None, "title": "Other"}
        self.assertEqual(self.ask("PATCH", f"{TASKS}/{MILK}", body)[0], 200)
        self.assertEqual(self.kept(MILK).title, "Milk")

    def test_a_move_needs_a_day_and_a_time_or_null(self):
        self.make_task(MILK, date=TODAY)
        for body in ({}, {"date": TODAY}, {"time": "09:30"}, {"date": None, "time": None},
                     {"date": TODAY, "time": "9:30"}):
            with self.subTest(body=body):
                self.assertEqual(self.ask("PATCH", f"{TASKS}/{MILK}", body)[0], 400)

    def test_a_wrong_secret_gets_nothing(self):
        self.make_task(MILK, date=TODAY)
        self.assertEqual(self.ask("GET", WEEK, secret="wrong")[0], 401)
        self.assertEqual(self.service.call("GET", WEEK)[0], 401)
        self.assertEqual(self.ask("DELETE", f"{TASKS}/{MILK}", secret="")[0], 401)
        self.assertTrue(self.is_open(MILK))

    def test_without_a_secret_the_calls_are_off(self):
        self.service.services.service_secret = None
        self.assertEqual(self.ask("GET", WEEK, secret="")[0], 404)

    def test_the_secret_opens_no_other_call(self):
        self.assertEqual(self.ask("GET", "/v1/me")[0], 401)

    def test_somebody_new_gets_no_account(self):
        self.assertEqual(self.titles(WEEK, "new@example.com"), [])
        self.assertEqual(self.ask("POST", TASKS, {"title": "Milk"}, email="new@example.com")[0], 404)
        people = [person.id for person in self.service.services.people.everyone()]
        self.assertNotIn("u_new@example.com", people)

    def test_somebody_who_may_no_longer_use_the_app_gets_nothing(self):
        self.make_task(MILK, date=TODAY)
        self.service.auth.owners.remove("u_alex@example.com")
        self.assertEqual(self.titles(WEEK), [])

    def test_nobody_sees_the_tasks_of_another(self):
        self.make_task(MILK, date=TODAY)
        self.call_ok("GET", "/v1/me", token="sam", schema="Me")
        self.assertEqual(self.titles(WEEK, "sam@example.com"), [])
        self.assertEqual(self.titles(WEEK, " Alex@Example.com"), ["Milk"])
        for method, path, body in (
                ("DELETE", f"{TASKS}/{MILK}", None),
                ("PATCH", f"{TASKS}/{MILK}", {"date": TODAY, "time": None}),
                ("POST", f"{TASKS}/{MILK}/reopen", None),
                ("POST", f"{TASKS}/{MILK}/complete", {"date": TODAY})):
            self.assertEqual(self.ask(method, path, body, email="sam@example.com")[0], 404)
        self.assertTrue(self.is_open(MILK))


if __name__ == "__main__":
    unittest.main()
