"""Checks what the app sends. Every error message is safe to show."""

import datetime
import re
import urllib.parse
import uuid

from ..habitica.habits import RESETS
from ..repeats import RULE_DAY_FORMAT, read_rule
from ..times import DAY_FORMAT, UTC_FORMAT, known_time_zones
from .errors import bad_request

LONGEST_KEY = 100
MOST_LOG_LINES = 1000
LONGEST_LOG_LINE = 500

MOST_LINKS = 20
MOST_TAGS = 20
LONGEST_TAG = 50

# Days sort as text only while every year has four digits.
FIRST_YEAR = 1900
LAST_YEAR = 2200

# How far apart the days are that another service can ask for.
MOST_SERVICE_DAYS = 62

DIFFICULTIES = ("trivial", "easy", "medium", "hard")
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


def password(name, value):
    """The field must be a password. It stays as it was typed."""
    filled_text_up_to(1024)(name, value)
    return value


def app_made_id(name, value):
    """The field must be a UUID in small letters, which the app makes."""
    try:
        is_uuid = str(uuid.UUID(value)) == value
    except (TypeError, ValueError, AttributeError):
        is_uuid = False
    if not is_uuid:
        raise bad_request(f"{name} must be a UUID")
    return value


def day(name, value):
    """The field must be a day like 2027-01-04."""
    try:
        parsed = datetime.datetime.strptime(value, DAY_FORMAT)
    except (TypeError, ValueError):
        raise bad_request(f"{name} must be a day like 2027-01-04") from None
    # strptime() also takes 2027-1-4, which would sort wrongly.
    if parsed.strftime(DAY_FORMAT) != value:
        raise bad_request(f"{name} must be a day like 2027-01-04")
    if not FIRST_YEAR <= parsed.year <= LAST_YEAR:
        raise bad_request(f"{name} must be between {FIRST_YEAR} and {LAST_YEAR}")
    return value


def or_null(check):
    """Makes a check that also takes null."""
    def check_or_null(name, value):
        if value is None:
            return None
        return check(name, value)
    return check_or_null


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


def moment(name, value):
    """The field must be a moment like 2027-01-04T18:00:00Z. Returns its seconds."""
    try:
        parsed = datetime.datetime.strptime(value, UTC_FORMAT)
    except (TypeError, ValueError):
        raise bad_request(f"{name} must be a moment like 2027-01-04T18:00:00Z") from None
    return int(parsed.replace(tzinfo=datetime.UTC).timestamp())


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
    "is_in_habitica": switch,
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
    checks = {"previous_id": or_null(app_made_id)}
    return checked_fields(body, checks, required=checks)["previous_id"]


def web_address(name, value):
    """The field must be an http or https address."""
    problem = bad_request(f"{name} must be an http or https address")
    try:
        address = urllib.parse.urlsplit(text_up_to(2048)(name, value))
    except ValueError:
        raise problem from None
    if address.scheme not in ("http", "https") or not address.netloc:
        raise problem
    return value


LINK_CHECKS = {"url": web_address, "title": text_up_to(1024)}


def links(name, value):
    """The field must be a list of links."""
    if not isinstance(value, list) or len(value) > MOST_LINKS:
        raise bad_request(f"{name} must be a list of at most {MOST_LINKS} links")
    return tuple(checked_fields(link, LINK_CHECKS, required=LINK_CHECKS) for link in value)


def tags(name, value):
    """The field must be a list of tags. Returns each once: Wall and wall are the same."""
    if not isinstance(value, list) or len(value) > MOST_TAGS:
        raise bad_request(f"{name} must be a list of at most {MOST_TAGS} tags")
    check_tag = filled_text_up_to(LONGEST_TAG)
    found = {}
    for tag in value:
        tag = check_tag("a tag", tag)
        found.setdefault(tag.casefold(), tag)
    return tuple(found.values())


