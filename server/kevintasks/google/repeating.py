"""Guesses which finished tasks of Google repeat there.

Google hands over no repeat rule, and after a while it can leave out the open task
of a repeating one. What stays are its finished dates, as tasks with the same title.
"""

import dataclasses

from ..times import DAY_FORMAT


@dataclasses.dataclass(frozen=True)
class RepeatingGuess:
    """A task that may repeat at Google, as it was when it was last finished."""

    title: str
    notes: str
    last_date: str
    finished_count: int


def guess_repeating(found_tasks, open_titles, today):
    """Returns the RepeatingGuesses among the FoundTasks, in their order.

    Nothing is missing when a title is among open_titles, the open tasks here."""
    titles_to_leave_out = {_simplify(title) for title in open_titles}
    finished_by_title = {}
    for found in found_tasks:
        if not _can_repeat(found):
            continue
        simple_title = _simplify(found.task.title)
        if simple_title not in titles_to_leave_out:
            finished_by_title.setdefault(simple_title, []).append(found.task)
    guesses = []
    for finished_tasks in finished_by_title.values():
        if _looks_repeating(finished_tasks, today.strftime(DAY_FORMAT)):
            guesses.append(_make_guess(finished_tasks))
    return guesses


def _can_repeat(found):
    """Returns whether a finished task can have been a date of a repeating one."""
    is_finished = found.task.completed_at is not None
    return is_finished and found.google_parent_id is None and found.task.date is not None


def _simplify(title):
    """Returns a title without what people type differently by accident."""
    return title.strip().casefold()


def _looks_repeating(finished_tasks, today):
    """Returns whether tasks with one title were finished for several dates, or for
    a date that is still to come."""
    dates = {task.date for task in finished_tasks}
    return len(dates) > 1 or max(dates) > today


def _make_guess(finished_tasks):
    """Returns the guess for tasks with one title. The last date counts."""
    last_task = max(finished_tasks, key=lambda task: task.date)
    return RepeatingGuess(last_task.title, last_task.notes, last_task.date, len(finished_tasks))
