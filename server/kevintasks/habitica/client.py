"""Asks the Habitica API.

It never starts Habitica's daily reset, because that takes health. No error or log
line holds the API token or the words of a task.
"""

import http.client
import json
import urllib.error
import urllib.parse
import urllib.request

from . import (
    HabiticaBusy,
    HabiticaDown,
    HabiticaInvalid,
    HabiticaLogin,
    HabiticaNotFound,
    HabiticaRefused,
)

API_URL = "https://habitica.com/api/v3"
MOST_ANSWER_BYTES = 50 * 1024 * 1024
REQUEST_TIMEOUT_SECONDS = 20
USER_FIELDS = "stats,profile,auth.local.username,preferences.dayStart,lastCron,needsCron"

# When a 429 doesn't say how long to wait.
SECONDS_TO_WAIT = 60

# The proxy gives up on an answer after a minute, and one call of the app can ask
# Habitica twice.
SECONDS_A_PERSON_WAITS = 5

# Before a login there is no account to count calls for, so all of them share one limit.
PASSWORD_LOGINS = "password logins"

UP = "up"
DOWN = "down"


class HabiticaClient:
    """Reads and changes the tasks of an account. open_url must not follow
    redirects, because a redirect would take the token along.

    maker is Habitica's name for this app: the maker's user id and KevinTasks."""

    def __init__(self, open_url, pacer, maker, most_seconds_to_wait=SECONDS_TO_WAIT):
        self._open_url = open_url
        self._pacer = pacer
        self._maker = maker
        self._most_seconds_to_wait = most_seconds_to_wait

    def for_waiting_person(self):
        """Returns a client under the same limit that gives up soon, for a call of the app."""
        return HabiticaClient(
            self._open_url, self._pacer, self._maker, most_seconds_to_wait=SECONDS_A_PERSON_WAITS)

    def log_in(self, username, password):
        """Trades a username or email and its password for the account's login."""
        body = {"username": username, "password": password}
        data = self._send(PASSWORD_LOGINS, {}, "POST", "/user/auth/local/login", body)
        return _read_login(_check_object(data))

    def read_user(self, login):
        """Returns the account with its stats."""
        return _check_object(self._call(login, "GET", f"/user?userFields={USER_FIELDS}"))

    def list_tasks(self, login):
        """Returns the open To Dos, the Dailies, the Habits and the rewards."""
        return _check_objects(self._call(login, "GET", "/tasks/user"))

    def list_habits(self, login):
        """Returns the Habits, in the person's order."""
        return _check_objects(self._call(login, "GET", "/tasks/user?type=habits"))

    def read_task(self, login, id_or_alias):
        """Returns one task, also a finished one."""
        return _check_object(self._call(login, "GET", f"/tasks/{_quote(id_or_alias)}"))

    def create_tasks(self, login, tasks):
        """Makes tasks, and returns them as Habitica has them."""
        created = self._call(login, "POST", "/tasks/user", tasks)
        # For a list of one, Habitica answers with the task alone.
        if not isinstance(created, list):
            created = [created]
        return _check_objects(created)

    def change_task(self, login, habitica_id, fields):
        """Changes some fields of a task, and returns it."""
        return _check_object(self._call(login, "PUT", f"/tasks/{_quote(habitica_id)}", fields))

    def score_task(self, login, habitica_id, direction):
        """Ticks a task with up, or takes the tick back with down. For a Habit these are
        its plus and minus, which count each time.

        Returns the new stats, or None when the task was that way already."""
        try:
            path = f"/tasks/{_quote(habitica_id)}/score/{direction}"
            return _check_object(self._call(login, "POST", path))
        except HabiticaRefused:
            # Habitica answers 401 to a second tick too. A wrong login stops here.
            self.read_user(login)
            return None

    def delete_task(self, login, habitica_id):
        """Deletes a task."""
        self._call(login, "DELETE", f"/tasks/{_quote(habitica_id)}")

    def _call(self, login, method, path, body=None):
        """Makes one call for an account, and returns the data of its answer."""
        login_headers = {"x-api-user": login.user_id, "x-api-key": login.api_token}
        return self._send(login.user_id, login_headers, method, path, body)

    def _send(self, account_id, login_headers, method, path, body):
        """Makes one call under the limit of account_id, and returns the data of its answer."""
        self._pacer.take_turn(account_id, self._most_seconds_to_wait)
        headers = {
            **login_headers,
            "X-Client": self._maker,
            "User-Agent": "KevinTasks",
            "Content-Type": "application/json",
        }
        content = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(API_URL + path, content, headers, method=method)
        try:
            with self._open_url(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
                answer = json.loads(response.read(MOST_ANSWER_BYTES))
        except urllib.error.HTTPError as error:
            with error:
                raise self._explain(account_id, error) from None
        except (OSError, http.client.HTTPException, ValueError):
            raise HabiticaDown() from None
        if not isinstance(answer, dict) or "data" not in answer:
            raise HabiticaDown()
        return answer["data"]

    def _explain(self, account_id, error):
        """Returns the exception for an HTTP error of Habitica."""
        if error.code == 401:
            return HabiticaRefused()
        if error.code == 404:
            return HabiticaNotFound()
        if error.code == 400:
            return HabiticaInvalid()
        if error.code == 429:
            seconds = _read_seconds(error.headers.get("Retry-After"))
            self._pacer.hold_back(account_id, seconds)
            return HabiticaBusy(seconds)
        return HabiticaDown()


def _check_object(data):
    """Returns data that has to be an object."""
    if not isinstance(data, dict):
        raise HabiticaDown()
    return data


def _read_login(data):
    """Returns the login in Habitica's answer to a password."""
    user_id = data.get("id")
    api_token = data.get("apiToken")
    if not isinstance(user_id, str) or not isinstance(api_token, str):
        raise HabiticaDown()
    return HabiticaLogin(user_id, api_token)


def _check_objects(data):
    """Returns data that has to be a list of objects. A wrong one stops the call,
    because leaving it out would look like a deleted task."""
    if not isinstance(data, list):
        raise HabiticaDown()
    for item in data:
        _check_object(item)
    return data


def _quote(id_or_alias):
    """Returns an id as a part of an address."""
    return urllib.parse.quote(id_or_alias, safe="")


def _read_seconds(retry_after):
    """Returns how long a 429 asks us to wait."""
    try:
        return max(1.0, float(retry_after))
    except (TypeError, ValueError):
        return SECONDS_TO_WAIT
