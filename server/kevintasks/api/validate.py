"""Checks what the app sends. Every error message is safe to show."""

import datetime
import uuid

from ..times import known_time_zones
from .errors import bad_request

LONGEST_KEY = 100
MOST_LOG_LINES = 1000
LONGEST_LOG_LINE = 500

LIST_SORTS = ("mine", "date", "deadline", "starred", "title")


def json_object(body):
    """The body must be a JSON object."""
    if not isinstance(body, dict):
        raise bad_request("the body must be a JSON object")
    return body


def one_of(allowed_values):
    """Makes a check for a field with a fixed list of values of one type."""
    expected_type = type(allowed_values[0])

    def check(name, value):
        # In Python 3.0 == 3 and True == 1, so the type must match too.
        if type(value) is not expected_type or value not in allowed_values:
            raise bad_request(f"{name} must be one of {', '.join(map(str, allowed_values))}")
        return value
    return check


def switch(name, value):
    """The field must be true or false."""
    if not isinstance(value, bool):
        raise bad_request(f"{name} must be true or false")
    return value


def time_zone(name, value):
    """The field must be a zone name this server knows."""
    if not isinstance(value, str) or value not in known_time_zones():
        raise bad_request(f"{name} is not a known time zone")
    return value


def text_up_to(longest):
    """Makes a check for text that may be empty."""
    def check(name, value):
        if not isinstance(value, str) or len(value) > longest:
            raise bad_request(f"{name} must be text of at most {longest} characters")
        return value
    return check


def filled_text_up_to(longest):
    """Makes a check for text that says something."""
    check_text = text_up_to(longest)

    def check(name, value):
        if not check_text(name, value).strip():
            raise bad_request(f"{name} must not be empty")
        return value.strip()
    return check


def app_made_id(name, value):
    """The field must be a UUID in small letters, which the app makes."""
    try:
        is_uuid = str(uuid.UUID(value)) == value
    except (TypeError, ValueError, AttributeError):
        is_uuid = False
    if not is_uuid:
        raise bad_request(f"{name} must be a UUID")
    return value


def optional_id(name, value):
    """The field must be a UUID or null."""
    if value is None:
        return None
    return app_made_id(name, value)


def clock_time(name, value):
    """The field must be a clock time like 18:00."""
    try:
        parsed = datetime.datetime.strptime(value, "%H:%M")
    except (TypeError, ValueError):
        raise bad_request(f"{name} must be a time like 18:00") from None
    # strptime() also takes 9:5, which would sort wrongly.
    if parsed.strftime("%H:%M") != value:
        raise bad_request(f"{name} must be a time like 18:00")
    return value


SETTINGS_CHECKS = {
    "time_zone": time_zone,
    "day_reminder_time": clock_time,
    "reminds_without_time": switch,
}


def settings_change(body):
    """Returns the settings to change. Unknown fields are ignored."""
    return checked_fields(body, SETTINGS_CHECKS)


def checked_fields(body, checks, required=()):
    """Returns the fields of the body that have a check. Others are ignored."""
    body = json_object(body)
    for name in required:
        if name not in body:
            raise bad_request(f"{name} is missing")
    fields = {}
    for name, check in checks.items():
        if name in body:
            fields[name] = check(name, body[name])
    return fields


LIST_CHECKS = {
    "title": filled_text_up_to(200),
    "sort": one_of(LIST_SORTS),
}


def new_list(body):
    """Returns the id and the title of the list to make."""
    checks = {"id": app_made_id, "title": LIST_CHECKS["title"]}
    return checked_fields(body, checks, required=checks)


def list_change(body):
    """Returns the fields of a list to change."""
    return checked_fields(body, LIST_CHECKS)


def list_move(body):
    """Returns the id of the list that comes right before, or None."""
    checks = {"previous_id": optional_id}
    return checked_fields(body, checks, required=checks)["previous_id"]


def new_debug_report(body):
    """Returns a log that the app sends, with what it says about it."""
    checks = {
        "reason": one_of(("manual", "crash")),
        "app_version": text_up_to(40),
        "platform": text_up_to(200),
        "note": text_up_to(1000),
        "lines": log_lines,
    }
    return checked_fields(body, checks, required=checks)


def log_lines(name, value):
    """The field must be the lines of a log."""
    if not isinstance(value, list) or not 1 <= len(value) <= MOST_LOG_LINES:
        raise bad_request(f"{name} must be a list of 1 to {MOST_LOG_LINES} lines")
    check_line = text_up_to(LONGEST_LOG_LINE)
    return [check_line("a line", line) for line in value]


def idempotency_key(header):
    """Returns the key of a write, or None without one."""
    if header is None:
        return None
    if not 1 <= len(header) <= LONGEST_KEY:
        raise bad_request(f"Idempotency-Key must have 1 to {LONGEST_KEY} characters")
    return header