RULE_PARTS = {
    "FREQ": re.compile("DAILY|WEEKLY|MONTHLY|YEARLY"),
    "INTERVAL": re.compile("[1-9][0-9]{0,2}"),
    "COUNT": re.compile("[1-9][0-9]{0,3}"),
    "UNTIL": re.compile("[0-9]{8}"),
    "BYDAY": re.compile("(-1|[1-5])?(MO|TU|WE|TH|FR|SA|SU)(,(MO|TU|WE|TH|FR|SA|SU))*"),
    "BYMONTHDAY": re.compile("-1|[1-9]|[12][0-9]|3[01]"),
}


def repeat_rule(name, value):
    """The field must be a rule that the app can make, or null.

    Each of these gives dates for ever. Other rules can give none, and looking for
    the next one would then take seconds."""
    if value is None:
        return None
    problem = bad_request(f"{name} is not a repeat rule that can be sent")
    try:
        parts = read_rule(text_up_to(500)(name, value))
    except ValueError:
        raise problem from None
    for part, text in parts.items():
        if part not in RULE_PARTS or not RULE_PARTS[part].fullmatch(text):
            raise problem
    frequency = parts.get("FREQ")
    weekdays = parts.get("BYDAY", "")
    has_number = weekdays[:1].isdigit() or weekdays.startswith("-")
    if frequency is None or ("COUNT" in parts and "UNTIL" in parts):
        raise problem
    if weekdays and frequency not in ("WEEKLY", "MONTHLY"):
        raise problem
    if weekdays and has_number != (frequency == "MONTHLY"):
        raise problem
    if has_number and ("," in weekdays or "BYMONTHDAY" in parts):
        raise problem
    if "BYMONTHDAY" in parts and frequency != "MONTHLY":
        raise problem
    if _may_never_come(parts):
        raise problem
    if "UNTIL" in parts and not _is_rule_day(parts["UNTIL"]):
        raise problem
    return value


def _may_never_come(parts):
    """Returns whether a rule comes back in one month only, and names a day that this
    month may never have. February has a 5th Monday in some leap years only."""
    if int(parts.get("INTERVAL", "1")) % 12 != 0:
        return False
    is_fifth_weekday = parts.get("BYDAY", "").startswith("5")
    return is_fifth_weekday or int(parts.get("BYMONTHDAY", "1")) > 28


def _is_rule_day(text):
    """Returns whether text is a day like 20270131."""
    try:
        datetime.datetime.strptime(text, RULE_DAY_FORMAT)
    except ValueError:
        return False
    return True


TASK_CHECKS = {
    "title": text_up_to(1024),
    "notes": text_up_to(8192),
    "links": links,
    "tags": tags,
    "date": or_null(day),
    "time": or_null(clock_time),
    "deadline": or_null(day),
    "rrule": repeat_rule,
    "difficulty": one_of(DIFFICULTIES),
    "starred": switch,
}


def new_task(body):
    """Returns the fields of the Task to make, with starred as is_starred."""
    checks = {
        "id": app_made_id,
        "list_id": app_made_id,
        "parent_id": or_null(app_made_id),
        **TASK_CHECKS,
    }
    return _rename_starred(checked_fields(body, checks, required=("id", "list_id", "title")))


def new_service_task(body):
    """Returns the fields of a task that another service makes."""
    names = ("title", "date", "time", "rrule", "notes", "links", "tags")
    checks = {name: TASK_CHECKS[name] for name in names}
    checks["list_title"] = LIST_CHECKS["title"]
    return checked_fields(body, checks, required=("title",))


def service_change(body):
    """Returns what another service changes of a task: its tags, or its day and time."""
    if "tags" in json_object(body):
        return checked_fields(body, {"tags": tags})
    return _new_time(body)


def _new_time(body):
    """Returns the day and the time, or None, that another service moves a task to."""
    checks = {"date": day, "time": or_null(clock_time)}
    return checked_fields(body, checks, required=checks)


def task_change(body):
    """Returns the fields of a task to change, with starred as is_starred."""
    return _rename_starred(checked_fields(body, TASK_CHECKS))


