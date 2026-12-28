"""A Habitica in memory. It answers like the parts of API version 3 that we use.

Written from Habitica's API documentation. The rules for a day are simplified: all
of it happens in the time zone of the made-up player.
"""

import datetime
import io
import json
import re
import urllib.error
import uuid
import zoneinfo

API_PATH = "https://habitica.com/api/v3"
WEEKDAYS = ("m", "t", "w", "th", "f", "s", "su")
PLAYER_ID = "11111111-1111-4111-8111-111111111111"
API_TOKEN = "22222222-2222-4222-8222-222222222222"
PASSWORD = "correct horse"
MAKER = "33333333-3333-4333-8333-333333333333-KevinTasks"

# What a player loses for a Daily that was missed.
DAMAGE = 2


class FakeHabitica:
    """One player with their tasks. now is what its clock says."""

    def __init__(self, now, time_zone="Europe/Paris", day_start=0):
        self.now = now
        self.zone = zoneinfo.ZoneInfo(time_zone)
        self.day_start = day_start
        self.last_cron = now
        self.stats = {"hp": 50, "exp": 0, "gp": 0, "lvl": 1}
        self.items = {}
        self.missed_count = 0
        self.calls = []
        self.is_down = False
        # Statuses that the next calls are answered with, like 429.
        self.next_errors = []
        # Called before each call, for what the person does at the same moment.
        self.before_call = None

    # What the client uses.

    def open_url(self, request, timeout):
        """Answers a request, or raises like urllib does."""
        assert timeout <= 20
        assert request.get_header("X-client") == MAKER
        path = request.full_url.removeprefix(API_PATH)
        self.calls.append((request.method, path.partition("?")[0]))
        if self.before_call is not None:
            self.before_call(request.method, path)
        if self.is_down:
            raise OSError("Habitica is down")
        if self.next_errors:
            raise make_http_error(self.next_errors.pop(0))
        if path == "/user/auth/local/login":
            return make_answer(self._log_in(json.loads(request.data)))
        login = (request.get_header("X-api-user"), request.get_header("X-api-key"))
        if login != (PLAYER_ID, API_TOKEN):
            raise make_http_error(401)
        body = json.loads(request.data) if request.data else None
        parts = path.partition("?")[0].strip("/").split("/")
        if path == "/tasks/user?type=habits":
            data = [item for item in self.items.values() if item["type"] == "habit"]
        else:
            data = self._answer(request.method, parts, body)
        return make_answer(data)

    def _log_in(self, body):
        """Answers a username or email and its password with the player's token."""
        if body["username"] not in ("alex", "alex@example.com") or body["password"] != PASSWORD:
            raise make_http_error(401)
        return {"id": PLAYER_ID, "apiToken": API_TOKEN, "newUser": False, "username": "alex"}

    def _answer(self, method, parts, body):
        """Finds the call for a path."""
        if parts == ["user"]:
            return self._describe_player()
        if parts == ["tasks", "user"]:
            if method == "GET":
                return [item for item in self.items.values() if not is_finished_todo(item)]
            return self._create(body)
        item = self.find(parts[1])
        if method == "GET":
            return item
        if method == "DELETE":
            del self.items[item["id"]]
            return {}
        if method == "PUT":
            self._change(item, body)
            return item
        return self._score(item, parts[3])

    def _describe_player(self):
        return {
            "id": PLAYER_ID,
            "stats": {**self.stats, "maxHealth": 50},
            "profile": {"name": "Alex the Brave"},
            "auth": {"local": {"username": "alex"}},
            "preferences": {"dayStart": self.day_start},
            "lastCron": write_moment(self.last_cron),
            "needsCron": self.day_of(self.last_cron) < self.today,
        }

    def _create(self, body):
        new_items = body if isinstance(body, list) else [body]
        # Nothing is made when one of them is wrong.
        for fields in new_items:
            self._check(fields, None)
        created = [self.add(**fields) for fields in new_items]
        return created[0] if len(created) == 1 else created

    def _change(self, item, fields):
        self._check({**item, **fields}, item["id"])
        for name, value in fields.items():
            if name in item and name not in ("id", "type", "completed"):
                item[name] = value

    def _check(self, fields, own_id):
        """Refuses what Habitica refuses."""
        if not fields.get("text"):
            raise make_http_error(400)
        alias = fields.get("alias")
        if alias is None:
            return
        is_used = any(item["alias"] == alias and item["id"] != own_id for item in self.items.values())
        if is_used or not re.fullmatch(r"[a-zA-Z0-9_-]+", alias):
            raise make_http_error(400)

    def _score(self, item, direction):
        is_up = direction == "up"
        if item["type"] == "habit":
            return self._score_habit(item, is_up)
        if item["completed"] == is_up:
            raise make_http_error(401)
        item["completed"] = is_up
        sign = 1 if is_up else -1
        if item["type"] == "daily":
            item["streak"] += sign
        self.stats["exp"] += 10 * sign
        self.stats["gp"] += 1 * sign
        return {**self.stats, "delta": sign, "_tmp": {}}

    def _score_habit(self, item, is_up):
        """Counts it each time. A minus takes health, and no gold or experience."""
        if is_up:
            item["counterUp"] += 1
            self.stats["exp"] += 10
            self.stats["gp"] += 1
        else:
            item["counterDown"] += 1
            self.stats["hp"] -= DAMAGE
        return {**self.stats, "delta": 1 if is_up else -1, "_tmp": {}}

    # What the person does in Habitica, and what a test looks at.

    def add(self, text, **fields):
        """Makes a task, and returns it."""
        item = {
            "id": str(uuid.uuid4()), "type": "todo", "text": text, "notes": "", "alias": None,
            "priority": 1, "checklist": [], "completed": False, "challenge": {}, "group": {},
        }
        if fields.get("type") == "daily":
            item |= {
                "frequency": "weekly", "everyX": 1, "startDate": write_moment(self.now), "streak": 0,
                "repeat": dict.fromkeys(WEEKDAYS, True), "daysOfMonth": [], "weeksOfMonth": []}
        elif fields.get("type") == "habit":
            item |= {"up": True, "down": True, "counterUp": 0, "counterDown": 0, "frequency": "daily"}
        else:
            item["date"] = None
        item |= fields
        self.items[item["id"]] = item
        return item

    def find(self, id_or_alias):
        """Returns a task by its id or alias."""
        for item in self.items.values():
            if id_or_alias in (item["id"], item["alias"]):
                return item
        raise make_http_error(404)

    def find_text(self, text):
        """Returns the only task with a title."""
        [item] = [item for item in self.items.values() if item["text"] == text]
        return item

    def tick(self, item):
        self._score(item, "up")

    def untick(self, item):
        self._score(item, "down")

    @property
    def today(self):
        """The player's day. It starts at day_start."""
        return self.day_of(self.now)

    def day_of(self, moment):
        return (moment.astimezone(self.zone) - datetime.timedelta(hours=self.day_start)).date()

    def run_cron(self):
        """Does what opening Habitica on a new day does: counts what was missed since
        the last time, takes health for it, and clears the Dailies."""
        last_day = self.day_of(self.last_cron)
        if last_day >= self.today:
            return
        for item in self.items.values():
            if item["type"] != "daily":
                continue
            # A tick covers all days since the last time.
            missed_days = 0 if item["completed"] else self._count_due_days(item, last_day)
            self.missed_count += missed_days
            self.stats["hp"] -= DAMAGE * missed_days
            item["completed"] = False
            item["checklist"] = [{**entry, "completed": False} for entry in item["checklist"]]
        self.last_cron = self.now

    def _count_due_days(self, item, first_day):
        """Counts the days before today that a Daily was due."""
        count = 0
        day = first_day
        while day < self.today:
            if is_due(item, day, self.zone):
                count += 1
            day += datetime.timedelta(days=1)
        return count


