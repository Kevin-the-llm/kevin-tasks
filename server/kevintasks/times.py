"""Days, moments and time zones.

A moment is kept in whole seconds and written like 2026-12-25T13:00:00Z. A day is
written like 2026-12-25. Written that way, earlier always sorts before later.
"""

import datetime
import functools
import zoneinfo

DAY_FORMAT = "%Y-%m-%d"
UTC_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


@functools.cache
def known_time_zones():
    """Returns every IANA zone name this server knows."""
    return frozenset(zoneinfo.available_timezones())


def day_in_zone(seconds, zone_name):
    """Returns the date that it is somewhere at a moment in seconds."""
    return datetime.datetime.fromtimestamp(seconds, zoneinfo.ZoneInfo(zone_name)).date()


def format_seconds(seconds):
    """Writes a moment that is in seconds, or None, in the API's form."""
    if seconds is None:
        return None
    return format_utc(datetime.datetime.fromtimestamp(seconds, datetime.UTC))


def format_utc(moment):
    """Writes a moment in the API's form."""
    return moment.astimezone(datetime.UTC).strftime(UTC_FORMAT)
