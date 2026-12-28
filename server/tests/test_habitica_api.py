"""Tests for the Habitica client, its limits, and connecting an account."""

import contextlib
import datetime
import io
import json
import tempfile
import unittest
from pathlib import Path

from kevintasks.habitica import (
    HabiticaBusy,
    HabiticaDown,
    HabiticaInvalid,
    HabiticaLogin,
    HabiticaNotFound,
    HabiticaRefused,
)
from kevintasks.habitica.client import HabiticaClient
from kevintasks.habitica.pacer import Pacer
from kevintasks.habitica.tasks import read_profile
from kevintasks.store.changes import ChangeStore
from kevintasks.store.crypto import Keyring
from kevintasks.store.database import Database
from kevintasks.store.habitica_accounts import HabiticaAccount, HabiticaAccountStore
from tests.fake_habitica import API_TOKEN, MAKER, PASSWORD, PLAYER_ID, FakeHabitica
from tests.service_for_tests import STORE_KEY
from tests.test_tasks_api import BREAD, GROCERIES_ID, HOTEL, MILK, TRIP, TasksTestCase

NOON = datetime.datetime(2027, 1, 4, 11, tzinfo=datetime.UTC)
LOGIN = HabiticaLogin(PLAYER_ID, API_TOKEN)
OTHER_TOKEN = "44444444-4444-4444-8444-444444444444"


class ClockForTests:
    """Stands still, except while somebody waits."""

    def __init__(self):
        self.seconds = 1000.0

    def __call__(self):
        return self.seconds

    def wait(self, seconds):
        self.seconds += seconds


def make_client(fake, clock=None):
    """Makes a client that asks the fake Habitica."""
    clock = clock or ClockForTests()
    return HabiticaClient(fake.open_url, Pacer(clock, clock.wait), MAKER)


class PacerTest(unittest.TestCase):
    def setUp(self):
        self.clock = ClockForTests()
        self.pacer = Pacer(self.clock, self.clock.wait)

    def take_turns(self, count, account_id="alex", most_seconds=60):
        for _turn in range(count):
            self.pacer.take_turn(account_id, most_seconds)

    def test_twenty_calls_a_minute(self):
        self.take_turns(20)
        self.assertEqual(self.clock.seconds, 1000)
        self.take_turns(1)
        self.assertEqual(self.clock.seconds, 1060)

    def test_each_account_has_its_own_limit(self):
        self.take_turns(20)
        self.take_turns(20, account_id="sam")
        self.assertEqual(self.clock.seconds, 1000)

    def test_a_long_wait_is_refused(self):
        self.take_turns(20)
        with self.assertRaises(HabiticaBusy) as caught:
            self.take_turns(1, most_seconds=59)
        self.assertEqual(caught.exception.retry_after, 60)

    def test_nothing_goes_out_while_it_is_held_back(self):
        self.pacer.hold_back("alex", 30)
        self.take_turns(1)
        self.assertEqual(self.clock.seconds, 1030)


