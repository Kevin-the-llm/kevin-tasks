"""The tasks. A subtask is a task with a parent, and is always in its list."""

import dataclasses
import time

from ..models import Task
from .positions import position_after
from .problems import NotFound, Refused

MOST_TASKS = 100_000
MOST_OPEN_TASKS_IN_LIST = 20_000

SECONDS_DELETED_KEPT = 30 * 24 * 60 * 60
SECONDS_COMPLETED_SENT = 90 * 24 * 60 * 60
COMPLETED_PER_PAGE = 100

# The columns that have a field of Task with the same name.
COLUMNS = (
    "id", "list_id", "parent_id", "position", "date", "time", "deadline", "rrule", "difficulty",
    "starred_at", "completed_at", "revision", "deleted_at", "repeat_start", "series_id", "series_next_date")
SEALED_FIELDS = ("title", "notes", "links", "tags")


class TaskStore:
    """Reads and writes the tasks table. Every call is about one person's tasks."""

    def __init__(self, database, changes, lists, clock=time.time):
        self.database = database
        self.changes = changes
        self.lists = lists
        self.clock = clock

    def now(self):
        """Returns the moment it is, in seconds."""
        return int(self.clock())

    def get(self, user_id, task_id):
        """Returns a task. Raises NotFound for a deleted one or somebody else's."""
        task = self.get_with_deleted(user_id, task_id)
        if task.deleted_at is not None:
            raise NotFound()
        return task

    def get_with_deleted(self, user_id, task_id):
        """Returns a task, also one that can still be restored."""
        row = self.database.row(
            "SELECT * FROM tasks WHERE id = ? AND owner_id = ?", (task_id, user_id))
        if row is None:
            raise NotFound()
        return self._read(row)

    def list_by_id(self, user_id, task_ids):
        """Returns those of the tasks that are there."""
        tasks = []
        for task_id in task_ids:
            row = self.database.row(
                "SELECT * FROM tasks WHERE id = ? AND owner_id = ? AND deleted_at IS NULL",
                (task_id, user_id))
            if row is not None:
                tasks.append(self._read(row))
        return tasks

    def list_for_new_copy(self, user_id):
        """Returns what an app starts with: open tasks, and those finished lately."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE owner_id = ? AND deleted_at IS NULL "
            "AND (completed_at IS NULL OR completed_at >= ?) ORDER BY list_id, position, id",
            (user_id, self.now() - SECONDS_COMPLETED_SENT))
        return [self._read(row) for row in rows]

    def list_open_between(self, user_id, first_day, last_day):
        """Returns the open tasks dated from one day to another, the earliest first."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE owner_id = ? AND date BETWEEN ? AND ? "
            "AND completed_at IS NULL AND deleted_at IS NULL "
            "ORDER BY date, time IS NOT NULL, time, position, id", (user_id, first_day, last_day))
        return [self._read(row) for row in rows]

    def list_open_before(self, user_id, day):
        """Returns the open tasks with a date before a day, the earliest first."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE owner_id = ? AND date < ? "
            "AND completed_at IS NULL AND deleted_at IS NULL "
            "ORDER BY date, time IS NOT NULL, time, position, id", (user_id, day))
        return [self._read(row) for row in rows]

    def list_all_open(self, user_id):
        """Returns the open tasks without subtasks, in the order of the app's lists."""
        rows = self.database.rows(
            "SELECT tasks.* FROM tasks JOIN lists ON lists.id = tasks.list_id "
            "WHERE tasks.owner_id = ? AND tasks.parent_id IS NULL "
            "AND tasks.completed_at IS NULL AND tasks.deleted_at IS NULL "
            "ORDER BY lists.position, tasks.position, tasks.id", (user_id,))
        return [self._read(row) for row in rows]

    def list_finished_since(self, user_id, moment):
        """Returns the tasks finished since a moment, without subtasks, the last one first."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE owner_id = ? AND parent_id IS NULL "
            "AND completed_at >= ? AND deleted_at IS NULL "
            "ORDER BY completed_at DESC, id DESC", (user_id, moment))
        return [self._read(row) for row in rows]

    def list_open_for_habitica(self, user_id):
        """Returns the open tasks that belong in Habitica, without subtasks."""
        rows = self.database.rows(
            "SELECT tasks.* FROM tasks JOIN lists ON lists.id = tasks.list_id "
            "WHERE tasks.owner_id = ? AND lists.is_in_habitica = 1 AND tasks.parent_id IS NULL "
            "AND tasks.completed_at IS NULL AND tasks.deleted_at IS NULL "
            "ORDER BY lists.position, tasks.position, tasks.id", (user_id,))
        return [self._read(row) for row in rows]

    def list_group(self, list_id, parent_id):
        """Returns the tasks with the same list and parent, in their order."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE list_id = ? AND parent_id IS ? AND deleted_at IS NULL "
            "ORDER BY position, id", (list_id, parent_id))
        return [self._read(row) for row in rows]

    def list_subtasks(self, task_id):
        """Returns the subtasks of a task that are not deleted, in their order."""
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE parent_id = ? AND deleted_at IS NULL ORDER BY position, id",
            (task_id,))
        return [self._read(row) for row in rows]

    def list_completed(self, user_id, list_id, before):
        """Returns finished tasks of a list, the last one first, and where the next
        page starts or None. before is the (completed_at, id) that this returned."""
        self.lists.get(user_id, list_id)
        completed_at, task_id = before or (None, None)
        rows = self.database.rows(
            "SELECT * FROM tasks WHERE owner_id = :user_id AND list_id = :list_id "
            "AND completed_at IS NOT NULL AND deleted_at IS NULL "
            "AND (:completed_at IS NULL OR (completed_at, id) < (:completed_at, :task_id)) "
            "ORDER BY completed_at DESC, id DESC LIMIT :limit",
            {"user_id": user_id, "list_id": list_id, "completed_at": completed_at,
             "task_id": task_id, "limit": COMPLETED_PER_PAGE + 1})
        tasks = [self._read(row) for row in rows[:COMPLETED_PER_PAGE]]
        if len(rows) <= COMPLETED_PER_PAGE:
            return tasks, None
        return tasks, (tasks[-1].completed_at, tasks[-1].id)

    def add(self, user_id, task):
        """Makes a task on top of its group. Returns it, and whether it is new.

        A task with this id that is there already stays as it is."""
        with self.database.transaction():
            row = self.database.row("SELECT id FROM tasks WHERE id = ?", (task.id,))
            if row is not None:
                return self.get(user_id, task.id), False
            self.lists.get(user_id, task.list_id)
            if task.parent_id is not None:
                parent = self.open_parent(user_id, task.parent_id)
                task = dataclasses.replace(task, list_id=parent.list_id)
            check_fits(task)
            self.check_room(user_id, 1)
            self.check_room_in_list(task.list_id, [task])
            task = dataclasses.replace(
                task,
                position=self._top_of(task.list_id, task.parent_id),
                repeat_start=_repeat_start(task))
            self.insert(user_id, task)
            return self.get(user_id, task.id), True

    def insert(self, user_id, task):
        """Writes a new row."""
        names = ["owner_id", "data", *COLUMNS]
        placeholders = ", ".join(f":{name}" for name in names)
        self.database.execute(
            f"INSERT INTO tasks ({', '.join(names)}) VALUES ({placeholders})",
            {"owner_id": user_id, **self._write(task)})
        self.changes.add_task(user_id, task.id)

    def save(self, user_id, task):
        """Writes a changed task, and returns it with its new revision."""
        task = dataclasses.replace(task, revision=task.revision + 1)
        assignments = ", ".join(f"{name} = :{name}" for name in ("data", *COLUMNS))
        self.database.execute(
            f"UPDATE tasks SET {assignments} WHERE id = :id AND owner_id = :owner_id",
            {"owner_id": user_id, **self._write(task)})
        self.changes.add_task(user_id, task.id)
        return task

    def change(self, user_id, task_id, fields):
        """Changes some fields of a task, and returns it.

        fields can hold is_starred, which keeps the moment of a star it has."""
        with self.database.transaction():
            task = self.get(user_id, task_id)
            changed = dataclasses.replace(task, **self._with_star(task, fields))
            check_fits(changed)
            if (changed.rrule, changed.date) != (task.rrule, task.date):
                changed = dataclasses.replace(changed, repeat_start=_repeat_start(changed))
            return self.save(user_id, changed)

    def _with_star(self, task, fields):
        """Returns the fields with starred_at in place of is_starred."""
        fields = dict(fields)
        if "is_starred" not in fields:
            return fields
        is_starred = fields.pop("is_starred")
        fields["starred_at"] = None
        if is_starred:
            fields["starred_at"] = self.now() if task.starred_at is None else task.starred_at
        return fields

    def open_parent(self, user_id, parent_id):
        """Returns the task that is about to get an open subtask.

        A finished one is opened, because it has something left to do."""
        parent = self.get(user_id, parent_id)
        if parent.parent_id is not None:
            raise Refused("too_deep")
        if parent.completed_at is None:
            return parent
        return self.save_opened(user_id, parent)

    def save_opened(self, user_id, task):
        """Opens a finished task, and returns it.

        A finished copy of a repeating task then becomes a task of its own."""
        return self.save(user_id, dataclasses.replace(
            task, completed_at=None, series_id=None, series_next_date=None))

    def remove(self, user_id, task_id):
        """Removes a task for good. It can't be restored."""
        self.database.execute("DELETE FROM tasks WHERE id = ? AND owner_id = ?", (task_id, user_id))
        self.changes.add_task(user_id, task_id)

    def delete(self, user_id, task_id):
        """Deletes a task and its subtasks. They can be restored for 30 days."""
        with self.database.transaction():
            deleted_at = self.now()
            for task in [self.get(user_id, task_id), *self.list_subtasks(task_id)]:
                self.save(user_id, dataclasses.replace(task, deleted_at=deleted_at))

    def restore(self, user_id, task_id):
        """Brings back a deleted task, with the subtasks that were deleted with it.

        Returns every task that changed, or the task when it was not deleted."""
        with self.database.transaction():
            task = self.get_with_deleted(user_id, task_id)
            if task.deleted_at is None:
                return [task]
            if task.parent_id is not None:
                # The parent can have moved to another list in the meantime.
                parent = self._get_parent_for_restore(user_id, task)
                task = dataclasses.replace(task, list_id=parent.list_id)
            rows = self.database.rows(
                "SELECT * FROM tasks WHERE parent_id = ? AND deleted_at = ?", (task_id, task.deleted_at))
            deleted_tasks = [task]
            for row in rows:
                deleted_tasks.append(self._read(row))
            self.check_room_in_list(task.list_id, deleted_tasks)
            restored = []
            for deleted_task in deleted_tasks:
                restored.append(self.save(user_id, dataclasses.replace(deleted_task, deleted_at=None)))
            return restored

    def _get_parent_for_restore(self, user_id, subtask):
        """Returns the parent, or stops a subtask that no longer fits there."""
        if subtask.completed_at is None:
            return self.open_parent(user_id, subtask.parent_id)
        return self.get(user_id, subtask.parent_id)

    def clear_completed(self, user_id, list_id):
        """Deletes the finished tasks of a list. Returns how many there were."""
        with self.database.transaction():
            self.lists.get(user_id, list_id)
            rows = self.database.rows(
                "SELECT * FROM tasks WHERE owner_id = ? AND list_id = ? "
                "AND completed_at IS NOT NULL AND deleted_at IS NULL", (user_id, list_id))
            deleted_at = self.now()
            for row in rows:
                self.save(user_id, dataclasses.replace(self._read(row), deleted_at=deleted_at))
            return len(rows)

    def forget_deleted(self):
        """Removes the tasks that can't be restored any more."""
        self.database.execute(
            "DELETE FROM tasks WHERE deleted_at < ?", (self.now() - SECONDS_DELETED_KEPT,))

    def check_room(self, user_id, new_count):
        """Stops a person from filling the store."""
        row = self.database.row("SELECT COUNT(*) AS count FROM tasks WHERE owner_id = ?", (user_id,))
        if row["count"] + new_count > MOST_TASKS:
            raise Refused("too_many")

    def check_room_in_list(self, list_id, new_tasks):
        """Stops a list from getting too long to show with the new tasks."""
        new_count = len([task for task in new_tasks if task.completed_at is None])
        row = self.database.row(
            "SELECT COUNT(*) AS count FROM tasks "
            "WHERE list_id = ? AND completed_at IS NULL AND deleted_at IS NULL", (list_id,))
        if new_count > 0 and row["count"] + new_count > MOST_OPEN_TASKS_IN_LIST:
            raise Refused("too_many")

    def _top_of(self, list_id, parent_id):
        """Returns the position before all others of a group."""
        row = self.database.row(
            "SELECT MIN(position) AS position FROM tasks WHERE list_id = ? AND parent_id IS ?",
            (list_id, parent_id))
        return position_after(None, row["position"])

    def _write(self, task):
        """Returns the values of a task's row."""
        values = {name: getattr(task, name) for name in COLUMNS}
        words = {name: getattr(task, name) for name in SEALED_FIELDS}
        values["data"] = self.database.seal_json(words, _data_place(task.id))
        return values

    def _read(self, row):
        """Returns the Task of a row."""
        values = {name: row[name] for name in COLUMNS}
        words = self.database.open_json(row["data"], _data_place(row["id"]))
        return Task(
            **values,
            title=words["title"],
            notes=words["notes"],
            links=tuple(words["links"]),
            # Tasks from before there were tags don't have it.
            tags=tuple(words.get("tags", ())))


def check_fits(task):
    """Refuses a task whose fields don't go together."""
    if task.date is None and (task.time is not None or task.rrule is not None):
        raise Refused("needs_date")
    if task.rrule is None:
        return
    if task.deadline is not None:
        raise Refused("repeats_with_deadline")
    if task.parent_id is not None:
        raise Refused("subtask_repeats")


def _repeat_start(task):
    """Returns the day that a task's rule counts from, or None without a rule."""
    if task.rrule is None:
        return None
    return task.date


def _data_place(task_id):
    """Returns where a task's sealed data lives."""
    return f"tasks:{task_id}:data"
