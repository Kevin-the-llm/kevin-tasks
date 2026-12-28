"""Reads what Habitica says about an account and its tasks."""

from .days import read_day_start

TODO = "todo"
DAILY = "daily"


def is_own_task(item):
    """Returns whether a task can be in Kevin: a To Do or a Daily that belongs to no
    challenge and no group."""
    if item.get("type") not in (TODO, DAILY):
        return False
    return not is_shared(item)


def is_shared(item):
    """Returns whether a challenge or a group has a task. The person can't change it."""
    is_in_challenge = "id" in (item.get("challenge") or {})
    is_in_group = "id" in (item.get("group") or {})
    return is_in_challenge or is_in_group


def read_profile(user):
    """Returns what the app shows of an account."""
    login = (user.get("auth") or {}).get("local") or {}
    profile = user.get("profile") or {}
    return {
        "username": login.get("username") or profile.get("name") or "Habitica",
        "last_cron": user.get("lastCron"),
        "day_start": read_day_start(user),
        **read_stats(user.get("stats") or {}),
    }


def read_stats(stats):
    """Returns the level, health, experience and gold of a player."""
    return {
        "level": stats.get("lvl"),
        "health": stats.get("hp"),
        "experience": stats.get("exp"),
        "gold": stats.get("gp"),
    }
