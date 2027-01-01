"""Tests for bringing in tasks from Google, through the calls."""

import io
import json
import unittest
import unittest.mock
import urllib.error
import urllib.parse

from kevintasks.google.access import READ_SCOPE, TOKEN_URL, GoogleCodeExchange
from kevintasks.google.client import GoogleTasksClient
from kevintasks.store import tasks as task_store
from tests.service_for_tests import wait_until
from tests.test_tasks_api import GROCERIES_ID, TasksTestCase

TOKEN = "made-up-google-token"
HOME = "google-home"

HOTEL = {
    "id": "hotel", "title": "Hotel", "parent": "trip", "position": "00000000000000000000",
    "status": "needsAction",
}
TRIP = {
    "id": "trip", "title": "Trip", "position": "00000000000000000001", "status": "needsAction",
    "notes": "Three nights", "due": "2027-02-01T00:00:00.000Z",
    "deadline": {"date": {"year": 2027, "month": 2, "day": 9}},
    "links": [
        {"type": "email", "description": "Our plans", "link": "https://mail.google.com/x"},
        {"type": "generic", "description": "", "link": "chrome://settings"},
    ],
}
BILL = {
    "id": "bill", "title": "Bill", "position": "00000000000000000002", "status": "completed",
    "completed": "2026-12-01T10:00:00.000Z", "hidden": True,
}
EMPTY = {"id": "empty", "title": "", "position": "00000000000000000003", "status": "needsAction"}


class FakeGoogle:
    """Answers like the Google Tasks API, with one list or task on each page."""

    def __init__(self):
        self.lists = [{"id": HOME, "title": "Home"}, {"id": "google-work", "title": "Work"}]
        # The subtask comes before its parent.
        self.tasks = [HOTEL, TRIP, BILL, EMPTY]
        self.error = None
        self.asked_queries = []

    def open_url(self, request, timeout):
        if self.error is not None:
            raise self.error
        if request.get_header("Authorization") != f"Bearer {TOKEN}":
            raise make_http_error(401)
        url = urllib.parse.urlsplit(request.full_url)
        query = urllib.parse.parse_qs(url.query)
        self.asked_queries.append(query)
        path = url.path.removeprefix("/tasks/v1")
        if path == "/users/@me/lists":
            return answer(make_page(self.lists, query))
        if path.startswith("/users/@me/lists/"):
            return answer(self.find_list(path.rsplit("/", 1)[-1]))
        self.find_list(path.split("/")[2])
        return answer(make_page(self.tasks, query))

    def find_list(self, google_id):
        for google_list in self.lists:
            if google_list["id"] == google_id:
                return google_list
        raise make_http_error(404)


def make_page(items, query):
    """Returns the page that a query asks for."""
    place = int(query.get("pageToken", ["0"])[0])
    page = {"items": items[place:place + 1]}
    if place + 1 < len(items):
        page["nextPageToken"] = str(place + 1)
    return page


def answer(body):
    """Returns an answer that can be read like one from the internet."""
    return io.BytesIO(json.dumps(body).encode())


def make_http_error(status, reason="authError"):
    """Returns an error like Google's."""
    body = json.dumps({"error": {"errors": [{"reason": reason}]}}).encode()
    return urllib.error.HTTPError("https://tasks.googleapis.com", status, "", {}, io.BytesIO(body))


class FakeTokenServer:
    """Swaps codes like Google does, for the server with the right secret."""

    def __init__(self):
        self.answer = {"access_token": TOKEN, "scope": READ_SCOPE, "refresh_token": "lasting"}
        self.asked_forms = []

    def open_url(self, request, timeout):
        form = dict(urllib.parse.parse_qsl(request.data.decode(), keep_blank_values=True))
        self.asked_forms.append((request.full_url, form))
        if form["client_secret"] != "right":
            raise make_token_error("invalid_client", 401)
        if form["code"] != "code":
            raise make_token_error("invalid_grant", 400)
        return io.BytesIO(json.dumps(self.answer).encode())


def make_token_error(reason, status):
    """Returns an error like that of Google's token address."""
    body = io.BytesIO(json.dumps({"error": reason}).encode())
    return urllib.error.HTTPError(TOKEN_URL, status, "", {}, body)