def is_finished_todo(item):
    return item["type"] == "todo" and item["completed"]


def is_due(daily, day, zone):
    """Returns whether a Daily is due on a day."""
    start = datetime.datetime.fromisoformat(daily["startDate"]).astimezone(zone).date()
    every = daily["everyX"]
    if day < start or every == 0:
        return False
    is_weekday_on = daily["repeat"][WEEKDAYS[day.weekday()]]
    if daily["frequency"] == "daily":
        return (day - start).days % every == 0
    if daily["frequency"] == "weekly":
        # The weeks count from the first such weekday.
        days_until_first = (day - start).days % 7
        first_day = start + datetime.timedelta(days=days_until_first)
        return is_weekday_on and (day - first_day).days // 7 % every == 0
    months = (day.year - start.year) * 12 + day.month - start.month
    if daily["frequency"] == "monthly":
        if months % every != 0:
            return False
        if daily["weeksOfMonth"]:
            return is_weekday_on and (day.day - 1) // 7 in daily["weeksOfMonth"]
        return day.day in daily["daysOfMonth"]
    is_same_day = (day.month, day.day) == (start.month, start.day)
    return is_same_day and (day.year - start.year) % every == 0


def write_moment(moment):
    """Writes a moment as Habitica does."""
    return moment.astimezone(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def make_answer(data):
    """Returns an answer like Habitica's."""
    return io.BytesIO(json.dumps({"success": True, "data": data}).encode())


def make_http_error(status):
    """Returns an error like Habitica's."""
    headers = {"Retry-After": "12.5"} if status == 429 else {}
    body = json.dumps({"success": False, "error": "Error"}).encode()
    return urllib.error.HTTPError(API_PATH, status, "", headers, io.BytesIO(body))
