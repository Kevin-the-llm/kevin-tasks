"""Which day it is at Habitica. A player's day can begin a few hours after midnight,
and Dailies are only cleared when they open Habitica on a new one."""

import dataclasses
import datetime
import zoneinfo


@dataclasses.dataclass(frozen=True)
class HabiticaDay:
    """Where a player is between two resets of their Dailies.

    last_cron is the moment of the last reset, as Habitica writes it."""

    today: datetime.date
    last_cron: str
    cron_day: datetime.date
    is_reset_pending: bool

    @property
    def tick_day(self):
        """Returns the day that a tick counts for now."""
        return self.cron_day if self.is_reset_pending else self.today


def day_at(seconds, time_zone, day_start):
    """Returns the player's day at a moment. day_start is the hour that it begins."""
    zone = zoneinfo.ZoneInfo(time_zone)
    local_moment = datetime.datetime.fromtimestamp(seconds, zone).replace(tzinfo=None)
    return (local_moment - datetime.timedelta(hours=day_start)).date()


def read_habitica_day(user, now, time_zone):
    """Returns the HabiticaDay from what Habitica says about an account."""
    day_start = read_day_start(user)
    today = day_at(now, time_zone, day_start)
    last_cron = user["lastCron"]
    last_reset_at = datetime.datetime.fromisoformat(last_cron).timestamp()
    cron_day = min(day_at(last_reset_at, time_zone, day_start), today)
    # Habitica leaves needsCron out of some answers.
    is_reset_pending = user.get("needsCron", cron_day < today)
    return HabiticaDay(today, last_cron, cron_day, is_reset_pending)


def read_day_start(user):
    """Returns the hour that the player's day begins."""
    return (user.get("preferences") or {}).get("dayStart") or 0
