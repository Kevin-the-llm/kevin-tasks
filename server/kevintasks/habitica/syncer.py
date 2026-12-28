"""Runs the sync with Habitica in the background, with a thread for each person who
connected an account.

A call of the app never waits for Habitica: it changes our store, and wakes the
thread.
"""

import threading
import time

from ..logjson import hide_id, log
from ..store.habitica_accounts import ASKS, LEAVING, ON, REFUSED, UNREACHABLE
from . import HabiticaBusy, HabiticaDown, HabiticaInvalid, HabiticaNotFound, HabiticaRefused
from .dailies import RoundOutdated
from .mapping import ALIAS_START
from .our_tasks import OurTasks
from .round import Disconnected, SyncRound, TooManyMissing

SECONDS_BETWEEN_ROUNDS = 5 * 60

# How often opening the app can start a round.
SECONDS_BETWEEN_ASKED_ROUNDS = 60


# How long stopping waits for a call that is on its way.
SECONDS_TO_STOP = 10


class Stopping(Exception):
    """The service stops, so the round goes on after the next start."""


class PersonSyncer:
    """Keeps one person's tasks in step."""

    def __init__(self, user_id, services, pause=None):
        self.user_id = user_id
        self.services = services
        self.accounts = services.habitica_accounts
        self.links = services.habitica_links
        self.changes = services.changes
        self._pause = pause or self._pause_and_send_recent
        self._news = threading.Event()
        self._stopping = threading.Event()
        self._is_round_wanted = True
        # Up to where the changes in our store went to Habitica.
        self._cursor = 0
        self._thread = threading.Thread(target=self._work, daemon=True)

    def start(self):
        """Starts the thread."""
        self._thread.start()

    def is_alive(self):
        """Returns whether the thread still works for the person."""
        return self._thread.is_alive()

    def stop(self):
        """Waits a little for the call that is on its way."""
        self._stopping.set()
        self._news.set()
        self._thread.join(SECONDS_TO_STOP)

    def wake(self, wants_round=False):
        """Tells the thread that something changed."""
        if wants_round:
            self._is_round_wanted = True
        self._news.set()

    def _work(self):
        """Works until the person disconnects, or the service stops."""
        while not self._stopping.is_set():
            account = self.accounts.find(self.user_id)
            if account is None:
                return
            self._news.clear()
            seconds_to_wait = SECONDS_BETWEEN_ROUNDS
            if account.state not in (REFUSED, ASKS):
                seconds_to_wait = self._work_once()
            if not self._news.wait(seconds_to_wait):
                self._is_round_wanted = True

    def _work_once(self):
        """Runs a round or sends what just changed. Returns how long to wait then."""
        try:
            if self._is_round_wanted:
                self.run_round()
            else:
                self.send_recent()
        except HabiticaBusy as busy:
            # What didn't go out has to wait for the whole of the next round.
            self._is_round_wanted = True
            self._news.clear()
            self._stopping.wait(busy.retry_after)
            return 0
        except Stopping:
            return 0
        except Exception as error:  # Another person's bug must not stop the sync for good.
            log("habitica_failed", user=hide_id(self.user_id), error=type(error).__name__)
            self._count("failed")
        return SECONDS_BETWEEN_ROUNDS

    def run_round(self):
        """Compares everything, and keeps how it went."""
        account = self.accounts.find(self.user_id)
        if account.state == LEAVING:
            self._leave(account)
            return
        self._is_round_wanted = False
        # What changes while the round runs may be sent twice, but never missed.
        cursor = self.changes.latest_for(self.user_id)
        sync_round = self._make_round(account)
        if self._run_safely(sync_round.run):
            self._cursor = max(self._cursor, cursor)
            self._keep_result(
                state=ON, last_sync_at=self.services.tasks.now(), missing_count=0,
                missing_answer=None, not_copied=tuple(sync_round.not_copied))

    def send_recent(self):
        """Sends the tasks that changed since the last time."""
        latest = self.changes.latest_for(self.user_id)
        changed = self.changes.list_since(self.user_id, self._cursor)
        if changed is None or changed.lists:
            # A list can have been turned off, or so much changed that it is quicker.
            self._cursor = latest
            self.wake(wants_round=True)
            return
        if not changed.tasks:
            self._cursor = latest
            return
        account = self.accounts.find(self.user_id)
        if account is None or account.state not in (ON, UNREACHABLE):
            return
        sync_round = self._make_round(account)
        if self._run_safely(lambda: sync_round.send_recent(changed.tasks)):
            self._cursor = latest

    def _make_round(self, account):
        """Makes what does the work, with the settings as they are now."""
        ours = OurTasks(
            self.user_id, self.services.tasks, self.services.task_finisher, self.services.lists)
        time_zone = self.services.people.settings(self.user_id).time_zone
        return SyncRound(
            account, self.services.habitica_client, self.accounts, self.links,
            self.services.habitica_ticks, ours, time_zone, self._pause)

    def _run_safely(self, work):
        """Does the work, and keeps why it stopped. Returns whether it is done."""
        try:
            work()
        except HabiticaRefused:
            self._keep_result(state=REFUSED)
            result = "refused"
        except (HabiticaDown, HabiticaNotFound, HabiticaInvalid) as problem:
            self._keep_result(state=UNREACHABLE)
            result = "down" if isinstance(problem, HabiticaDown) else "failed"
        except TooManyMissing as problem:
            self._keep_result(state=ASKS, missing_count=problem.count)
            result = "asks"
        except RoundOutdated:
            self.wake(wants_round=True)
            result = "outdated"
        except Disconnected:
            result = "disconnected"
        except HabiticaBusy:
            self._count("busy")
            raise
        else:
            result = "done"
        self._count(result)
        return result == "done"

    def _keep_result(self, **fields):
        """Keeps how a round went, unless the person disconnected meanwhile."""
        with self.services.database.transaction():
            account = self.accounts.find(self.user_id)
            if account is not None and account.state != LEAVING:
                self.accounts.change(self.user_id, **fields)

    def _count(self, result):
        """Counts how a round ended."""
        self.services.metrics.increase("kevintasks_habitica_rounds_total", result=result)

    def _pause_and_send_recent(self, seconds):
        """Waits between two changes at Habitica. What the person does meanwhile goes
        out at once."""
        give_up_at = time.monotonic() + seconds
        while time.monotonic() < give_up_at:
            has_news = self._news.wait(give_up_at - time.monotonic())
            if self._stopping.is_set():
                raise Stopping()
            if has_news:
                self._news.clear()
                self.send_recent()

    def _leave(self, account):
        """Deletes what came from us at Habitica, and then forgets the account."""
        client = self.services.habitica_client
        try:
            for link in self.links.everything(self.user_id):
                if self.accounts.find(self.user_id).state != LEAVING:
                    # The person connected it again.
                    self.wake(wants_round=True)
                    return
                self._delete_if_ours(client, account.login, link)
                self.links.remove(link)
        except HabiticaDown:
            # The next round goes on with the rest.
            return
        except HabiticaRefused:
            # Without a login, nothing there can be deleted.
            self._count("refused")
        self._forget_unless_back()

    def _delete_if_ours(self, client, login, link):
        """Deletes a To Do or Daily that we made and that is still there. Only those have
        our alias. One that the person made can be linked too, by its title."""
        try:
            item = client.read_task(login, ALIAS_START + link.item_id)
            client.delete_task(login, item["id"])
        except HabiticaNotFound:
            return

    def _forget_unless_back(self):
        """Forgets the account, unless the person connected it again meanwhile."""
        with self.services.database.transaction():
            if self.accounts.find(self.user_id).state == LEAVING:
                self.accounts.remove(self.user_id)


