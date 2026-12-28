"""Which task belongs to which To Do or Daily at Habitica."""

import dataclasses

from ..habitica.mapping import read_shared, write_shared

COLUMNS = (
    "item_id", "user_id", "task_id", "habitica_id", "kind", "is_done", "done_at_cron", "pending_score")


@dataclasses.dataclass(frozen=True)
class HabiticaLink:
    """One To Do or Daily, and the task that it belongs to.

    is_done says that both sides had it finished the last time. For a Daily that is only
    so until the next reset: done_at_cron is Habitica's lastCron then. pending_score is set
    from just before a tick goes out until we know that it arrived."""

    item_id: str
    user_id: str
    task_id: str
    habitica_id: str
    kind: str
    is_done: bool = False
    done_at_cron: str | None = None
    pending_score: str | None = None

    # The SharedFields that both sides had the last time, or None at first.
    agreed: object = None


class HabiticaLinkStore:
    """Reads and writes the habitica_links table."""

    def __init__(self, database):
        self.database = database

    def everything(self, user_id):
        """Returns all links of a person."""
        rows = self.database.rows(
            "SELECT * FROM habitica_links WHERE user_id = ? ORDER BY item_id", (user_id,))
        return [self._read(row) for row in rows]

    def find(self, item_id):
        """Returns one link, or None."""
        row = self.database.row("SELECT * FROM habitica_links WHERE item_id = ?", (item_id,))
        return None if row is None else self._read(row)

    def list_for_task(self, user_id, task_id):
        """Returns the links of one task."""
        rows = self.database.rows(
            "SELECT * FROM habitica_links WHERE user_id = ? AND task_id = ?", (user_id, task_id))
        return [self._read(row) for row in rows]

    def save(self, link):
        """Keeps a link in place of the one with the same item, and returns it."""
        values = {name: getattr(link, name) for name in COLUMNS}
        values["agreed"] = None
        if link.agreed is not None:
            values["agreed"] = self.database.seal_json(write_shared(link.agreed), _place(link.item_id))
        names = ", ".join((*COLUMNS, "agreed"))
        placeholders = ", ".join(f":{name}" for name in (*COLUMNS, "agreed"))
        self.database.execute(
            f"INSERT OR REPLACE INTO habitica_links ({names}) VALUES ({placeholders})", values)
        return link

    def change(self, link, **fields):
        """Changes some fields of a link, and returns it."""
        return self.save(dataclasses.replace(link, **fields))

    def remove(self, link):
        """Forgets that two tasks belong together."""
        self.database.execute("DELETE FROM habitica_links WHERE item_id = ?", (link.item_id,))
        self.database.execute("DELETE FROM habitica_ticks WHERE series_id = ?", (link.item_id,))

    def _read(self, row):
        """Returns the HabiticaLink of a row."""
        values = {name: row[name] for name in COLUMNS}
        values["is_done"] = bool(row["is_done"])
        agreed = None
        if row["agreed"] is not None:
            agreed = read_shared(self.database.open_json(row["agreed"], _place(row["item_id"])))
        return HabiticaLink(**values, agreed=agreed)


def _place(item_id):
    """Returns where a link's sealed data lives."""
    return f"habitica_links:{item_id}:agreed"
