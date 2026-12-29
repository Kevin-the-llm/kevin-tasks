"""A running service with made-up people, for the API tests."""

import http.client
import json
import tempfile
import threading
import time

from kevintasks.api.auth import LoginCheckDown, user_id_for
from kevintasks.api.connection import DEFAULT_VPN_NETWORKS, parse_networks
from kevintasks.api.server import Services, make_api_server
from kevintasks.google.client import GoogleTasksClient
from kevintasks.housekeeping import Housekeeping
from kevintasks.metrics import Registry
from kevintasks.models import Person
from kevintasks.store.answers import AnswerStore
from kevintasks.store.changes import ChangeStore
from kevintasks.store.crypto import Keyring
from kevintasks.store.database import Database
from kevintasks.store.debug_reports import DebugReportStore
from kevintasks.store.google_import import GoogleImporter
from kevintasks.store.habitica_accounts import HabiticaAccountStore
from kevintasks.store.habitica_links import HabiticaLinkStore
from kevintasks.store.habitica_ticks import HabiticaTickStore
from kevintasks.store.lists import ListStore
from kevintasks.store.people import PeopleStore
from kevintasks.store.task_finishing import TaskFinisher
from kevintasks.store.task_moves import TaskMover
from kevintasks.store.tasks import TaskStore

STORE_KEY = bytes(range(32))
ALEX = Person(user_id_for("alex@example.com"), "Alex")
SAM = Person(user_id_for("sam@example.com"), "Sam")


class FakeAuth:
    """Knows Alex and Sam by the tokens "alex" and "sam"."""

    def __init__(self):
        self.people_by_token = {"alex": ALEX, "sam": SAM}
        self.owners = {ALEX.id, SAM.id, "u_new@example.com"}
        self.is_down = False

    def is_owner(self, user_id):
        return user_id in self.owners

    def person_for(self, token):
        if self.is_down:
            raise LoginCheckDown()
        return self.people_by_token.get(token)


def run_housekeeping(service):
    """Does what the service does by itself once a day."""
    services = service.services
    Housekeeping(services.tasks, services.changes, services.answers).run_once()


def wait_until(is_true):
    """Waits for what the server does after its answer, like its log line."""
    deadline = time.monotonic() + 5
    while not is_true() and time.monotonic() < deadline:
        time.sleep(0.01)


def refuse_to_open(_request, timeout):
    """Keeps tests away from the internet."""
    raise OSError(f"No internet in {timeout} seconds")


def make_database():
    """Makes an empty store in memory."""
    return Database(":memory:", Keyring(STORE_KEY))


class ServiceForTests:
    """The real API over an empty store, on a free port."""

    def __init__(self, test_case):
        self.auth = FakeAuth()
        self.database = make_database()
        changes = ChangeStore(self.database)
        people = PeopleStore(self.database, changes, "Europe/Paris")
        lists = ListStore(self.database, changes)
        tasks = TaskStore(self.database, changes, lists)
        habitica_accounts = HabiticaAccountStore(self.database, changes)
        habitica_ticks = HabiticaTickStore(self.database, habitica_accounts, people)
        debug_folder = tempfile.TemporaryDirectory()
        test_case.addCleanup(debug_folder.cleanup)
        self.services = Services(
            auth=self.auth,
            database=self.database,
            people=people,
            lists=lists,
            tasks=tasks,
            task_mover=TaskMover(tasks),
            task_finisher=TaskFinisher(tasks, people, habitica_ticks),
            google_access=None,
            google=GoogleTasksClient(refuse_to_open),
            google_importer=GoogleImporter(self.database, lists, tasks),
            habitica_accounts=habitica_accounts,
            habitica_links=HabiticaLinkStore(self.database),
            habitica_ticks=habitica_ticks,
            changes=changes,
            answers=AnswerStore(self.database),
            debug_reports=DebugReportStore(debug_folder.name),
            metrics=Registry(),
            vpn_networks=parse_networks(DEFAULT_VPN_NETWORKS))
        self.server = make_api_server(self.services, "127.0.0.1", 0)
        # A short poll, so each test stops its server at once.
        threading.Thread(target=self.server.serve_forever, args=(0.01,), daemon=True).start()
        test_case.addCleanup(self.database.close)
        test_case.addCleanup(self.server.server_close)
        test_case.addCleanup(self.server.shutdown)

    def call(self, method, path, body=None, token="alex", headers=None):
        """Makes one call. Returns the status and the JSON answer."""
        all_headers = dict(headers or {})
        if token:
            all_headers["Authorization"] = "Bearer " + token
        encoded_body = None
        if body is not None:
            encoded_body = json.dumps(body)
            all_headers.setdefault("Content-Type", "application/json")
        connection = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=10)
        try:
            connection.request(method, path, encoded_body, all_headers)
            response = connection.getresponse()
            return response.status, json.loads(response.read())
        finally:
            connection.close()
