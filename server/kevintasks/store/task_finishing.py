"""Finishes tasks, and opens them again.

A repeating task is one row with its current date. Finishing it leaves a finished
copy of it behind, with copies of its subtasks, and moves the row to its next date.
Its own subtasks are then open again.
"""

import dataclasses
import datetime
import uuid

from ..repeats import next_date
from ..times import DAY_FORMAT, day_in_zone
from .problems import NotFound, NotRepeating


# A phone that was away longer than this gets the server's time.
SECONDS_AWAY = 7 * 24 * 60 * 60


class TaskFinisher:
    """Changes whether tasks are finished. Each call returns every task that
    changed, or the task as it is when nothing did."""

    def __init__(self, tasks, people, habitica_ticks):
        self.tasks = tasks
        self.people = people
        self.habitica_ticks = habitica_ticks

    def complete(self, user_id, task_id, date, finished_at=None):
        """Finishes a task and its open subtasks at the same moment.

        date is the one the app showed. Only a repeating task needs it. finished_at is
        the moment on the phone."""
        completed_at = self._check_moment(finished_at)
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            if task.completed_at is not None:
                return [task]
            if task.rrule is None:
                return self._finish(user_id, task, completed_at)
            if task.date != date:
                return self._finish_past_date(user_id, task, date, completed_at)
            following_date = self._following_date(user_id, task)
            if following_date is None:
                return self._finish(user_id, task, completed_at)
            copies = self._leave_copies(user_id, task, following_date, completed_at)
            return copies + self.go_to_next_date(user_id, task, following_date)

    def _check_moment(self, finished_at):
        """Returns when a task was finished. A phone's clock can be wrong."""
        now = self.tasks.now()
        if finished_at is None or not now - SECONDS_AWAY <= finished_at <= now:
            return now
        return finished_at

    def _finish_past_date(self, user_id, task, date, completed_at):
        """Leaves a finished copy for a date that a repeating task moved past without
        one. The task itself stays as it is."""
        # Before repeat_start, the person gave the task another date by hand.
        is_past = date is not None and task.repeat_start <= date < task.date
        if not is_past or self._has_copy(user_id, task, date):
            return [task]
        past_task = dataclasses.replace(task, date=date)
        return [*self._leave_copies(user_id, past_task, None, completed_at), task]

    def _has_copy(self, user_id, task, date):
        """Returns whether a date was finished before, also when that was deleted."""
        try:
            self.tasks.get_with_deleted(user_id, name_copy(task, date))
        except NotFound:
            return False
        return True

    def skip(self, user_id, task_id, date):
        """Moves a repeating task to its next date without finishing it."""
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            if task.rrule is None:
                raise NotRepeating()
            if task.completed_at is not None or task.date != date:
                return [task]
            following_date = self._following_date(user_id, task)
            if following_date is None:
                return self._finish(user_id, task, self.tasks.now())
            return self.go_to_next_date(user_id, task, following_date)

    def _finish(self, user_id, task, completed_at):
        """Finishes a task itself, and its open subtasks."""
        finished = [self.tasks.save(user_id, dataclasses.replace(task, completed_at=completed_at))]
        for subtask in self.tasks.list_subtasks(task.id):
            if subtask.completed_at is None:
                finished_subtask = dataclasses.replace(subtask, completed_at=completed_at)
                finished.append(self.tasks.save(user_id, finished_subtask))
        return finished

    def _following_date(self, user_id, task):
        """Returns the date after a repeating task's current one, or None."""
        time_zone = self.people.settings(user_id).time_zone
        following_date = next_date(
            task.rrule,
            repeat_start=datetime.date.fromisoformat(task.repeat_start),
            current_date=datetime.date.fromisoformat(task.date),
            today=day_in_zone(self.tasks.now(), time_zone))
        if following_date is None:
            return None
        return following_date.strftime(DAY_FORMAT)

    def _leave_copies(self, user_id, task, following_date, completed_at):
        """Makes the finished copies of a repeating task and its subtasks, for the
        date of the task. A subtask that was ticked before keeps its moment."""
        finished_task = dataclasses.replace(
            task,
            id=name_copy(task, task.date),
            rrule=None,
            repeat_start=None,
            completed_at=completed_at,
            series_id=task.id,
            series_next_date=following_date)
        copies = [self._save_copy(user_id, finished_task)]
        for subtask in self.tasks.list_subtasks(task.id):
            finished_subtask = dataclasses.replace(
                subtask,
                id=name_copy(subtask, task.date),
                parent_id=copies[0].id,
                completed_at=subtask.completed_at or completed_at,
                series_id=subtask.id,
                series_next_date=None)
            copies.append(self._save_copy(user_id, finished_subtask))
        self.habitica_ticks.note_finished(user_id, task.id, copies[0])
        return copies

    def _save_copy(self, user_id, finished_copy):
        """Keeps a finished copy, and returns it. The one from an earlier time that
        this date was finished is written over."""
        finished_copy = dataclasses.replace(finished_copy, revision=1)
        try:
            old_copy = self.tasks.get_with_deleted(user_id, finished_copy.id)
        except NotFound:
            self.tasks.insert(user_id, finished_copy)
            return finished_copy
        is_same_copy = (
            old_copy.series_id == finished_copy.series_id
            and old_copy.parent_id == finished_copy.parent_id)
        if not is_same_copy:
            # That copy was opened again or moved, and is a task of its own now.
            finished_copy = dataclasses.replace(finished_copy, id=str(uuid.uuid4()))
            self.tasks.insert(user_id, finished_copy)
            return finished_copy
        # The person set the task back to a date that they had finished before.
        return self.tasks.save(
            user_id, dataclasses.replace(finished_copy, revision=old_copy.revision))

    def go_to_next_date(self, user_id, task, date):
        """Moves a repeating task along, and opens its subtasks for that date."""
        changed = [self._go_to_date(user_id, task, date)]
        for subtask in self.tasks.list_subtasks(task.id):
            if subtask.completed_at is not None:
                changed.append(self.tasks.save_opened(user_id, subtask))
        return changed

    def _go_to_date(self, user_id, task, date):
        """Moves a repeating task along its rule. The rule still counts from the
        same day."""
        return self.tasks.save(user_id, dataclasses.replace(task, date=date))

    def reopen(self, user_id, task_id):
        """Opens a task, with its parent and the subtasks finished together with it."""
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            if task.completed_at is None:
                return [task]
            subtasks = self.tasks.list_subtasks(task_id)
            series = self._series_to_go_back(user_id, task)
            if series is not None and self._came_with_series(series, subtasks):
                return self._take_copies_back(user_id, series, task, subtasks)
            opened = [self.tasks.save_opened(user_id, task)]
            for subtask in subtasks:
                if subtask.completed_at == task.completed_at:
                    opened.append(self.tasks.save_opened(user_id, subtask))
            if task.parent_id is not None:
                opened.append(self.tasks.open_parent(user_id, task.parent_id))
            return opened

    def _series_to_go_back(self, user_id, finished_copy):
        """Returns the repeating task that a copy came from, if it hasn't moved on
        since. Otherwise returns None."""
        if finished_copy.series_id is None:
            return None
        try:
            series = self.tasks.get(user_id, finished_copy.series_id)
        except NotFound:
            return None
        if series.rrule is None or series.completed_at is not None:
            return None
        if series.date != finished_copy.series_next_date:
            return None
        return series

    def _came_with_series(self, series, copied_subtasks):
        """Returns whether all subtasks of a copy are copies too, of subtasks that
        the repeating task still has. Any other would get lost."""
        subtask_ids = {subtask.id for subtask in self.tasks.list_subtasks(series.id)}
        return all(copied.series_id in subtask_ids for copied in copied_subtasks)

    def _take_copies_back(self, user_id, series, finished_copy, copied_subtasks):
        """Moves a repeating task back to the date of its copy, with the ticks of
        that date. The copies go for good."""
        changed = [self._go_to_date(user_id, series, finished_copy.date)]
        for copied in copied_subtasks:
            completed_at = copied.completed_at
            if completed_at == finished_copy.completed_at:
                completed_at = None
            subtask = self.tasks.get(user_id, copied.series_id)
            changed.append(self.tasks.save(
                user_id, dataclasses.replace(subtask, completed_at=completed_at)))
            self.tasks.remove(user_id, copied.id)
        self.tasks.remove(user_id, finished_copy.id)
        return changed


def name_copy(task, date):
    """Returns the id of the finished copy for a date. It is the same each time."""
    return str(uuid.uuid5(uuid.UUID(task.id), date))