def _rename_starred(fields):
    """Returns the fields with the name that the store uses for a star."""
    if "starred" in fields:
        fields["is_starred"] = fields.pop("starred")
    return fields


def task_move(body):
    """Returns the list_id, parent_id and previous_id of a task's new place."""
    checks = {
        "list_id": app_made_id,
        "parent_id": or_null(app_made_id),
        "previous_id": or_null(app_made_id),
    }
    return checked_fields(body, checks, required=checks)


def on_date(body):
    """Returns the date that the app showed when the person skipped it."""
    checks = {"date": or_null(day)}
    return checked_fields(body, checks, required=checks)["date"]


def finish(body):
    """Returns the date that the app showed, and when the person finished the task in
    seconds, or None."""
    checks = {"date": or_null(day), "finished_at": or_null(moment)}
    fields = checked_fields(body, checks, required=("date",))
    return fields["date"], fields.get("finished_at")


def completed_query(query):
    """Returns (list id, where the page starts). The second is (completed_at, id), or
    None for the first page."""
    list_id = app_made_id("list_id", _one_value(query, "list_id"))
    if "before" not in query:
        return list_id, None
    completed_at, _dot, task_id = _one_value(query, "before").partition(".")
    if not is_seq(completed_at):
        raise bad_request("before is not valid")
    return list_id, (int(completed_at), app_made_id("before", task_id))


def service_query(query):
    """Returns which tasks a service asks for, and the value that goes with it:
    open and late have None, finished_since has seconds, and days has two days."""
    for choice in ("open", "late"):
        if choice in query:
            if len(query) != 1 or _one_value(query, choice) != "true":
                raise bad_request(f"send {choice}=true alone")
            return choice, None
    if "finished_since" in query:
        if len(query) != 1:
            raise bad_request("send finished_since alone")
        return "finished_since", moment("finished_since", _one_value(query, "finished_since"))
    return "days", _service_days(query)


def _service_days(query):
    """Returns the first and the last day that a service asks for."""
    first_day = day("from", _one_value(query, "from"))
    last_day = day("to", _one_value(query, "to"))
    days_apart = datetime.date.fromisoformat(last_day) - datetime.date.fromisoformat(first_day)
    if not 0 <= days_apart.days <= MOST_SERVICE_DAYS:
        raise bad_request(f"to must be 0 to {MOST_SERVICE_DAYS} days after from")
    return first_day, last_day


def optional_cursor(query):
    """Returns the cursor of a query as a number, or None without one."""
    if "cursor" not in query:
        return None
    cursor = _one_value(query, "cursor")
    if not is_seq(cursor):
        raise bad_request("cursor is not valid")
    return int(cursor)


def last_event_id(header):
    """Returns where a live connection goes on, or None for a new one."""
    return int(header) if header and is_seq(header) else None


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


def is_seq(text):
    """Returns whether text is a whole number that SQLite can hold."""
    return text.isascii() and text.isdecimal() and len(text) <= 18


def _one_value(query, name):
    """Returns the only value a query gives for a name."""
    values = query.get(name, [])
    if len(values) != 1:
        raise bad_request(f"send {name} once")
    return values[0]


HABIT_CHECKS = {
    "title": filled_text_up_to(1024),
    "notes": text_up_to(8192),
    "has_plus": switch,
    "has_minus": switch,
    "resets": one_of(RESETS),
    "difficulty": one_of(DIFFICULTIES),
}


def new_habit(body):
    """Returns the fields of the Habit to make."""
    return checked_fields(body, HABIT_CHECKS, required=("title",))


def habit_change(body):
    """Returns the fields of a Habit to change."""
    return checked_fields(body, HABIT_CHECKS)


def habit_direction(body):
    """Returns which side of a Habit was tapped."""
    checks = {"direction": one_of(("up", "down"))}
    return checked_fields(body, checks, required=checks)["direction"]
