"""What a task has in common with its To Do or Daily.

Both sides are read into SharedFields, so that they can be compared.
"""

import dataclasses
import datetime
import uuid
import zoneinfo

from ..models import Task
from .schedule import (
    Schedule,
    daily_from_rule,
    first_date_from,
    rule_from_daily,
    schedule_of_daily,
    schedule_of_rule,
)
from .tasks import DAILY, TODO

LONGEST_TITLE = 1024
LONGEST_NOTES = 8192
ALIAS_START = "kevin-"

# Habitica takes no task without a title.
NO_TITLE = "(No title)"

PRIORITIES = {"trivial": 0.1, "easy": 1, "medium": 1.5, "hard": 2}

# A day is sent as this hour where the person is. It is then the same day in
# Habitica, also when the clocks change.
NOON = datetime.time(12)


@dataclasses.dataclass(frozen=True)
class ChecklistItem:
    """A subtask, or an item of a checklist. Both have the same id."""

    id: str
    text: str
    is_ticked: bool


@dataclasses.dataclass(frozen=True)
class SharedFields:
    """What both sides know of a task."""

    title: str
    notes: str = ""
    day: str | None = None
    difficulty: str = "easy"
    checklist: tuple = ()

    # Only for a Daily. Its day is the first one that it is due.
    schedule: Schedule | None = None


def to_habitica(task, subtasks):
    """Returns the SharedFields of a task of ours."""
    schedule = None
    day = task.deadline or task.date
    if task.rrule is not None:
        schedule = schedule_of_rule(task.rrule, datetime.date.fromisoformat(task.repeat_start))
    if schedule is not None:
        day = None
    checklist = []
    for subtask in subtasks:
        checklist.append(ChecklistItem(
            item_id_of_subtask(subtask), subtask.title or NO_TITLE, subtask.completed_at is not None))
    return SharedFields(
        title=task.title or NO_TITLE,
        notes=task.notes,
        day=day,
        difficulty=task.difficulty,
        checklist=tuple(checklist),
        schedule=schedule)


def from_habitica(item, time_zone):
    """Returns the SharedFields of a To Do or a Daily.

    Texts are cut to our limits. A long one is then no change, and stays there."""
    checklist = []
    for entry in item.get("checklist") or []:
        text = (entry.get("text") or "")[:LONGEST_TITLE]
        checklist.append(ChecklistItem(entry["id"], text or NO_TITLE, bool(entry.get("completed"))))
    day = None
    schedule = None
    if item["type"] == TODO:
        day = _read_day(item.get("date"), time_zone)
    else:
        start_date = start_date_of(item, time_zone)
        schedule = schedule_of_daily(item, start_date)
        if schedule is not None:
            _rule, first_date = rule_from_daily(item, start_date)
            day = first_date_from(schedule.rule, first_date, first_date).isoformat()
    return SharedFields(
        title=item["text"][:LONGEST_TITLE] or NO_TITLE,
        notes=(item.get("notes") or "")[:LONGEST_NOTES],
        day=day,
        difficulty=_read_priority(item.get("priority")),
        checklist=tuple(checklist),
        schedule=schedule)


def start_date_of(daily, time_zone):
    """Returns the day that a Daily counts from, where the person is."""
    return datetime.date.fromisoformat(_read_day(daily["startDate"], time_zone))


def _read_day(moment, time_zone):
    """Returns the day of one of Habitica's moments where the person is, or None."""
    if not moment:
        return None
    local_moment = datetime.datetime.fromisoformat(moment).astimezone(zoneinfo.ZoneInfo(time_zone))
    return local_moment.date().isoformat()


def _write_day(day, time_zone):
    """Returns a day as a moment for Habitica, or None."""
    if day is None:
        return None
    noon = datetime.datetime.combine(
        datetime.date.fromisoformat(day), NOON, zoneinfo.ZoneInfo(time_zone))
    return noon.astimezone(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def _read_priority(priority):
    """Returns the difficulty that is closest to one of Habitica's."""
    if not isinstance(priority, int | float):
        return "easy"
    return min(PRIORITIES, key=lambda difficulty: abs(PRIORITIES[difficulty] - priority))


def write_fields(shared, names, time_zone):
    """Returns some of the SharedFields under Habitica's names. The schedule is not
    one of them: see write_schedule()."""
    written = {
        "title": ("text", shared.title),
        "notes": ("notes", shared.notes),
        "day": ("date", _write_day(shared.day, time_zone)),
        "difficulty": ("priority", PRIORITIES[shared.difficulty]),
        "checklist": ("checklist", _write_checklist(shared.checklist)),
    }
    fields = {}
    for name in names:
        habitica_name, value = written[name]
        fields[habitica_name] = value
    return fields


def _write_checklist(checklist):
    """Returns a whole checklist, because Habitica replaces the old one."""
    return [{"id": item.id, "text": item.text, "completed": item.is_ticked} for item in checklist]


def write_schedule(task, start_date, time_zone):
    """Returns the schedule of a Daily for a repeating task."""
    daily = daily_from_rule(task.rrule, datetime.date.fromisoformat(task.repeat_start))
    return {**daily, "startDate": _write_day(start_date.isoformat(), time_zone)}


def kind_of(task):
    """Returns whether a task is a To Do or a Daily in Habitica."""
    if task.rrule is None:
        return TODO
    schedule = schedule_of_rule(task.rrule, datetime.date.fromisoformat(task.repeat_start))
    return TODO if schedule is None else DAILY


def item_id_of(task):
    """Returns the id that a task goes by in Habitica.

    A repeating task that is no Daily has a To Do for each date. Its id is the one of
    the finished copy that the date gets later."""
    if task.rrule is not None and kind_of(task) == TODO:
        return str(uuid.uuid5(uuid.UUID(task.id), task.date))
    return task.id


def item_id_of_subtask(subtask):
    """Returns the id of a subtask's checklist item. The copies of a subtask that
    repeats keep the one of the subtask itself."""
    return subtask.series_id or subtask.id


def alias_of(task):
    """Returns the second name that Habitica keeps for a task of ours."""
    return ALIAS_START + item_id_of(task)


def day_field_of(task):
    """Returns the field that holds the day which Habitica has, or None."""
    if task.deadline is not None:
        return "deadline"
    return None if task.date is None else "date"


def write_day_change(task: Task, day, day_field):
    """Returns the changes of a task for a day that was changed in Habitica.

    day_field is the field that the day came from."""
    changes = {day_field or "date": day}
    if changes.get("date", task.date) is None:
        # A time needs a date.
        changes["time"] = None
    return changes


def write_shared(shared):
    """Returns SharedFields as JSON for the store."""
    return dataclasses.asdict(shared)


def read_shared(saved):
    """Returns the SharedFields that write_shared() wrote."""
    checklist = tuple(ChecklistItem(**item) for item in saved["checklist"])
    schedule = None if saved["schedule"] is None else Schedule(**saved["schedule"])
    return SharedFields(**{**saved, "checklist": checklist, "schedule": schedule})
