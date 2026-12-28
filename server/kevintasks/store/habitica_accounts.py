"""The accounts at Habitica that people connected."""

import dataclasses

from ..habitica import HabiticaLogin

ON = "on"
REFUSED = "refused"
UNREACHABLE = "unreachable"
ASKS = "asks"

# The person disconnected it, and our tasks at Habitica are still being deleted. The
# app shows it as off.
LEAVING = "leaving"

# The fields that are kept sealed.
SEALED_FIELDS = (
    "username", "level", "health", "experience", "gold", "missing_count", "missing_answer",
    "not_copied", "day_start")
COLUMNS = ("state", "new_tasks_list_id", "linked_on", "last_cron", "last_sync_at")


@dataclasses.dataclass(frozen=True)
class HabiticaAccount:
    """How a person's account is connected, and what it said the last time."""

    user_id: str
    login: HabiticaLogin
    state: str
    new_tasks_list_id: str
    linked_on: str
    username: str
    last_cron: str | None = None
    last_sync_at: int | None = None
    level: int | None = None
    health: float | None = None
    experience: float | None = None
    gold: float | None = None

    # The hour that the player's day begins.
    day_start: int = 0

    # What the person has to say something about, and what they said.
    missing_count: int = 0
    missing_answer: str | None = None

    # A title and a reason for each task that stays in Habitica only.
    not_copied: tuple = ()


class HabiticaAccountStore:
    """Reads and writes the habitica_accounts table."""

    def __init__(self, database, changes):
        self.database = database
        self.changes = changes

    def find(self, user_id):
        """Returns a person's account, or None."""
        row = self.database.row("SELECT * FROM habitica_accounts WHERE user_id = ?", (user_id,))
        return None if row is None else self._read(row)

    def is_in_use(self, habitica_user_id, user_id):
        """Returns whether somebody other than user_id connected an account."""
        for other_id in self.everyone():
            if other_id != user_id and self.find(other_id).login.user_id == habitica_user_id:
                return True
        return False

    def everyone(self):
        """Returns the ids of the people who connected an account."""
        rows = self.database.rows("SELECT user_id FROM habitica_accounts ORDER BY user_id")
        return [row["user_id"] for row in rows]

    def save(self, account, tells_app=True):
        """Keeps an account in place of the person's old one."""
        sealed = {name: getattr(account, name) for name in SEALED_FIELDS}
        sealed["habitica_user_id"] = account.login.user_id
        sealed["api_token"] = account.login.api_token
        values = {name: getattr(account, name) for name in COLUMNS}
        values["user_id"] = account.user_id
        values["data"] = self.database.seal_json(sealed, _data_place(account.user_id))
        with self.database.transaction():
            self.database.execute(
                "INSERT OR REPLACE INTO habitica_accounts "
                "(user_id, state, new_tasks_list_id, linked_on, last_cron, last_sync_at, data) VALUES "
                "(:user_id, :state, :new_tasks_list_id, :linked_on, :last_cron, :last_sync_at, :data)",
                values)
            if tells_app:
                # The app reads its settings again, and the account with them.
                self.changes.add_settings(account.user_id)

    def change(self, user_id, **fields):
        """Changes some fields of an account. Returns it, or None without one."""
        with self.database.transaction():
            account = self.find(user_id)
            if account is None:
                return None
            changed = dataclasses.replace(account, **fields)
            # The moment of the last round alone is no news for the app.
            same_moment = dataclasses.replace(changed, last_sync_at=account.last_sync_at)
            self.save(changed, tells_app=same_moment != account)
            return changed

    def remove(self, user_id):
        """Forgets an account, and which tasks belong together."""
        with self.database.transaction():
            for table in ("habitica_accounts", "habitica_links", "habitica_ticks"):
                self.database.execute(f"DELETE FROM {table} WHERE user_id = ?", (user_id,))
            self.changes.add_settings(user_id)

    def _read(self, row):
        """Returns the HabiticaAccount of a row."""
        sealed = self.database.open_json(row["data"], _data_place(row["user_id"]))
        login = HabiticaLogin(sealed.pop("habitica_user_id"), sealed.pop("api_token"))
        sealed["not_copied"] = tuple(sealed["not_copied"])
        columns = {name: row[name] for name in COLUMNS}
        return HabiticaAccount(user_id=row["user_id"], login=login, **columns, **sealed)


def _data_place(user_id):
    """Returns where an account's sealed data lives."""
    return f"habitica_accounts:{user_id}:data"
