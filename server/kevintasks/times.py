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


def format_utc(moment):
    """Writes a moment in the API's form."""
    return moment.astimezone(datetime.UTC).strftime(UTC_FORMAT)
