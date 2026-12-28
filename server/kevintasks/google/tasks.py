"""Turns Google's lists and tasks into ours.

Google hands over neither the time of a task, nor its repeat rule, nor its star.
A repeating task comes as an ordinary one with the date it has now.
"""

import dataclasses
import datetime

from ..models import Task

LONGEST_LIST_TITLE = 200
LONGEST_TITLE = 1024
LONGEST_NOTES = 8192
LONGEST_ADDRESS = 2048
MOST_LINKS = 20

COMPLETED = "completed"


@dataclasses.dataclass(frozen=True)
class FoundTask:
    """A task of Google. The ids are Google's, and task has none yet."""

    google_id: str
    google_parent_id: str | None
    task: Task


def read_list_title(google_list):
    """Returns the title for our list."""
    return google_list.get("title", "").strip()[:LONGEST_LIST_TITLE] or "Google Tasks"


def read_tasks(google_tasks, now):
    """Returns the FoundTasks in Google's order, each parent before its subtasks.

    now is for finished tasks without a moment."""
    parents = []
    subtasks = []
    by_id = {google_task["id"]: google_task for google_task in google_tasks}
    for google_task in sorted(google_tasks, key=lambda google_task: google_task.get("position", "")):
        task = _read_task(google_task, now)
        if task is None:
            continue
        parent_id = _find_parent_id(google_task, by_id)
        if parent_id is None:
            parents.append(FoundTask(google_task["id"], None, task))
        else:
            subtasks.append(FoundTask(google_task["id"], parent_id, task))
    return parents + subtasks


def _find_parent_id(google_task, by_id):
    """Returns the id of the parent that the task can have here, or None.

    We have one level of subtasks, and an open one needs an open parent."""
    parent = by_id.get(google_task.get("parent"))
    if parent is None or _is_left_out(parent) or by_id.get(parent.get("parent")) is not None:
        return None
    if parent.get("status") == COMPLETED and google_task.get("status") != COMPLETED:
        return None
    return parent["id"]


def _is_left_out(google_task):
    """Returns whether there is nothing to bring in. Google keeps empty tasks."""
    has_words = google_task.get("title", "").strip() or google_task.get("notes", "").strip()
    return google_task.get("deleted", False) or not has_words


def _read_task(google_task, now):
    """Returns the Task, without an id and a place, or None."""
    if _is_left_out(google_task):
        return None
    completed_at = None
    if google_task.get("status") == COMPLETED:
        completed_at = _read_moment(google_task.get("completed", ""), now)
    return Task(
        id="",
        list_id="",
        title=google_task.get("title", "").strip()[:LONGEST_TITLE] or "(No title)",
        notes=google_task.get("notes", "")[:LONGEST_NOTES],
        links=_read_links(google_task),
        date=_read_day(google_task.get("due", "")),
        deadline=_read_deadline(google_task.get("deadline", {})),
        completed_at=completed_at)


def _read_links(google_task):
    """Returns the links that an app can open, like the one to an email."""
    links = []
    for google_link in google_task.get("links", []):
        address = google_link.get("link", "")
        if address.startswith(("https://", "http://")) and len(address) <= LONGEST_ADDRESS:
            links.append({"url": address, "title": google_link.get("description", "")[:LONGEST_TITLE]})
    return tuple(links[:MOST_LINKS])


def _read_day(moment):
    """Returns the day of a moment like 2027-01-04T00:00:00.000Z, or None.

    Google says that the rest of it means nothing."""
    day = moment[:10]
    try:
        datetime.date.fromisoformat(day)
    except ValueError:
        return None
    return day


def _read_deadline(google_deadline):
    """Returns the day of a deadline, or None. Google writes year, month and day apart."""
    google_day = google_deadline.get("date", {})
    try:
        return datetime.date(google_day["year"], google_day["month"], google_day["day"]).isoformat()
    except (KeyError, ValueError):
        return None


def _read_moment(moment, now):
    """Returns the seconds of a moment, or now."""
    try:
        return int(datetime.datetime.fromisoformat(moment).timestamp())
    except ValueError:
        return now