class ClientTest(unittest.TestCase):
    def setUp(self):
        self.clock = ClockForTests()
        self.habitica = FakeHabitica(NOON)
        self.client = make_client(self.habitica, self.clock)

    def test_tasks_can_be_made_changed_ticked_and_deleted(self):
        [milk] = self.client.create_tasks(LOGIN, [{"type": "todo", "text": "Milk", "alias": "kevin-1"}])
        self.assertEqual(len(self.client.create_tasks(LOGIN, [{"text": "Bread"}, {"text": "Tea"}])), 2)
        self.client.change_task(LOGIN, "kevin-1", {"text": "Oat milk"})
        self.assertEqual(self.client.read_task(LOGIN, milk["id"])["text"], "Oat milk")
        self.assertEqual(self.client.score_task(LOGIN, milk["id"], "up")["gp"], 1)
        self.assertEqual([item["text"] for item in self.client.list_tasks(LOGIN)], ["Bread", "Tea"])
        self.client.delete_task(LOGIN, milk["id"])
        with self.assertRaises(HabiticaNotFound):
            self.client.read_task(LOGIN, milk["id"])

    def test_a_second_tick_is_not_a_wrong_login(self):
        item = self.habitica.add("Milk")
        self.client.score_task(LOGIN, item["id"], "up")
        self.assertIsNone(self.client.score_task(LOGIN, item["id"], "up"))
        self.assertEqual(self.habitica.stats["gp"], 1)

    def test_a_wrong_login(self):
        item = self.habitica.add("Milk")
        wrong_login = HabiticaLogin(PLAYER_ID, OTHER_TOKEN)
        with self.assertRaises(HabiticaRefused):
            self.client.read_user(wrong_login)
        with self.assertRaises(HabiticaRefused):
            self.client.score_task(wrong_login, item["id"], "up")

    def test_a_password_gives_the_login(self):
        self.assertEqual(self.client.log_in("alex", PASSWORD), LOGIN)
        self.assertEqual(self.client.log_in("alex@example.com", PASSWORD), LOGIN)
        with self.assertRaises(HabiticaRefused):
            self.client.log_in("alex", "wrong")

    def test_an_answer_to_a_password_without_a_token(self):
        page = b'{"data": {"id": "x"}}'
        client = HabiticaClient(lambda _request, timeout: io.BytesIO(page), Pacer(), MAKER)
        with self.assertRaises(HabiticaDown):
            client.log_in("alex", PASSWORD)

    def test_an_alias_that_is_in_use(self):
        self.habitica.add("Milk", alias="kevin-1")
        with self.assertRaises(HabiticaInvalid):
            self.client.create_tasks(LOGIN, [{"text": "Bread"}, {"text": "Tea", "alias": "kevin-1"}])
        self.assertEqual(len(self.habitica.items), 1)

    def test_too_many_calls_stop_all_until_the_wait_is_over(self):
        self.habitica.next_errors = [429]
        with self.assertRaises(HabiticaBusy) as caught:
            self.client.read_user(LOGIN)
        self.assertEqual(caught.exception.retry_after, 12.5)
        self.client.read_user(LOGIN)
        self.assertEqual(self.clock.seconds, 1012.5)

    def test_problems_of_habitica(self):
        for status in (500, 503, 302):
            self.habitica.next_errors = [status]
            with self.subTest(status=status), self.assertRaises(HabiticaDown):
                self.client.read_user(LOGIN)
        self.habitica.is_down = True
        with self.assertRaises(HabiticaDown):
            self.client.read_user(LOGIN)

    def test_an_answer_that_is_not_from_habitica(self):
        for page in (b"<html>", b"[]", b"{}"):
            client = HabiticaClient(lambda _request, timeout, page=page: io.BytesIO(page), Pacer(), MAKER)
            with self.subTest(page=page), self.assertRaises(HabiticaDown):
                client.read_user(LOGIN)

    def test_data_of_the_wrong_kind(self):
        for page in (b'{"data": null}', b'{"data": "x"}', b'{"data": ["x"]}'):
            client = HabiticaClient(lambda _request, timeout, page=page: io.BytesIO(page), Pacer(), MAKER)
            for ask in (client.read_user, client.list_tasks):
                with self.subTest(page=page, ask=ask.__name__), self.assertRaises(HabiticaDown):
                    ask(LOGIN)

    def test_an_account_without_a_name(self):
        user = {"auth": None, "profile": None, "stats": None}
        self.assertEqual(read_profile(user)["username"], "Habitica")


class SyncerForTests:
    """Counts the rounds that it is asked for, and does nothing."""

    def __init__(self):
        self.wanted_count = 0
        self.asked_count = 0

    def want_round(self, _user_id):
        self.wanted_count += 1

    def ask_for_round(self, _account):
        self.asked_count += 1


class HabiticaTestCase(TasksTestCase):
    """This home has Habitica, and nobody connected it yet."""

    def setUp(self):
        super().setUp()
        self.habitica = FakeHabitica(NOON)
        self.clock = ClockForTests()
        self.service.services.habitica_client = make_client(self.habitica, self.clock)
        self.syncer = SyncerForTests()
        self.service.services.habitica_syncer = self.syncer

    def connect(self, api_token=API_TOKEN, list_id=None):
        body = {
            "user_id": PLAYER_ID, "api_token": api_token, "new_tasks_list_id": list_id or self.list_id}
        return self.call_ok("PUT", "/v1/habitica", body, schema="Habitica")


