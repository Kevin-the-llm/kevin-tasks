"""The part of a round that is about Dailies.

Habitica clears the Dailies and takes health for the missed ones when the person
opens it on a new day. This never starts that. It only makes sure that what was
finished here is ticked in time, and that a date without a task costs nothing.
"""

import dataclasses
import datetime

from ..repeats import ONE_DAY, latest_date, next_date
from ..store.habitica_ticks import SENT, TOO_LATE, WAITING
from .client import DOWN, UP
from .mapping import from_habitica, write_schedule
from .merge import first_agreed
from .schedule import explain_no_rule, first_date_from, rule_from_daily


class RoundOutdated(Exception):
    """Habitica cleared the Dailies while the round was busy, so it has to begin
    again."""


class DailySync:
    """Keeps repeating tasks and their Dailies in step, for one SyncRound."""

    def __init__(self, sync_round, ticks):
        self.round = sync_round
        self.ours = sync_round.ours
        self.links = sync_round.links
        self.ticks = ticks

    def sync(self, link, item):
        """Brings a repeating task and its Daily together. Returns whether anything went
        to Habitica."""
        day = self.round.day
        if from_habitica(item, self.round.time_zone).schedule is None:
            self.round.leave_out(item, explain_no_rule(item))
            return False
        if link.done_at_cron != day.last_cron:
            link = self._note_reset(link, item)
        has_sent = self._handle_reopened_copies(link, item)
        has_sent = self._send_ticks(link, item) or has_sent
        self._move_missed(link, day.tick_day)
        self._take_tick(self.links.find(link.item_id), item)
        self._move_missed(link, day.today)
        if day.is_reset_pending:
            # Everything but a tick waits until Habitica cleared the Dailies.
            return has_sent
        return self.round.sync_fields(self.links.find(link.item_id), item) or has_sent

    def _note_reset(self, link, item):
        """Remembers that Habitica cleared the Daily and its checklist. That is no change
        by the person, so our ticks stay."""
        agreed = link.agreed
        if agreed is not None:
            agreed = _with_ticks_of(agreed, from_habitica(item, self.round.time_zone))
        return self.links.change(
            link, is_done=False, done_at_cron=self.round.day.last_cron, agreed=agreed)

    def _handle_reopened_copies(self, link, item):
        """Takes back the tick of a date that is open again here. Returns whether
        anything went to Habitica."""
        has_sent = False
        for tick in self.ticks.list_for_series(link.task_id):
            if self.ours.is_finished(tick.copy_id):
                continue
            counts_on = datetime.date.fromisoformat(tick.counts_on)
            is_ticked = self.links.find(link.item_id).is_done and item["completed"]
            if tick.state == SENT and is_ticked and counts_on >= self.round.day.cron_day:
                self.round.score(self.links.find(link.item_id), DOWN)
                item["completed"] = False
                has_sent = True
            self.ticks.remove(tick)
        return has_sent

    def _send_ticks(self, link, item):
        """Ticks the Daily for the dates that were finished here, each on its day. Returns
        whether anything went to Habitica."""
        day = self.round.day
        has_sent = False
        for tick in self.ticks.list_for_series(link.task_id):
            counts_on = datetime.date.fromisoformat(tick.counts_on)
            if tick.state != WAITING:
                if counts_on < day.cron_day:
                    self.ticks.remove(tick)
                continue
            if counts_on < day.tick_day:
                self.ticks.set_state(tick, TOO_LATE)
            elif self._counts_now(counts_on):
                if not item["completed"]:
                    self.round.check_day()
                    self.round.score(self.links.find(link.item_id), UP)
                    item["completed"] = True
                    has_sent = True
                self.links.change(self.links.find(link.item_id), is_done=True)
                self.ticks.set_state(tick, SENT)
        return has_sent

    def _counts_now(self, counts_on):
        """Returns whether a tick for a day would be counted for it now. While a reset is
        pending, a tick for today would count for yesterday."""
        day = self.round.day
        if day.is_reset_pending:
            return day.cron_day <= counts_on < day.today
        return counts_on == day.today

    def _take_tick(self, link, item):
        """Follows a tick, or one that was taken back, that the person made at
        Habitica."""
        if item["completed"] == link.is_done:
            return
        if not item["completed"]:
            # A reset since the round began also takes ticks away.
            self.round.check_day(reads_again=True)
            self._reopen_last_copy(link)
            return
        task = self.ours.find(link.task_id)
        with self.links.database.transaction():
            self.links.change(link, is_done=True)
            if datetime.date.fromisoformat(task.date) <= self.round.day.tick_day:
                self._finish(link, task, item)

    def _finish(self, link, task, item):
        """Finishes the date that the person ticked at Habitica, with the ticks of its
        checklist."""
        self.round.take_checklist(dataclasses.replace(link, is_done=False), task, item)
        copy = self.ours.finish(task)
        for tick in self.ticks.list_for_series(task.id):
            if tick.copy_id == copy.id:
                self.ticks.set_state(tick, SENT)

    def _reopen_last_copy(self, link):
        """Opens the date again that the person took the tick from."""
        with self.links.database.transaction():
            self.links.change(link, is_done=False)
            sent_ticks = [tick for tick in self.ticks.list_for_series(link.task_id) if tick.state == SENT]
            if sent_ticks:
                self.ours.reopen_by_id(sent_ticks[-1].copy_id)
                self.ticks.remove(sent_ticks[-1])

    def _move_missed(self, link, day):
        """Moves a series to its latest date that has come. Those before it were missed,
        and Habitica takes the health for them."""
        with self.links.database.transaction():
            task = self.ours.find(link.task_id)
            repeat_start = datetime.date.fromisoformat(task.repeat_start)
            latest = latest_date(task.rrule, repeat_start, day)
            if latest is not None and latest > datetime.date.fromisoformat(task.date):
                self.ours.go_to_date(task, latest)

    def compare(self, link, task, item):
        """Returns what both sides agreed on, ours, and theirs, so that only real changes
        differ.

        The ticks of a checklist belong to one date. They are only compared while both
        sides are at the same one."""
        theirs = from_habitica(item, self.round.time_zone)
        agreed = link.agreed or first_agreed(theirs)
        # A new start is no change of the task: see has_new_start().
        agreed = dataclasses.replace(agreed, day=theirs.day)
        ours = dataclasses.replace(self.ours.read_shared(task), day=theirs.day)
        if not self._is_at_same_date(link, task):
            agreed = _with_ticks_of(agreed, theirs)
            ours = _with_ticks_of(ours, theirs)
        return agreed, ours, theirs

    def _is_at_same_date(self, link, task):
        """Returns whether our task and the Daily are about the same date now."""
        return not link.is_done and datetime.date.fromisoformat(task.date) <= self.round.day.today

    def keep_agreed(self, link, theirs):
        """Returns what to remember after a comparison: what Habitica has, but our ticks
        while they are for another date."""
        task = self.ours.find(link.task_id)
        if self._is_at_same_date(link, task):
            return theirs
        return _with_ticks_of(theirs, self.ours.read_shared(task))

    def find_first_date(self, shared, is_done):
        """Returns the first date of a Daily that is new here."""
        first_day = self.round.day.today
        if is_done:
            first_day += ONE_DAY
        first_date = datetime.date.fromisoformat(shared.day)
        return first_date_from(
            shared.schedule.rule, first_date, max(first_date, first_day)).isoformat()

    def follow_schedule(self, link, item):
        """Gives our task the rule and the next date of a Daily that was changed."""
        task = self.ours.find(link.task_id)
        rule, first_date = rule_from_daily(item, self.round.start_date_of(item))
        date = first_date_from(rule, first_date, self._first_open_day(link))
        self.ours.change_rule(task, rule, date)

    def _first_open_day(self, link):
        """Returns the first day that isn't done at Habitica yet."""
        today = self.round.day.today
        return today + ONE_DAY if link.is_done else today

    def follow_start(self, link, theirs):
        """Moves our task to a later start that the person gave the Daily."""
        if link.agreed is None or theirs.day == link.agreed.day:
            return
        task = self.ours.find(link.task_id)
        if theirs.day > task.date and theirs.day > self.round.day.today.isoformat():
            self.ours.go_to_date(task, datetime.date.fromisoformat(theirs.day))

    def has_new_start(self, link, task, theirs):
        """Returns whether the Daily has to start on another day.

        That is so when it is due on a date that our task doesn't have, like one that
        was skipped, or when it starts only after our date."""
        if theirs.schedule is None:
            return False
        if link.agreed is not None and theirs.day != link.agreed.day:
            # The person changed it there.
            return False
        start = datetime.date.fromisoformat(theirs.day)
        date = datetime.date.fromisoformat(task.date)
        first_open_day = self._first_open_day(link)
        if start > max(date, first_open_day):
            return True
        due_date = first_date_from(theirs.schedule.rule, start, first_open_day)
        while due_date < date:
            if not self.ours.has_finished_date(task, due_date):
                return True
            due_date = next_date(theirs.schedule.rule, start, due_date, due_date)
        return False

    def write_schedule(self, task, first_day):
        """Returns the schedule for the Daily of a task. It starts on the first date by
        the rule that is still to come."""
        repeat_start = datetime.date.fromisoformat(task.repeat_start)
        date = datetime.date.fromisoformat(task.date)
        start = first_date_from(task.rrule, repeat_start, max(date, first_day))
        return write_schedule(task, start, self.round.time_zone)

    def write_changed_schedule(self, link, task):
        """Returns the schedule for a Daily that is there already."""
        return self.write_schedule(task, self._first_open_day(link))

    def has_news(self, link, task):
        """Returns whether our side changed since both sides were compared."""
        if link.agreed is None or link.pending_score is not None:
            return True
        for tick in self.ticks.list_for_series(task.id):
            if tick.state == WAITING or not self.ours.is_finished(tick.copy_id):
                return True
        ours = dataclasses.replace(self.ours.read_shared(task), day=link.agreed.day)
        return ours != link.agreed or self.has_new_start(link, task, link.agreed)


def _with_ticks_of(shared, other):
    """Returns SharedFields with the ticks of another one, for the items that both
    have."""
    ticks = {item.id: item.is_ticked for item in other.checklist}
    checklist = []
    for item in shared.checklist:
        checklist.append(dataclasses.replace(item, is_ticked=ticks.get(item.id, item.is_ticked)))
    return dataclasses.replace(shared, checklist=tuple(checklist))
