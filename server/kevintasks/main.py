"""Starts the service. The README lists its settings."""

import os
import signal
import threading
from pathlib import Path

from .api.auth import LibreChatAuth, open_without_redirects, parse_owners
from .api.connection import DEFAULT_VPN_NETWORKS, parse_networks
from .api.server import Services, make_api_server, make_metrics_server
from .google.access import GoogleCodeExchange
from .google.client import GoogleTasksClient
from .habitica.client import HabiticaClient
from .habitica.pacer import Pacer
from .habitica.syncer import HabiticaSyncer
from .housekeeping import Housekeeping
from .logjson import log
from .metrics import Registry
from .store.answers import AnswerStore
from .store.changes import ChangeStore
from .store.crypto import Keyring
from .store.database import Database
from .store.debug_reports import DebugReportStore
from .store.google_import import GoogleImporter
from .store.habitica_accounts import HabiticaAccountStore
from .store.habitica_links import HabiticaLinkStore
from .store.habitica_ticks import HabiticaTickStore
from .store.lists import ListStore
from .store.people import PeopleStore
from .store.task_finishing import TaskFinisher
from .store.task_moves import TaskMover
from .store.tasks import TaskStore
from .times import known_time_zones

DEFAULT_DATABASE = "/data/kevintasks.db"


def read_time_zone(environment):
    """Returns the zone for people who never picked one."""
    time_zone = environment.get("KEVINTASKS_TZ") or environment.get("TZ") or "UTC"
    if time_zone not in known_time_zones():
        raise SystemExit("KEVINTASKS_TZ is not a known time zone.")
    return time_zone


def make_auth(environment):
    """Makes the login check against LibreChat."""
    chat_url = environment.get("KEVINTASKS_CHAT_URL")
    if not chat_url:
        raise SystemExit("KEVINTASKS_CHAT_URL is required.")
    owners = parse_owners(environment.get("KEVINTASKS_OWNERS", ""))
    ca_file = environment.get("KEVINTASKS_CA_FILE") or None
    return LibreChatAuth(chat_url, owners, open_without_redirects(ca_file))


def find_debug_folder(environment):
    """Returns where debug reports go: next to the store, if nothing else is set."""
    store_folder = Path(environment.get("KEVINTASKS_DB", DEFAULT_DATABASE)).parent
    return environment.get("KEVINTASKS_DEBUG_DIR") or store_folder / "debug-reports"


def make_habitica_client(environment):
    """Makes what asks Habitica. Without the setting, this home has no Habitica."""
    maker = environment.get("KEVINTASKS_HABITICA_CLIENT")
    if not maker:
        return None
    return HabiticaClient(open_without_redirects(), Pacer(), maker)


def make_google_access(environment):
    """Makes this server's client at Google. Without it, nobody can import from there."""
    client_id = environment.get("KEVINTASKS_GOOGLE_CLIENT_ID")
    client_secret = environment.get("KEVINTASKS_GOOGLE_CLIENT_SECRET")
    if not client_id or not client_secret:
        return None
    return GoogleCodeExchange(client_id, client_secret, open_without_redirects())


def make_services(environment):
    """Makes everything the calls use, from the environment's settings."""
    auth = make_auth(environment)
    time_zone = read_time_zone(environment)
    keyring = Keyring.from_environment(environment)
    database = Database(environment.get("KEVINTASKS_DB", DEFAULT_DATABASE), keyring)
    changes = ChangeStore(database)
    people = PeopleStore(database, changes, time_zone)
    lists = ListStore(database, changes)
    tasks = TaskStore(database, changes, lists)
    habitica_accounts = HabiticaAccountStore(database, changes)
    habitica_ticks = HabiticaTickStore(database, habitica_accounts, people)
    return Services(
        auth=auth,
        database=database,
        people=people,
        lists=lists,
        tasks=tasks,
        task_mover=TaskMover(tasks),
        task_finisher=TaskFinisher(tasks, people, habitica_ticks),
        google_access=make_google_access(environment),
        google=GoogleTasksClient(open_without_redirects()),
        google_importer=GoogleImporter(database, lists, tasks),
        habitica_accounts=habitica_accounts,
        habitica_links=HabiticaLinkStore(database),
        habitica_ticks=habitica_ticks,
        habitica_client=make_habitica_client(environment),
        changes=changes,
        answers=AnswerStore(database),
        debug_reports=DebugReportStore(find_debug_folder(environment)),
        metrics=Registry(),
        vpn_networks=parse_networks(environment.get("KEVINTASKS_VPN_NETS", DEFAULT_VPN_NETWORKS)),
        service_secret=environment.get("KEVINTASKS_SERVICE_SECRET") or None)


def main():
    """Serves until the process is told to stop."""
    services = make_services(os.environ)
    host = os.environ.get("KEVINTASKS_HOST", "0.0.0.0")
    api_server = make_api_server(services, host, int(os.environ.get("KEVINTASKS_PORT", "8080")))
    metrics_server = make_metrics_server(
        services, host, int(os.environ.get("KEVINTASKS_METRICS_PORT", "9100")))
    threading.Thread(target=metrics_server.serve_forever, daemon=True).start()

    housekeeping = Housekeeping(services.tasks, services.changes, services.answers)
    housekeeping.start()
    if services.habitica_client is not None:
        services.habitica_syncer = HabiticaSyncer(services)
        services.habitica_syncer.start()

    def stop(_signal_number, _frame):
        # shutdown() waits for serve_forever(), which runs on this thread.
        threading.Thread(target=api_server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log("started", port=api_server.server_port)
    api_server.serve_forever()
    metrics_server.shutdown()
    housekeeping.stop()
    if services.habitica_syncer is not None:
        services.habitica_syncer.stop()
    services.database.close()
    log("stopped")


if __name__ == "__main__":
    main()