class HabiticaSyncer:
    """Starts and wakes the threads."""

    def __init__(self, services):
        self.services = services
        self._lock = threading.Lock()
        self._by_user_id = {}
        services.changes.listeners.append(self.notice)

    def start(self):
        """Starts the thread of everyone who connected an account."""
        for user_id in self.services.habitica_accounts.everyone():
            self.want_round(user_id)

    def notice(self, user_id):
        """Wakes a person's thread after a change in our store."""
        with self._lock:
            person_syncer = self._by_user_id.get(user_id)
        if person_syncer is not None:
            person_syncer.wake()

    def want_round(self, user_id):
        """Starts a round now, for somebody who has an account."""
        with self._lock:
            person_syncer = self._by_user_id.get(user_id)
            if person_syncer is None or not person_syncer.is_alive():
                person_syncer = PersonSyncer(user_id, self.services)
                self._by_user_id[user_id] = person_syncer
                person_syncer.start()
                return
        person_syncer.wake(wants_round=True)

    def ask_for_round(self, account):
        """Starts a round because the app was opened, unless there was one just now."""
        last_sync_at = account.last_sync_at or 0
        if self.services.tasks.now() - last_sync_at > SECONDS_BETWEEN_ASKED_ROUNDS:
            self.want_round(account.user_id)

    def stop(self):
        """Waits until nobody's thread writes to the store any more."""
        with self._lock:
            person_syncers = list(self._by_user_id.values())
        for person_syncer in person_syncers:
            person_syncer.stop()
