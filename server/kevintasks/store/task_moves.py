"""Moves tasks to another place, list or parent."""

import dataclasses

from .positions import place_after, spread_out
from .problems import Refused
from .tasks import check_fits


class TaskMover:
    """Changes where tasks are."""

    def __init__(self, tasks):
        self.tasks = tasks

    def move(self, user_id, task_id, list_id, parent_id, previous_id):
        """Puts a task right after another one of the same list and parent, or
        first with None. Its subtasks come along."""
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            self.tasks.lists.get(user_id, list_id)
            subtasks = self.tasks.list_subtasks(task_id)
            if parent_id is not None:
                list_id = self._check_parent(user_id, task, subtasks, parent_id)
            if list_id != task.list_id:
                self.tasks.check_room_in_list(list_id, [task, *subtasks])
            moved = dataclasses.replace(task, list_id=list_id, parent_id=parent_id)
            check_fits(moved, has_subtasks=bool(subtasks))
            position = self._make_place(user_id, moved, previous_id)
            if list_id != task.list_id:
                for subtask in subtasks:
                    self.tasks.save(user_id, dataclasses.replace(subtask, list_id=list_id))
            return self.tasks.save(user_id, dataclasses.replace(moved, position=position))

    def _check_parent(self, user_id, task, subtasks, parent_id):
        """Refuses a parent that a task can't have. Returns the parent's list."""
        if subtasks or parent_id == task.id:
            raise Refused("too_deep")
        if task.completed_at is None:
            return self.tasks.open_parent(user_id, parent_id).list_id
        parent = self.tasks.get(user_id, parent_id)
        if parent.parent_id is not None:
            raise Refused("too_deep")
        if parent.rrule is not None:
            raise Refused("repeats_with_subtasks")
        return parent.list_id

    def _make_place(self, user_id, moved, previous_id):
        """Returns the new position, after making room for it if there is none."""
        others = self._list_others(moved)
        position = place_after(others, previous_id)
        if position is not None:
            return position
        new_positions = spread_out([other.id for other in others])
        for other in others:
            self.tasks.save(user_id, dataclasses.replace(other, position=new_positions[other.id]))
        return place_after(self._list_others(moved), previous_id)

    def _list_others(self, moved):
        """Returns the tasks that the moved one comes between."""
        group = self.tasks.list_group(moved.list_id, moved.parent_id)
        return [other for other in group if other.id != moved.id]
