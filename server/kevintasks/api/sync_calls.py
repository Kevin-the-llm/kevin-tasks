"""The calls that keep an app up to date."""

import collections
import contextlib
import dataclasses
import threading

from . import validate
from .auth import LoginCheckDown
from .errors import ApiError
from .task_calls import write_task

MOST_LIVE_CONNECTIONS_PER_PERSON = 10


def get_sync(request):
    """GET /v1/sync?cursor="""
    cursor = validate.optional_cursor(request.query)
    services = request.services
    user_id = request.person.id
    # One transaction, so that nothing changes between the cursor and the lists.
    with services.database.transaction():
        changed_ids = None
        if cursor is not None:
            changed_ids = services.changes.list_since(user_id, cursor)
        if changed_ids is None:
            task_ids = []
            list_ids = []
            tasks = services.tasks.list_for_new_copy(user_id)
        else:
            task_ids = changed_ids.tasks
            list_ids = changed_ids.lists
            tasks = services.tasks.list_by_id(user_id, task_ids)
        return 200, {
            "cursor": str(services.changes.latest()),
            "reset": changed_ids is None,
            "settings": dataclasses.asdict(services.people.settings(user_id)),
            "lists": [
                dataclasses.asdict(task_list) for task_list in services.lists.everything(user_id)],
            "list_ids": list_ids,
            "tasks": [write_task(task) for task in tasks],
            "task_ids": task_ids,
        }


BEFORE_ALL_CHANGES = -1


class LiveConnections:
    """Counts each person's live connections, so one can't use up all threads."""

    def __init__(self):
        self._lock = threading.Lock()
        self._count_by_person = collections.Counter()

    @contextlib.contextmanager
    def one_more(self, user_id):
        """Counts a connection as long as it is open."""
        with self._lock:
            if self._count_by_person[user_id] >= MOST_LIVE_CONNECTIONS_PER_PERSON:
                raise ApiError(503, "Too many live connections. Close the app somewhere else.")
            self._count_by_person[user_id] += 1
        try:
            yield
        finally:
            with self._lock:
                self._count_by_person[user_id] -= 1


def get_live(request):
    """GET /v1/live. Sends its own answer, until the app goes away."""
    services = request.services
    user_id = request.person.id
    seen = validate.last_event_id(request.headers.get("Last-Event-ID"))
    if seen is None:
        seen = services.changes.latest_for(user_id)
    elif seen > services.changes.latest():
        # It is from another store, like the one before a restore. Tells the app at
        # once, so that it asks /v1/sync and starts again.
        seen = BEFORE_ALL_CHANGES
    with services.live_connections.one_more(user_id):
        request.start_event_stream()
        while _still_has_login(request):
            latest = services.changes.wait(user_id, seen, services.keepalive_seconds)
            if latest is None:
                request.wfile.write(b": still here\n\n")
                continue
            seen = latest
            request.wfile.write(f"id: {seen}\nevent: changed\ndata: {{}}\n\n".encode())


def _still_has_login(request):
    """Returns whether the login still counts. It ends when it is revoked."""
    try:
        return request.services.auth.person_for(request.token) is not None
    except LoginCheckDown:
        return True


LIVE_PATH = "/v1/live"

ROUTES = [
    ("GET", "/v1/sync", get_sync),
    ("GET", LIVE_PATH, get_live),
]