class AccountTest(HabiticaTestCase):
    def test_without_the_setting_there_is_no_habitica(self):
        self.service.services.habitica_client = None
        for method, path in (
                ("GET", "/v1/habitica"), ("PUT", "/v1/habitica"), ("PATCH", "/v1/habitica"),
                ("DELETE", "/v1/habitica"), ("POST", "/v1/habitica/login"),
                ("POST", "/v1/habitica/check"), ("POST", "/v1/habitica/missing")):
            with self.subTest(method=method, path=path):
                self.assert_refused(404, method, path, None if method == "GET" else {})

    def test_the_check_counts_both_sides_and_keeps_nothing(self):
        self.habitica.add("Tea")
        self.habitica.add("Run", type="daily")
        self.habitica.add("Water", type="habit")
        self.habitica.add("Challenge", challenge={"id": "c"})
        self.make_task(MILK)
        self.make_task(BREAD, date="2027-01-04", rrule="FREQ=DAILY")
        self.make_task(TRIP, date="2027-01-04", rrule="FREQ=DAILY;COUNT=5")
        self.make_task(HOTEL, parent_id=MILK)
        body = {"user_id": PLAYER_ID, "api_token": API_TOKEN}
        check = self.call_ok("POST", "/v1/habitica/check", body, schema="HabiticaCheck")
        self.assertEqual(check, {
            "username": "alex", "todo_count": 1, "daily_count": 1,
            "kevin_todo_count": 2, "kevin_daily_count": 1})
        self.assertEqual(self.call_ok("GET", "/v1/habitica", schema="Habitica")["state"], "off")

    def test_connecting_and_disconnecting(self):
        account = self.connect()
        self.assertEqual(
            (account["state"], account["username"], account["level"], account["health"]),
            ("on", "alex", 1, 50))
        self.assertEqual(self.call_ok("GET", "/v1/habitica", schema="Habitica"), account)
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": False}, schema="Done")
        self.assertEqual(self.call_ok("GET", "/v1/habitica", schema="Habitica")["state"], "off")

    def test_a_login_that_habitica_refuses(self):
        body = {"user_id": PLAYER_ID, "api_token": OTHER_TOKEN}
        self.assert_refused(400, "POST", "/v1/habitica/check", body, code="habitica_refused")
        body["new_tasks_list_id"] = self.list_id
        self.assert_refused(400, "PUT", "/v1/habitica", body, code="habitica_refused")
        self.habitica.is_down = True
        self.assert_refused(502, "PUT", "/v1/habitica", body, code="habitica_down")

    def test_logging_in_with_a_password(self):
        body = {"username": " alex ", "password": PASSWORD}
        login = self.call_ok("POST", "/v1/habitica/login", body, schema="HabiticaLogin")
        self.assertEqual(login, {"user_id": PLAYER_ID, "api_token": API_TOKEN})
        self.call_ok("POST", "/v1/habitica/check", login, schema="HabiticaCheck")
        self.assertEqual(self.call_ok("GET", "/v1/habitica", schema="Habitica")["state"], "off")

    def test_a_password_goes_to_habitica_as_it_was_typed(self):
        body = {"username": "alex", "password": f" {PASSWORD}"}
        self.assert_refused(400, "POST", "/v1/habitica/login", body, code="habitica_refused")

    def test_a_password_that_habitica_refuses(self):
        path = "/v1/habitica/login"
        body = {"username": "alex", "password": "wrong"}
        self.assert_refused(400, "POST", path, body, code="habitica_refused")
        self.assert_refused(400, "POST", path, {"username": "alex", "password": " "})
        self.habitica.next_errors = [400]
        self.assert_refused(400, "POST", path, body, code="habitica_refused")
        self.habitica.is_down = True
        self.assert_refused(502, "POST", path, body, code="habitica_down")

    def test_the_password_is_in_no_answer_and_no_log(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            for password in (PASSWORD, "wrong password"):
                body = {"username": "alex", "password": password}
                answer = self.service.call("POST", "/v1/habitica/login", body)
                self.assertNotIn(password, json.dumps(answer))
                self.assertNotIn(password, output.getvalue())
        self.assertIn("/v1/habitica/login", output.getvalue())
        self.assertNotIn(API_TOKEN, output.getvalue())

    def test_nobody_waits_long_for_room_under_the_limit(self):
        for _call in range(20):
            self.service.services.habitica_client.read_user(LOGIN)
        body = {"user_id": PLAYER_ID, "api_token": API_TOKEN}
        self.assert_refused(502, "POST", "/v1/habitica/check", body, code="habitica_down")
        body["new_tasks_list_id"] = self.list_id
        self.assert_refused(502, "PUT", "/v1/habitica", body, code="habitica_down")
        self.assertEqual(self.clock.seconds, 1000)

    def test_the_calls_start_rounds(self):
        self.connect()
        self.assertEqual((self.syncer.wanted_count, self.syncer.asked_count), (1, 0))
        self.call_ok("GET", "/v1/habitica")
        self.assertEqual((self.syncer.wanted_count, self.syncer.asked_count), (1, 1))
        self.call_ok("DELETE", "/v1/habitica", {"deletes_in_habitica": True})
        self.assertEqual(self.syncer.wanted_count, 2)
        # The rest is still to be deleted at Habitica, but the app sees it as off.
        self.assertEqual(self.call_ok("GET", "/v1/habitica", schema="Habitica")["state"], "off")
        change = {"new_tasks_list_id": self.list_id}
        self.assert_refused(404, "PATCH", "/v1/habitica", change)

    def test_two_people_can_not_share_an_account(self):
        self.connect()
        sams_list = self.call_ok("GET", "/v1/sync", token="sam")["lists"][0]["id"]
        body = {"user_id": PLAYER_ID, "api_token": API_TOKEN, "new_tasks_list_id": sams_list}
        self.assert_refused(400, "PUT", "/v1/habitica", body, token="sam")

    def test_connecting_again_keeps_when_it_began(self):
        self.connect()
        accounts = self.service.services.habitica_accounts
        accounts.change(self.user_id, state="refused", linked_on="2026-12-01")
        self.assertEqual(self.connect()["state"], "on")
        self.assertEqual(accounts.find(self.user_id).linked_on, "2026-12-01")

    def test_the_list_for_new_tasks_is_in_habitica(self):
        self.connect()
        self.call_ok("PATCH", f"/v1/lists/{GROCERIES_ID}", {"is_in_habitica": False})
        change = {"new_tasks_list_id": GROCERIES_ID}
        account = self.call_ok("PATCH", "/v1/habitica", change, schema="Habitica")
        self.assertEqual(account["new_tasks_list_id"], GROCERIES_ID)
        groceries = self.service.services.lists.get(self.user_id, GROCERIES_ID)
        self.assertTrue(groceries.is_in_habitica)
        self.assert_refused(409, "DELETE", f"/v1/lists/{GROCERIES_ID}", code="habitica_list")

    def test_an_answer_about_missing_tasks(self):
        self.connect()
        accounts = self.service.services.habitica_accounts
        accounts.change(self.user_id, state="asks", missing_count=12)
        account = self.call_ok("POST", "/v1/habitica/missing", {"action": "delete"}, schema="Habitica")
        self.assertEqual((account["state"], account["missing_count"]), ("on", 0))
        self.assertEqual(accounts.find(self.user_id).missing_answer, "delete")

    def test_other_devices_hear_of_it(self):
        cursor = self.call_ok("GET", "/v1/sync")["cursor"]
        self.connect()
        self.assertGreater(self.call_ok("GET", "/v1/sync")["cursor"], cursor)

    def test_connecting_puts_the_token_in_no_answer_and_no_log(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            answers = [
                self.connect(),
                self.call_ok("GET", "/v1/habitica"),
                self.service.call("PUT", "/v1/habitica", {"api_token": API_TOKEN}),
            ]
            self.habitica.is_down = True
            answers.append(self.service.call(
                "POST", "/v1/habitica/check", {"user_id": PLAYER_ID, "api_token": API_TOKEN}))
        self.assertNotIn(API_TOKEN, json.dumps(answers))
        self.assertIn("/v1/habitica", output.getvalue())
        self.assertNotIn(API_TOKEN, output.getvalue())
        self.assertNotIn(API_TOKEN, repr(LOGIN))


class SealedTokenTest(unittest.TestCase):
    def test_the_token_can_not_be_read_in_the_file(self):
        with tempfile.TemporaryDirectory() as folder:
            database = Database(f"{folder}/store.db", Keyring(STORE_KEY))
            accounts = HabiticaAccountStore(database, ChangeStore(database))
            accounts.save(HabiticaAccount("u_alex", LOGIN, "on", MILK, "2027-01-04", "alex"))
            self.assertEqual(accounts.find("u_alex").login, LOGIN)
            for file in Path(folder).iterdir():
                self.assertNotIn(API_TOKEN.encode(), file.read_bytes())
            database.close()


if __name__ == "__main__":
    unittest.main()
