"""Habits, which are only at Habitica. We read and change them there, and keep none."""

from .mapping import PRIORITIES, read_priority
from .tasks import is_shared

RESETS = ("daily", "weekly", "monthly")

# Our names of the fields that go to Habitica as they are.
HABITICA_NAMES = {
    "title": "text",
    "notes": "notes",
    "has_plus": "up",
    "has_minus": "down",
    "resets": "frequency",
}


def read_habit(item):
    """Returns a Habit of the API."""
    return {
        "id": item["id"],
        "title": item.get("text") or "",
        "notes": item.get("notes") or "",
        "has_plus": bool(item.get("up")),
        "has_minus": bool(item.get("down")),
        "plus_count": item.get("counterUp") or 0,
        "minus_count": item.get("counterDown") or 0,
        "resets": _read_resets(item.get("frequency")),
        "difficulty": read_priority(item.get("priority")),
        "is_own": not is_shared(item),
    }


def write_habit(fields):
    """Returns some fields of a Habit under Habitica's names."""
    written = {}
    for name, value in fields.items():
        if name == "difficulty":
            written["priority"] = PRIORITIES[value]
        else:
            written[HABITICA_NAMES[name]] = value
    return written


def _read_resets(frequency):
    """Returns how often the counts start again. Habitica's own default is daily."""
    return frequency if frequency in RESETS else "daily"