class GoogleAccessTest(TasksTestCase):
    def setUp(self):
        super().setUp()
        self.token_server = FakeTokenServer()
        self.set_up_google("right")

    def set_up_google(self, secret):
        self.service.services.google_access = GoogleCodeExchange(
            "client", secret, self.token_server.open_url)

    def swap(self, code="code"):
        """Returns the status and the answer for a code."""
        return self.service.call("POST", "/v1/google/access", {"code": code})

    def test_a_code_becomes_a_token_that_reads(self):
        answer = self.call_ok("POST", "/v1/google/access", {"code": "code"}, schema="GoogleAccess")
        self.assertEqual(answer, {"access_token": TOKEN})
        self.assertEqual(self.token_server.asked_forms, [(TOKEN_URL, {
            "grant_type": "authorization_code", "code": "code", "client_id": "client",
            "client_secret": "right", "redirect_uri": ""})])

    def test_the_app_hears_the_id_but_never_the_secret(self):
        me = self.call_ok("GET", "/v1/me", schema="Me")
        self.assertEqual(me["google_client_id"], "client")
        self.assertNotIn("right", json.dumps(me))

    def test_a_server_without_the_secret_gets_no_token(self):
        self.set_up_google("guessed")
        status, answer = self.swap()
        self.assertEqual((status, answer.get("code")), (502, None))
        self.assertNotIn(TOKEN, json.dumps(answer))

    def test_a_server_without_a_client_offers_nothing(self):
        self.service.services.google_access = None
        self.assertIsNone(self.call_ok("GET", "/v1/me", schema="Me")["google_client_id"])
        self.assertEqual(self.swap()[0], 400)
        self.assertEqual(self.token_server.asked_forms, [])

    def test_a_used_code_asks_for_a_new_one(self):
        status, answer = self.swap("used")
        self.assertEqual((status, answer["code"]), (400, "google_sign_in"))

    def test_a_token_that_may_not_read_is_refused(self):
        self.token_server.answer["scope"] = "openid"
        status, answer = self.swap()
        self.assertEqual((status, answer["code"]), (400, "google_sign_in"))

    def test_an_answer_without_a_token_is_a_problem_at_google(self):
        for answer in ([], {"scope": READ_SCOPE}):
            with self.subTest(answer=answer):
                self.token_server.answer = answer
                self.assertEqual(self.swap()[1]["code"], "google_down")


