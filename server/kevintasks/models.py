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
    revision: int
