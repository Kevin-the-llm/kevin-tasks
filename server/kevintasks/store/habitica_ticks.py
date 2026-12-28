"""Which finished copies of a repeating task still have to be ticked at Habitica."""

import dataclasses

from ..habitica.days import day_at
from ..habitica.tasks import DAILY
from ..times import DAY_FORMAT

WAITING = "waiting"
SENT = "sent"
TOO_LATE = "too_late"


@dataclasses.dataclass(frozen=True)
class HabiticaTick:
    """The tick for one finished date of a Daily.

    counts_on is Habitica's day that it is for."""

    copy_id: str
    user_id: str
    series_id: str
    counts_on: str
    state: str


class HabiticaTickStore:
    """Reads and writes the habitica_ticks table."""

    def __init__(self, database, accounts, people):
        self.database = database
        self.accounts = accounts
        self.people = people

    def note_finished(self, user_id, series_id, finished_copy):
        """Remembers to tick the Daily of a series, if it has one."""
        link = self.database.row(
            "SELECT 1 FROM habitica_links WHERE item_id = ? AND kind = ?", (series_id, DAILY))
        account = self.accounts.find(user_id)
        if link is None or account is None:
            return
        time_zone = self.people.settings(user_id).time_zone
        finished_on = day_at(finished_copy.completed_at, time_zone, account.day_start)
        counts_on = max(finished_copy.date, finished_on.strftime(DAY_FORMAT))
        self.save(HabiticaTick(finished_copy.id, user_id, series_id, counts_on, WAITING))

    def list_for_series(self, series_id):
        """Returns the ticks of a series, the oldest first."""
        rows = self.database.rows(
            "SELECT * FROM habitica_ticks WHERE series_id = ? ORDER BY counts_on, copy_id", (series_id,))
        return [HabiticaTick(**dict(row)) for row in rows]

    def save(self, tick):
        """Keeps a tick in place of the one for the same copy."""
        self.database.execute(
            "INSERT OR REPLACE INTO habitica_ticks (copy_id, user_id, series_id, counts_on, state) "
            "VALUES (:copy_id, :user_id, :series_id, :counts_on, :state)", dataclasses.asdict(tick))

    def set_state(self, tick, state):
        """Keeps what became of a tick."""
        self.save(dataclasses.replace(tick, state=state))

    def remove(self, tick):
        """Forgets a tick."""
        self.database.execute("DELETE FROM habitica_ticks WHERE copy_id = ?", (tick.copy_id,))
