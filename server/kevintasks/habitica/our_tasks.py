"""Makes the changes from Habitica in our own store.

They go through the store like those of the app, so every device hears of them.
"""

import dataclasses
import uuid

from ..models import Task
from ..store.positions import spread_out
from ..store.problems import NotFound
from ..store.task_finishing import name_copy
from .mapping import NO_TITLE, day_field_of, item_id_of_subtask, to_habitica, write_day_change


class OurTasks:
    """The tasks of one person, as the sync sees and changes them. Several changes
    that belong together need a transaction around them."""

    def __init__(self, user_id, tasks, finisher, lists):
        self.user_id = user_id
        self.tasks = tasks
        self.finisher = finisher
        self.lists = lists

    def find(self, task_id):
        """Returns a task that has a place in Habitica, or None.

        A subtask has none of its own, and neither has a list that is turned off."""
        try:
            task = self.tasks.get(self.user_id, task_id)
            is_in_habitica = self.lists.get(self.user_id, task.list_id).is_in_habitica
        except NotFound:
            return None
        if task.parent_id is not None or not is_in_habitica:
            return None
        return task

    def read_shared(self, task):
        """Returns what Habitica should know of a task."""
        return to_habitica(task, self.tasks.list_subtasks(task.id))

    def add(self, habitica_id, shared, list_id, rule=None):
        """Makes a task for a To Do or Daily from Habitica, and returns it. With a rule,
        the day is its first date.

        It gets Habitica's id. When we still have it, that one is returned. A deleted one
        stays deleted, because its old values would go to Habitica as changes."""
        old_task = self.find(habitica_id)
        if old_task is not None:
            return old_task
        new_task = Task(
            id=self._find_free_id(habitica_id), list_id=list_id, title=shared.title, notes=shared.notes,
            date=shared.day, difficulty=shared.difficulty, rrule=rule)
        task, _is_new = self.tasks.add(self.user_id, new_task)
        self._change_subtasks(task, shared.checklist)
        return task

    def _find_with_deleted(self, task_id):
        """Returns a task of the person, also a deleted one, or None."""
        try:
            return self.tasks.get_with_deleted(self.user_id, task_id)
        except NotFound:
            return None

    def _find_free_id(self, wanted_id):
        """Returns the id, or a new one when somebody else has a task with it."""
        row = self.tasks.database.row("SELECT 1 FROM tasks WHERE id = ?", (wanted_id,))
        return wanted_id if row is None else str(uuid.uuid4())

    def change(self, task, changes):
        """Makes the changes that merge() found for us."""
        fields = {}
        for name in ("title", "notes", "difficulty"):
            if name in changes:
                fields[name] = changes[name]
        if "day" in changes:
            fields |= write_day_change(task, changes["day"], day_field_of(task))
        if fields:
            task = self.tasks.change(self.user_id, task.id, fields)
        if "checklist" in changes:
            self._change_subtasks(task, changes["checklist"])

    def _change_subtasks(self, task, checklist):
        """Makes the subtasks of a task like a checklist."""
        subtasks = {item_id_of_subtask(subtask): subtask for subtask in self.tasks.list_subtasks(task.id)}
        wanted_ids = {item.id for item in checklist}
        for item_id, subtask in subtasks.items():
            if item_id not in wanted_ids:
                self.tasks.delete(self.user_id, subtask.id)
        positions = spread_out([item.id for item in checklist])
        is_in_order = self._is_in_order(checklist, subtasks)
        for item in checklist:
            subtask = subtasks.get(item.id)
            if subtask is None:
                self._add_subtask(task, item, positions[item.id])
                continue
            changed = self._tick(task, dataclasses.replace(subtask, title=_title_of(item, subtask)), item)
            if not is_in_order:
                changed = dataclasses.replace(changed, position=positions[item.id])
            if changed != subtask:
                self.tasks.save(self.user_id, changed)

    def _is_in_order(self, checklist, subtasks):
        """Returns whether the subtasks have the order of the checklist, with nothing
        new in between."""
        known_ids = [item_id for item_id in subtasks if item_id in {item.id for item in checklist}]
        return known_ids == [item.id for item in checklist]

    def _add_subtask(self, task, item, position):
        """Makes a subtask for an item of a checklist. It has the item's id."""
        old_subtask = self._find_with_deleted(item.id)
        if old_subtask is not None and old_subtask.deleted_at is not None:
            old_subtask = dataclasses.replace(
                old_subtask, deleted_at=None, parent_id=task.id, list_id=task.list_id,
                position=position, title=item.text)
            self.tasks.save(self.user_id, self._tick(task, old_subtask, item))
            return
        self.tasks.check_room(self.user_id, 1)
        subtask = Task(
            id=self._find_free_id(item.id), list_id=task.list_id, parent_id=task.id, position=position,
            title=item.text)
        self.tasks.insert(self.user_id, self._tick(task, subtask, item))

    def _tick(self, task, subtask, item):
        """Returns a subtask that is finished if its item is ticked. A finished task has
        no open subtasks."""
        completed_at = None
        if item.is_ticked or task.completed_at is not None:
            completed_at = subtask.completed_at or task.completed_at or self.tasks.now()
        return dataclasses.replace(subtask, completed_at=completed_at)

    def finish(self, task):
        """Finishes a task and its open subtasks. Returns what is finished then: the task,
        or the copy of a repeating one."""
        return self.finisher.complete(self.user_id, task.id, task.date)[0]

    def skip(self, task):
        """Moves a repeating task to its next date without finishing it."""
        self.finisher.skip(self.user_id, task.id, task.date)

    def go_to_date(self, task, date):
        """Moves a repeating task to a date of its rule."""
        self.finisher.go_to_next_date(self.user_id, task, date.isoformat())

    def change_rule(self, task, rule, date):
        """Gives a repeating task another rule, and the first date by it."""
        self.tasks.change(self.user_id, task.id, {"rrule": rule, "date": date.isoformat()})

    def is_finished(self, copy_id):
        """Returns whether something is a finished copy of a repeating task, also when it
        was deleted. One that was opened again isn't."""
        copy = self._find_with_deleted(copy_id)
        return copy is not None and copy.completed_at is not None and copy.series_id is not None

    def has_finished_date(self, task, date):
        """Returns whether a date of a repeating task was finished."""
        return self.is_finished(name_copy(task, date.isoformat()))

    def reopen_by_id(self, copy_id):
        """Opens the finished copy of a repeating task, unless it is gone."""
        try:
            self.finisher.reopen(self.user_id, copy_id)
        except NotFound:
            return

    def reopen(self, task):
        """Opens a finished task again."""
        self.finisher.reopen(self.user_id, task.id)

    def delete(self, task):
        """Deletes a task. The person can restore it for 30 days."""
        self.tasks.delete(self.user_id, task.id)


def _title_of(item, subtask):
    """Returns the title for a subtask. One without a title stays like that."""
    if item.text == NO_TITLE and not subtask.title:
        return subtask.title
    return item.text
