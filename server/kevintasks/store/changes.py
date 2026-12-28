"""The change log: which tasks, lists and settings changed, in order.

An app that has seen everything up to some seq asks what came after it. That seq
is the cursor of /v1/sync and the event id of /v1/live. Each change belongs to one
person, and nobody else hears of it.
"""

import dataclasses
import threading
import time

SECONDS_KEPT = 90 * 24 * 60 * 60

# After this many changes, like an import, starting again is quicker.
MOST_CHANGES = 1000


@dataclasses.dataclass(frozen=True)
class ChangedIds:
    """The ids of what changed since a cursor, each once."""

    tasks: list
    lists: list


class ChangeStore:
    """Reads and writes the changes table, and wakes the live connections."""

    def __init__(self, database, clock=time.time):
        self.database = database
        self.clock = clock
        self._news = threading.Condition()
        self._news_count = 0

        # Called with the person's id after each change, while the store's lock is held.
        self.listeners = []

    def add_task(self, user_id, task_id):
        """Notes that a task changed, came or went."""
        self._add(user_id, task_id=task_id)

    def add_list(self, user_id, list_id):
        """Notes that a list changed, came or went."""
        self._add(user_id, list_id=list_id)

    def add_settings(self, user_id):
        """Notes that a person's settings changed."""
        self._add(user_id)

    def _add(self, user_id, task_id=None, list_id=None):
        """Writes one change."""
        self.database.execute(
            "INSERT INTO changes (changed_at, user_id, task_id, list_id) VALUES (?, ?, ?, ?)",
            (int(self.clock()), user_id, task_id, list_id))
        self._tell()
        for listener in self.listeners:
            listener(user_id)

    def _tell(self):
        """Wakes everyone in wait(). They read the log after this transaction,
        because it holds the store's lock."""
        with self._news:
            self._news_count += 1
            self._news.notify_all()

    def latest(self):
        """Returns the newest seq of anyone, or 0."""
        return self.database.row("SELECT COALESCE(MAX(seq), 0) AS seq FROM changes")["seq"]

    def latest_for(self, user_id):
        """Returns the newest seq that is for this person, or 0."""
        row = self.database.row(
            "SELECT COALESCE(MAX(seq), 0) AS seq FROM changes WHERE user_id = ?", (user_id,))
        return row["seq"]

    def list_since(self, user_id, cursor):
        """Returns the ChangedIds after cursor.

        Returns None when the app has to start again: the log doesn't go back that
        far, the cursor is from another store, or there are too many."""
        oldest = self.database.row("SELECT COALESCE(MIN(seq), 1) AS seq FROM changes")["seq"]
        if cursor < oldest - 1 or cursor > self.latest():
            return None
        rows = self.database.rows(
            "SELECT DISTINCT task_id, list_id FROM changes WHERE user_id = ? AND seq > ? LIMIT ?",
            (user_id, cursor, MOST_CHANGES + 1))
        if len(rows) > MOST_CHANGES:
            return None
        task_ids = [row["task_id"] for row in rows if row["task_id"] is not None]
        list_ids = [row["list_id"] for row in rows if row["list_id"] is not None]
        return ChangedIds(task_ids, list_ids)

    def wait(self, user_id, seen, timeout):
        """Waits until there is a change for the person after the seq seen.

        Returns its seq, or None when nothing came in timeout seconds."""
        deadline = time.monotonic() + timeout
        while True:
            with self._news:
                news_count = self._news_count
            latest = self.latest_for(user_id)
            if latest > seen:
                return latest
            with self._news:
                seconds_left = deadline - time.monotonic()
                has_news = self._news.wait_for(lambda: self._news_count != news_count, seconds_left)
            if not has_news:
                return None

    def forget_old(self):
        """Removes old changes. The newest one stays, so that seq can't start over
        from the app's view."""
        self.database.execute(
            "DELETE FROM changes WHERE changed_at < ? AND seq < (SELECT MAX(seq) FROM changes)",
            (int(self.clock()) - SECONDS_KEPT,))
