"""Brings in lists from Google, and remembers what came from there."""

import dataclasses
import uuid

from ..google.repeating import guess_repeating
from .positions import position_after
from .problems import NotFound

LIST = "list"
TASK = "task"


@dataclasses.dataclass(frozen=True)
class ImportReport:
    """What an import did, as in shared/api/openapi.yaml."""

    list_id: str
    added_count: int
    known_count: int

    # Open tasks with a date. At Google they may have a time or repeat.
    to_check: list

    # RepeatingGuesses, also of tasks that came in before.
    maybe_repeating: list


class GoogleImporter:
    """Reads and writes the google_links table."""

    def __init__(self, database, lists, tasks):
        self.database = database
        self.lists = lists
        self.tasks = tasks

    def add_list(self, user_id, google_list_id, title, found_tasks, today):
        """Adds the FoundTasks that never came in before, and changes no other.

        They go into the list that this one went to before, or else into one with the
        same title, or a new one. today is the person's day. Returns an ImportReport."""
        with self.database.transaction():
            list_id = self._find_list(user_id, google_list_id)
            is_known_list = list_id is not None
            if not is_known_list:
                list_id = self._choose_list(user_id, title)
                self._remember(user_id, google_list_id, LIST, list_id)
            new_found_tasks = self._leave_out_known(user_id, found_tasks, is_known_list)
            self.tasks.check_room(user_id, len(new_found_tasks))
            self.tasks.check_room_in_list(list_id, [found.task for found in new_found_tasks])
            new_tasks = []
            for found in new_found_tasks:
                task = dataclasses.replace(found.task, id=str(uuid.uuid4()), list_id=list_id)
                new_tasks.append(self._put_in_place(user_id, task, found.google_parent_id))
                self._remember(user_id, found.google_id, TASK, task.id)
                self.tasks.insert(user_id, new_tasks[-1])
            open_titles = self._list_open_titles(list_id)
        to_check = [task.id for task in new_tasks if task.date and task.completed_at is None]
        return ImportReport(
            list_id, len(new_tasks), len(found_tasks) - len(new_tasks), to_check,
            guess_repeating(found_tasks, open_titles, today))

    def _list_open_titles(self, list_id):
        """Returns the titles of the open tasks in a list, without subtasks."""
        tasks = self.tasks.list_group(list_id, None)
        return [task.title for task in tasks if task.completed_at is None]

    def _leave_out_known(self, user_id, found_tasks, is_known_list):
        """Returns the FoundTasks that never came in before, each of them once."""
        new_found_tasks = {}
        for found in found_tasks:
            known_id = self._find_id(user_id, found.google_id, TASK)
            # Deleting a list here takes its tasks along. They can come again.
            if known_id is not None and (is_known_list or self._is_there(user_id, known_id)):
                continue
            new_found_tasks[found.google_id] = found
        return list(new_found_tasks.values())

    def _find_list(self, user_id, google_list_id):
        """Returns the id of the list that this one went to, if it is still there."""
        list_id = self._find_id(user_id, google_list_id, LIST)
        for task_list in self.lists.everything(user_id):
            if task_list.id == list_id:
                return list_id
        return None

    def _choose_list(self, user_id, title):
        """Returns the id of a list with this title that nothing came into yet, like
        the first list of everyone. Makes one if there is none."""
        rows = self.database.rows(
            "SELECT kevin_id FROM google_links WHERE owner_id = ? AND kind = ?", (user_id, LIST))
        used_ids = {row["kevin_id"] for row in rows}
        for task_list in self.lists.everything(user_id):
            if task_list.title == title and task_list.id not in used_ids:
                return task_list.id
        list_id = str(uuid.uuid4())
        self.lists.add(user_id, list_id, title)
        return list_id

    def _put_in_place(self, user_id, task, google_parent_id):
        """Returns the task under its parent, if it still fits there, and after the
        others."""
        parent_id = None
        if google_parent_id is not None:
            parent_id = self._find_id(user_id, google_parent_id, TASK)
        if parent_id is not None and not self._can_be_under(user_id, task, parent_id):
            parent_id = None
        row = self.database.row(
            "SELECT MAX(position) AS position FROM tasks WHERE list_id = ? AND parent_id IS ?",
            (task.list_id, parent_id))
        position = position_after(row["position"], None)
        return dataclasses.replace(task, parent_id=parent_id, position=position)

    def _can_be_under(self, user_id, task, parent_id):
        """Returns whether a parent takes the task. The person can have changed one
        that came in earlier."""
        try:
            parent = self.tasks.get(user_id, parent_id)
        except NotFound:
            return False
        if parent.list_id != task.list_id or parent.parent_id is not None:
            return False
        return parent.completed_at is None or task.completed_at is not None

    def _is_there(self, user_id, task_id):
        """Returns whether we have a task, also one that can be restored."""
        try:
            self.tasks.get_with_deleted(user_id, task_id)
        except NotFound:
            return False
        return True

    def _find_id(self, user_id, google_id, kind):
        """Returns the id here of something from Google, or None."""
        row = self.database.row(
            "SELECT kevin_id FROM google_links WHERE owner_id = ? AND google_key = ?",
            (user_id, self._make_key(google_id, kind)))
        return None if row is None else row["kevin_id"]

    def _remember(self, user_id, google_id, kind, kevin_id):
        """Keeps where something went. The last place counts."""
        self.database.execute(
            "INSERT INTO google_links (owner_id, google_key, kind, kevin_id) VALUES (?, ?, ?, ?) "
            "ON CONFLICT (owner_id, google_key) DO UPDATE SET kevin_id = excluded.kevin_id",
            (user_id, self._make_key(google_id, kind), kind, kevin_id))

    def _make_key(self, google_id, kind):
        """Returns a blind token. The store shows nobody what came from Google."""
        return self.database.keyring.blind(f"google_{kind}", google_id)
