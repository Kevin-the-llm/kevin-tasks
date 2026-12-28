"""Asks the Google Tasks API. It only ever reads.

The access token belongs to one call of the app. It is not kept, and no error or
log line holds it.
"""

import http.client
import json
import time
import urllib.error
import urllib.parse
import urllib.request

from ..store.problems import NotFound
from . import GoogleDown, GoogleRefused

API_URL = "https://tasks.googleapis.com/tasks/v1"
MOST_ANSWER_BYTES = 50 * 1024 * 1024
MOST_ITEMS = 100_000
REQUEST_TIMEOUT_SECONDS = 15

# The app waits two minutes, and writing the tasks takes some of them.
MOST_SECONDS = 90

# Google gives no more tasks at once.
ITEMS_PER_PAGE = 100

# Google answers 403 to too many requests as well as to a missing permission.
REASONS_TO_WAIT = ("rateLimitExceeded", "userRateLimitExceeded", "quotaExceeded")


class GoogleTasksClient:
    """Reads lists and tasks. open_url must not follow redirects, because a
    redirect would take the token along."""

    def __init__(self, open_url, clock=time.monotonic):
        self._open_url = open_url
        self._clock = clock

    def list_lists(self, access_token):
        """Returns Google's task lists of a person."""
        return self._list_all("/users/@me/lists", {}, access_token)

    def get_list(self, access_token, google_list_id):
        """Returns one of Google's task lists."""
        url = f"{API_URL}/users/@me/lists/{_quote(google_list_id)}"
        return self._read(url, access_token, REQUEST_TIMEOUT_SECONDS)

    def list_tasks(self, access_token, google_list_id):
        """Returns Google's tasks of a list, with the finished ones. Those that were
        cleared from the list are hidden at Google."""
        query = {"showCompleted": "true", "showHidden": "true"}
        return self._list_all(f"/lists/{_quote(google_list_id)}/tasks", query, access_token)

    def _list_all(self, path, query, access_token):
        """Returns the items of every page of a list."""
        give_up_at = self._clock() + MOST_SECONDS
        items = []
        page_token = None
        while True:
            page_query = {**query, "maxResults": ITEMS_PER_PAGE}
            if page_token is not None:
                page_query["pageToken"] = page_token
            seconds_left = give_up_at - self._clock()
            if len(items) > MOST_ITEMS or seconds_left <= 0:
                raise GoogleDown()
            url = f"{API_URL}{path}?{urllib.parse.urlencode(page_query)}"
            page = self._read(url, access_token, min(seconds_left, REQUEST_TIMEOUT_SECONDS))
            items += _read_items(page)
            page_token = page.get("nextPageToken")
            if page_token is None:
                return items

    def _read(self, url, access_token, timeout):
        """Returns the JSON object at an address."""
        request = urllib.request.Request(url, headers={"Authorization": f"Bearer {access_token}"})
        try:
            with self._open_url(request, timeout=timeout) as response:
                content = response.read(MOST_ANSWER_BYTES + 1)
        except urllib.error.HTTPError as error:
            with error:
                raise _explain(error) from None
        except (OSError, http.client.HTTPException):
            raise GoogleDown() from None
        if len(content) > MOST_ANSWER_BYTES:
            raise GoogleDown()
        try:
            answer = json.loads(content)
        except ValueError:
            raise GoogleDown() from None
        if not isinstance(answer, dict):
            raise GoogleDown()
        return answer


def _read_items(page):
    """Returns the items of a page. Everything after this counts on their ids."""
    items = page.get("items", [])
    if not isinstance(items, list):
        raise GoogleDown()
    for item in items:
        if not isinstance(item, dict) or not isinstance(item.get("id"), str):
            raise GoogleDown()
    return items


def _quote(google_id):
    """Returns an id as a part of an address."""
    return urllib.parse.quote(google_id, safe="")


def _explain(error):
    """Returns the exception for an HTTP error of Google."""
    if error.code == 401:
        return GoogleRefused()
    if error.code == 403 and not _is_too_many_requests(error):
        return GoogleRefused()
    if error.code == 404:
        return NotFound()
    return GoogleDown()


def _is_too_many_requests(error):
    """Returns whether a 403 only means that we should wait."""
    try:
        reasons = json.loads(error.read(MOST_ANSWER_BYTES))["error"]["errors"]
        return any(reason["reason"] in REASONS_TO_WAIT for reason in reasons)
    except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError):
        return False