class GoogleApiTest(TasksTestCase):
    def setUp(self):
        super().setUp()
        self.google = FakeGoogle()
        self.service.services.google = GoogleTasksClient(self.google.open_url)

    def import_list(self, google_list_id=HOME):
        body = {"access_token": TOKEN, "google_list_id": google_list_id}
        return self.call_ok("POST", "/v1/google/import", body, schema="GoogleImportReport")

    def assert_import_refused(self, status, code, token=TOKEN):
        body = {"access_token": token, "google_list_id": HOME}
        self.assert_refused(status, "POST", "/v1/google/import", body, code=code)

    def titles(self, list_id, parent_id=None):
        return [task.title for task in self.store.list_group(list_id, parent_id)]

    def find(self, list_id, title):
        for task in self.store.list_group(list_id, None):
            if task.title == title:
                return task
        raise AssertionError(f"There is no {title}")

    def test_the_lists_at_google(self):
        lists = self.call_ok("POST", "/v1/google/lists", {"access_token": TOKEN}, schema="GoogleLists")
        self.assertEqual(lists["lists"][0], {"google_id": HOME, "title": "Home"})
        self.assertEqual(len(lists["lists"]), 2)

    def test_a_list_of_several_pages_comes_in_with_its_details(self):
        report = self.import_list()
        list_id = report["list_id"]
        self.assertEqual((report["added_count"], report["known_count"]), (3, 0))
        self.assertEqual(self.store.lists.get(self.user_id, list_id).title, "Home")
        self.assertEqual(self.titles(list_id), ["Trip", "Bill"])
        trip = self.find(list_id, "Trip")
        self.assertEqual((trip.date, trip.deadline, trip.notes), ("2027-02-01", "2027-02-09", "Three nights"))
        self.assertEqual(trip.links, ({"url": "https://mail.google.com/x", "title": "Our plans"},))
        self.assertEqual(self.titles(list_id, trip.id), ["Hotel"])
        self.assertEqual(self.find(list_id, "Bill").completed_at, 1796119200)
        self.assertEqual(report["to_check"], [trip.id])
        self.assertEqual(self.google.asked_queries[-1]["showHidden"], ["true"])

    def finish_at_google(self, title, *dates):
        """Puts finished tasks with one title at Google, one for each date."""
        for date in dates:
            self.google.tasks.append({
                **BILL, "id": f"{title} {date}", "title": title, "due": f"{date}T00:00:00.000Z"})

    def guess_titles(self):
        return [guess["title"] for guess in self.import_list()["maybe_repeating"]]

    def test_a_title_that_was_finished_for_several_dates_may_repeat(self):
        self.google.tasks = []
        self.finish_at_google("Plants", "2026-12-07", "2026-12-21", "2026-12-14")
        self.finish_at_google("plants ", "2026-12-01")
        self.finish_at_google("Once", "2026-12-07")
        self.assertEqual(self.import_list()["maybe_repeating"], [{
            "title": "Plants", "notes": "", "last_date": "2026-12-21", "finished_count": 4}])

    def test_a_task_that_was_finished_before_its_date_may_repeat(self):
        self.google.tasks = []
        self.finish_at_google("Rent", "2030-01-01")
        self.assertEqual(self.guess_titles(), ["Rent"])

    def test_finished_tasks_without_a_date_and_subtasks_do_not_repeat(self):
        milk = {**BILL, "title": "Milk"}
        self.google.tasks = [{**milk, "id": "milk 1"}, {**milk, "id": "milk 2"}, BILL]
        for date in ("2026-12-07", "2026-12-14"):
            self.google.tasks.append({
                **BILL, "id": date, "title": "Step", "parent": "bill", "due": f"{date}T00:00:00.000Z"})
        self.assertEqual(self.guess_titles(), [])

    def test_another_import_still_tells_of_repeating_tasks_but_adds_none(self):
        self.google.tasks = []
        self.finish_at_google("Plants", "2026-12-07", "2026-12-14")
        self.import_list()
        second = self.import_list()
        self.assertEqual((second["added_count"], second["known_count"]), (0, 2))
        self.assertEqual(len(second["maybe_repeating"]), 1)

    def test_a_repeating_task_that_is_open_here_is_not_missing(self):
        self.google.tasks = []
        self.finish_at_google("Plants", "2026-12-07", "2026-12-14")
        list_id = self.import_list()["list_id"]
        self.make_task(title="plants", list_id=list_id)
        self.assertEqual(self.guess_titles(), [])

    def test_the_second_import_adds_only_what_is_new(self):
        first = self.import_list()
        trip = self.find(first["list_id"], "Trip")
        self.change(trip.id, title="Trip to Lyon")
        self.delete(self.find(first["list_id"], "Bill").id)
        self.google.tasks = [
            {**HOTEL, "id": "train", "title": "Train", "position": "1"}, HOTEL, {**TRIP, "title": "Other"}, BILL]
        second = self.import_list()
        self.assertEqual((second["added_count"], second["known_count"]), (1, 3))
        self.assertEqual(second["list_id"], first["list_id"])
        self.assertEqual(self.titles(first["list_id"]), ["Trip to Lyon"])
        self.assertEqual(self.titles(first["list_id"], trip.id), ["Hotel", "Train"])

    def test_a_subtask_whose_parent_changed_here_stands_alone(self):
        list_id = self.import_list()["list_id"]
        self.move(self.find(list_id, "Trip").id, list_id=GROCERIES_ID)
        self.google.tasks = [TRIP, {**HOTEL, "id": "train", "title": "Train"}]
        self.import_list()
        self.assertEqual(self.titles(list_id), ["Bill", "Train"])

    def test_a_list_that_was_deleted_here_comes_in_again(self):
        first = self.import_list()
        self.call_ok("DELETE", f"/v1/lists/{first['list_id']}", schema="Done")
        second = self.import_list()
        self.assertEqual((second["added_count"], second["known_count"]), (3, 0))
        self.assertEqual(self.titles(second["list_id"]), ["Trip", "Bill"])

    def test_a_list_with_the_same_title_is_used_once(self):
        self.google.lists = [{"id": HOME, "title": "My Tasks"}, {"id": "google-work", "title": "My Tasks"}]
        self.assertEqual(self.import_list()["list_id"], self.list_id)
        self.google.tasks = []
        self.assertNotEqual(self.import_list("google-work")["list_id"], self.list_id)

    def test_an_open_subtask_does_not_go_under_a_finished_parent(self):
        self.google.tasks = [{**TRIP, "status": "completed"}, HOTEL]
        list_id = self.import_list()["list_id"]
        self.assertEqual(self.titles(list_id), ["Hotel", "Trip"])

    def test_strange_fields_do_not_stop_the_import(self):
        self.google.tasks = [{
            "id": "odd", "title": "x" * 2000, "notes": "y" * 9000, "due": "soon", "deadline": {"date": {}},
            "status": "completed", "completed": "", "parent": "gone"}]
        list_id = self.import_list()["list_id"]
        [odd] = self.store.list_group(list_id, None)
        self.assertEqual((len(odd.title), len(odd.notes), odd.date, odd.deadline), (1024, 8192, None, None))
        self.assertIsNotNone(odd.completed_at)

    def test_fields_of_another_kind_do_not_stop_the_import(self):
        self.google.lists[0]["title"] = 5
        self.google.tasks = [{
            "id": "odd", "title": "Odd", "notes": 1, "due": 2, "deadline": {"date": {
                "year": "2027", "month": 1, "day": 1}}, "status": "completed", "completed": 3,
            "parent": ["trip"], "position": None, "links": [None, {"link": 4}]},
            {"id": "other", "title": "Other", "deadline": "soon", "links": "none"}]
        list_id = self.import_list()["list_id"]
        self.assertEqual(self.titles(list_id), ["Odd", "Other"])
        odd = self.find(list_id, "Odd")
        self.assertEqual((odd.notes, odd.date, odd.deadline, odd.links), ("", None, None, ()))

    def test_items_without_an_id_are_no_answer(self):
        for items in ([{"title": "Trip"}], [{"id": 1}], ["trip"], {"id": "trip"}):
            with self.subTest(items=items):
                with unittest.mock.patch(f"{__name__}.make_page", return_value={"items": items}):
                    self.assert_import_refused(502, "google_down")

    def test_a_refused_token_is_not_the_kevin_login(self):
        self.assert_import_refused(400, "google_sign_in", token="old")
        self.google.error = make_http_error(403)
        self.assert_import_refused(400, "google_sign_in")

    def test_google_is_down_or_busy(self):
        for error in (OSError(), make_http_error(500), make_http_error(403, "rateLimitExceeded")):
            with self.subTest(error=error):
                self.google.error = error
                self.assert_import_refused(502, "google_down")

    def test_a_list_that_is_not_at_google(self):
        body = {"access_token": TOKEN, "google_list_id": "gone"}
        self.assert_refused(404, "POST", "/v1/google/import", body)

    def test_too_many_tasks_leave_nothing_behind(self):
        lists_before = self.store.lists.everything(self.user_id)
        with unittest.mock.patch.object(task_store, "MOST_OPEN_TASKS_IN_LIST", 1):
            self.assert_import_refused(409, "too_many")
        self.assertEqual(self.store.lists.everything(self.user_id), lists_before)
        self.assertEqual(self.import_list()["added_count"], 3)

    def test_a_list_that_is_too_long_takes_what_is_finished(self):
        list_id = self.import_list()["list_id"]
        self.google.tasks = [TRIP, HOTEL, {**BILL, "id": "tax", "title": "Tax"}, {**BILL, "id": "tax"}]
        with unittest.mock.patch.object(task_store, "MOST_OPEN_TASKS_IN_LIST", 1):
            self.assertEqual(self.import_list()["added_count"], 1)
            self.google.tasks = [{**TRIP, "id": "ferry", "title": "Ferry"}]
            self.assert_import_refused(409, "too_many")
        self.assertEqual(self.titles(list_id).count("Trip"), 1)

    def test_wrong_fields(self):
        for body in ({}, {"access_token": "a b"}, {"access_token": 1}):
            with self.subTest(body=body):
                self.assert_refused(400, "POST", "/v1/google/lists", body)

    def test_the_token_and_the_words_are_in_no_log(self):
        with unittest.mock.patch("sys.stdout", io.StringIO()) as output:
            self.import_list()
            wait_until(lambda: "/v1/google/import" in output.getvalue())
        self.assertIn("/v1/google/import", output.getvalue())
        for private in (TOKEN, HOME, "Trip"):
            self.assertNotIn(private, output.getvalue())


if __name__ == "__main__":
    unittest.main()
