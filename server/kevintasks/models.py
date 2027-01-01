"""The plain data that the service's parts hand to each other."""

import dataclasses


@dataclasses.dataclass(frozen=True)
class Person:
    """Someone who may use the app. The id holds their address."""

    id: str
    name: str


@dataclasses.dataclass(frozen=True)
class Settings:
    """One person's settings, as in shared/api/openapi.yaml."""

    time_zone: str = "UTC"
    day_reminder_time: str = "09:00"
    reminds_without_time: bool = True


@dataclasses.dataclass(frozen=True)
class TaskList:
    """A list, as in shared/api/openapi.yaml."""

    id: str
    title: str
    position: int
    sort: str
    is_default: bool
    is_in_habitica: bool
    revision: int


@dataclasses.dataclass(frozen=True)
class Task:
    """A task as the store has it. Moments are in seconds.

    The API has all but the last fields: see api/task_calls.py."""

    id: str
    list_id: str
    parent_id: str | None = None
    position: int = 0
    title: str = ""
    notes: str = ""
    links: tuple = ()
    tags: tuple = ()
    date: str | None = None
    time: str | None = None
    deadline: str | None = None
    rrule: str | None = None
    difficulty: str = "easy"
    starred_at: int | None = None
    completed_at: int | None = None
    revision: int = 1

    # Only in the store.
    deleted_at: int | None = None
    repeat_start: str | None = None
    series_id: str | None = None
    series_next_date: str | None = None
