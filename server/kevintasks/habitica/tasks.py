"""Reads what Habitica says about an account and its tasks."""

TODO = "todo"
DAILY = "daily"


def is_own_task(item):
    """Returns whether a task can be in Kevin: a To Do or a Daily that belongs to no
    challenge and no group."""
    if item.get("type") not in (TODO, DAILY):
        return False
    is_in_challenge = "id" in (item.get("challenge") or {})
    is_in_group = "id" in (item.get("group") or {})
    return not is_in_challenge and not is_in_group


def read_profile(user):
    """Returns what the app shows of an account."""
    stats = user.get("stats") or {}
    username = user.get("auth", {}).get("local", {}).get("username")
    return {
        "username": username or user.get("profile", {}).get("name") or "Habitica",
        "level": stats.get("lvl"),
        "health": stats.get("hp"),
        "experience": stats.get("exp"),
        "gold": stats.get("gp"),
        "last_cron": user.get("lastCron"),
    }
