"""The lists that tasks are in."""

import uuid

from ..models import TaskList
from .positions import place_after, position_after, spread_out
from .problems import NotFound, Refused

FIRST_TITLE = "My Tasks"
FIRST_SORT = "mine"
MOST_LISTS = 500


class ListStore:
    """Reads and writes the lists table. Every call is about one person's lists."""

    def __init__(self, database, changes):
        self.database = database
        self.changes = changes

    def everything(self, user_id):
        """Returns the person's lists in their order."""
        rows = self.database.rows(
            "SELECT * FROM lists WHERE owner_id = ? ORDER BY position, id", (user_id,))
        return [self._read(row) for row in rows]

    def get(self, user_id, list_id):
        """Returns one list. Raises NotFound for somebody else's."""
        row = self.database.row(
            "SELECT * FROM lists WHERE id = ? AND owner_id = ?", (list_id, user_id))
        if row is None:
            raise NotFound()
        return self._read(row)

    def has_default(self, user_id):
        """Returns whether a person has a default list. It can't be deleted."""
        row = self.database.row(
            "SELECT 1 FROM lists WHERE owner_id = ? AND is_default = 1", (user_id,))
        return row is not None

    def get_default(self, user_id):
        """Returns the default list."""
        row = self.database.row(
            "SELECT * FROM lists WHERE owner_id = ? AND is_default = 1", (user_id,))
        if row is None:
            raise NotFound()
        return self._read(row)

    def ensure_default(self, user_id):
        """Makes the first list of a person who has none."""
        with self.database.transaction():
            if not self.everything(user_id):
                self._insert(user_id, str(uuid.uuid4()), FIRST_TITLE, is_default=True)

    def add(self, user_id, list_id, title):
        """Makes a list at the end. Returns it, and whether it is new.

        A list with this id that is there already stays as it is."""
        with self.database.transaction():
            row = self.database.row("SELECT owner_id FROM lists WHERE id = ?", (list_id,))
            if row is not None:
                return self.get(user_id, list_id), False
            if len(self.everything(user_id)) >= MOST_LISTS:
                raise Refused("too_many")
            self._insert(user_id, list_id, title, is_default=False)
            return self.get(user_id, list_id), True

    def find_or_add(self, user_id, title):
        """Returns the first list with a title, and makes it when there is none.
        Capital letters make no difference."""
        with self.database.transaction():
            for task_list in self.everything(user_id):
                if task_list.title.casefold() == title.casefold():
                    return task_list
            task_list, _is_new = self.add(user_id, str(uuid.uuid4()), title)
            return task_list

    def _insert(self, user_id, list_id, title, is_default):
        """Writes a new list after the others."""
        row = self.database.row(
            "SELECT MAX(position) AS position FROM lists WHERE owner_id = ?", (user_id,))
        self.database.execute(
            "INSERT INTO lists (id, owner_id, position, sort, is_default, revision, data) "
            "VALUES (?, ?, ?, ?, ?, 1, ?)",
            (list_id, user_id, position_after(row["position"], None), FIRST_SORT, is_default,
             self._seal(list_id, title)))
        self.changes.add_list(user_id, list_id)

    def change(self, user_id, list_id, fields):
        """Changes some fields of a list, and returns it."""
        with self.database.transaction():
            task_list = self.get(user_id, list_id)
            title = fields.get("title", task_list.title)
            sort = fields.get("sort", task_list.sort)
            is_in_habitica = fields.get("is_in_habitica", task_list.is_in_habitica)
            if not is_in_habitica:
                self._check_habitica_can_do_without(user_id, list_id)
            self.database.execute(
                "UPDATE lists SET sort = ?, is_in_habitica = ?, data = ?, revision = revision + 1 "
                "WHERE id = ?", (sort, is_in_habitica, self._seal(list_id, title), list_id))
            self.changes.add_list(user_id, list_id)
            return self.get(user_id, list_id)

    def move(self, user_id, list_id, previous_id):
        """Puts a list right after another one, or first with None."""
        with self.database.transaction():
            self.get(user_id, list_id)
            others = [other for other in self.everything(user_id) if other.id != list_id]
            position = place_after(others, previous_id)
            if position is None:
                for other_id, new_position in spread_out([other.id for other in others]).items():
                    self._set_position(user_id, other_id, new_position)
                others = [other for other in self.everything(user_id) if other.id != list_id]
                position = place_after(others, previous_id)
            self._set_position(user_id, list_id, position)
            return self.get(user_id, list_id)

    def _set_position(self, user_id, list_id, position):
        """Writes where a list is."""
        self.database.execute(
            "UPDATE lists SET position = ?, revision = revision + 1 WHERE id = ?", (position, list_id))
        self.changes.add_list(user_id, list_id)

    def delete(self, user_id, list_id):
        """Deletes a list and its tasks for good. The default list has to stay."""
        with self.database.transaction():
            if self.get(user_id, list_id).is_default:
                raise Refused("default_list")
            self._check_habitica_can_do_without(user_id, list_id)
            self.database.execute("DELETE FROM lists WHERE id = ?", (list_id,))
            self.changes.add_list(user_id, list_id)

    def _check_habitica_can_do_without(self, user_id, list_id):
        """Refuses when new tasks from Habitica go to this list."""
        row = self.database.row(
            "SELECT 1 FROM habitica_accounts "
            "WHERE user_id = ? AND new_tasks_list_id = ? AND state != 'leaving'",
            (user_id, list_id))
        if row is not None:
            raise Refused("habitica_list")

    def _seal(self, list_id, title):
        """Encrypts what a list says."""
        return self.database.seal_json({"title": title}, _data_place(list_id))

    def _read(self, row):
        """Returns the TaskList of a row."""
        return TaskList(
            id=row["id"],
            title=self.database.open_json(row["data"], _data_place(row["id"]))["title"],
            position=row["position"],
            sort=row["sort"],
            is_default=bool(row["is_default"]),
            is_in_habitica=bool(row["is_in_habitica"]),
            revision=row["revision"])


def _data_place(list_id):
    """Returns where a list's sealed data lives."""
    return f"lists:{list_id}:data"
