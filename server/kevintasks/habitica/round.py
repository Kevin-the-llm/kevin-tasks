"""One round of the sync: compares every linked task with Habitica, and brings over
what is new on either side.

A round can stop anywhere, when Habitica doesn't answer or the service stops. So
each step first changes Habitica, and then writes to our store what both sides
have. The next round goes on from there.
"""

import dataclasses

from ..store.habitica_accounts import LEAVING
from ..store.habitica_links import HabiticaLink
from ..store.problems import NotFound, Refused
from . import HabiticaInvalid, HabiticaNotFound
from .client import DOWN, UP
from .dailies import DailySync, RoundOutdated
from .days import read_habitica_day
from .mapping import (
    ALIAS_START,
    LONGEST_TITLE,
    alias_of,
    from_habitica,
    item_id_of,
    kind_of,
    start_date_of,
    write_fields,
)
from .merge import agreed_after_sending, first_agreed, merge
from .schedule import explain_no_rule
from .tasks import DAILY, TODO, is_own_task, read_profile, read_stats

# Habitica asks for this between calls that no person waits for.
SECONDS_BETWEEN_WRITES = 30

# Habitica takes this many new tasks in one call.
MOST_NEW_TASKS = 50

# With more tasks gone than this, and more than half of them, we ask first.
MOST_MISSING = 10

# Finished To Dos go away at Habitica after 30 days, so after a long pause a To Do
# that is gone may have been finished there.
LONGEST_PAUSE_SECONDS = 25 * 24 * 60 * 60

NO_ROOM = "There is no room for more tasks here."

TODO_FIELDS = ("title", "notes", "day", "difficulty", "checklist")
DAILY_FIELDS = ("title", "notes", "difficulty", "checklist")


class TooManyMissing(Exception):
    """So many tasks are gone from Habitica that the person has to say what to do."""

    def __init__(self, count):
        super().__init__()
        self.count = count


class Disconnected(Exception):
    """The person disconnected the account while the round was busy."""


class SyncRound:
    """Works for one person. pause is called between the changes at Habitica that
    nobody waits for."""

    def __init__(self, account, client, accounts, links, ticks, ours, time_zone, pause):
        self.account = account
        self.client = client
        self.accounts = accounts
        self.links = links
        self.ours = ours
        self.time_zone = time_zone
        self.pause = pause
        self.database = links.database
        self.user_id = account.user_id
        self.login = account.login
        self.dailies = DailySync(self, ticks)
        self._day = None

        # What stays at Habitica only: a title and a reason for each.
        self.not_copied = []

    def run(self):
        """Compares everything."""
        self._read_account()
        items = {}
        for item in self.client.list_tasks(self.login):
            if is_own_task(item):
                items[item["id"]] = item
        missing_answer = self.account.missing_answer
        found = self._find_items(items)
        if missing_answer is None:
            self._check_missing(found)
        if self.account.last_sync_at is None:
            self._pair_by_title(items)
        # Before any is deleted below: that one is no new item then.
        new_items = self._list_unlinked_items(items)
        for link, item in found:
            if item is None and missing_answer == "send_again":
                self.links.remove(link)
                continue
            if self._sync_again(link, item):
                self.pause(SECONDS_BETWEEN_WRITES)
        self._add_from_habitica(new_items)
        self._add_to_habitica()

    def _read_account(self):
        """Reads the stats, and keeps them for the app."""
        self.user = self.client.read_user(self.login)
        self._day = self._read_day()
        self.accounts.change(self.user_id, **read_profile(self.user))

    def _read_day(self):
        """Returns the HabiticaDay that it is now, by what the account said."""
        return read_habitica_day(self.user, self.ours.tasks.now(), self.time_zone)

    @property
    def day(self):
        """The HabiticaDay when the round began."""
        if self._day is None:
            self._read_account()
        return self._day

    def check_day(self, reads_again=False):
        """Stops the round when a tick would count for another day than when it began."""
        day = self.day
        if reads_again or day.is_reset_pending:
            self.user = self.client.read_user(self.login)
        if self._read_day() != day:
            raise RoundOutdated()

    def _find_items(self, items):
        """Returns each link with its item as Habitica has it, or None when it is gone.

        Finished To Dos are not among the items. Those that were finished on both
        sides the last time are left out."""
        found = []
        for link in self.links.everything(self.user_id):
            item = items.get(link.habitica_id)
            if item is None and self._has_nothing_to_do(link):
                continue
            if item is None:
                item = self._read_item(link)
            found.append((link, item))
        return found

    def _has_nothing_to_do(self, link):
        """Returns whether a To Do that isn't open at Habitica is as it should be."""
        task = self._find_task(link)
        if task is None:
            # There is no open To Do that has to go.
            self.links.remove(link)
            return True
        return self._is_settled(link, task)

    def _is_settled(self, link, task):
        """Returns whether a task is finished on both sides. It then stays as it is."""
        return task is not None and task.completed_at is not None and link.is_done

    def _read_item(self, link):
        """Returns a To Do or Daily as it is now, or None when it is gone."""
        try:
            return self.client.read_task(self.login, link.habitica_id)
        except HabiticaNotFound:
            return None

    def _check_missing(self, found):
        """Stops when a lot was deleted at Habitica, like when an account is reset."""
        open_links = [link for link, _item in found if link.kind == DAILY or not link.is_done]
        missing_items = [item for link, item in found if link in open_links and item is None]
        missing_count = len(missing_items)
        if missing_count > MOST_MISSING and missing_count > len(open_links) / 2:
            raise TooManyMissing(missing_count)

    def _sync_again(self, link, item):
        """Brings together one of the links that were there when the round began. Returns
        whether anything went to Habitica."""
        self._check_connected()
        link_now = self.links.find(link.item_id)
        if link_now is None:
            return False
        if link_now != link:
            # The person changed the task here meanwhile, and that went out already.
            item = self._read_item(link_now)
        return self.sync_link(link_now, item)

    def _check_connected(self):
        """Stops the round when the person doesn't want it any more."""
        account = self.accounts.find(self.user_id)
        if account is None or account.state == LEAVING or account.login != self.login:
            raise Disconnected()

    def sync_link(self, link, item):
        """Brings both sides of a link together. item is None when it is gone from
        Habitica. Returns whether anything went to Habitica."""
        link = self._settle_pending_score(link, item)
        task = self._find_task(link)
        if task is None:
            return self._delete_at_habitica(link, item)
        if item is None:
            self._handle_deleted(link, task)
            return False
        if link.kind == DAILY:
            return self.dailies.sync(link, item)
        if item["completed"]:
            return self._sync_finished_item(link, item, task)
        if task.completed_at is not None and link.is_done:
            self._reopen_ours(link, task)
            task = self._find_task(link)
            link = self.links.find(link.item_id)
        elif link.is_done:
            # It was reopened on both sides.
            link = self.links.change(link, is_done=False)
        has_sent = self.sync_fields(link, item)
        task = self._find_task(link)
        if task is not None and task.completed_at is not None:
            self.score(self.links.find(link.item_id), UP)
            has_sent = True
        return has_sent

    def _find_task(self, link):
        """Returns our side of a link, or None when that isn't at Habitica any more.

        A repeating task that is no Daily has a To Do for each date. A date that is over
        has a finished copy, or none when it was skipped."""
        copy = self.ours.find(link.item_id)
        if copy is not None and link.item_id != link.task_id:
            return copy
        task = self.ours.find(link.task_id)
        if task is None or kind_of(task) != link.kind or item_id_of(task) != link.item_id:
            return None
        return task

    def _settle_pending_score(self, link, item):
        """Finds out whether a tick arrived that we never got an answer to."""
        if link.pending_score is None:
            return link
        is_done = link.is_done
        if item is not None and item["completed"] == (link.pending_score == UP):
            is_done = item["completed"]
        return self.links.change(link, is_done=is_done, pending_score=None)

    def _delete_at_habitica(self, link, item):
        """Deletes a To Do or Daily whose task is gone here, or turned off. A finished To
        Do stays. Returns whether there was one to delete."""
        has_item = item is not None and (link.kind == DAILY or not item["completed"])
        if has_item:
            try:
                self.client.delete_task(self.login, link.habitica_id)
            except HabiticaNotFound:
                has_item = False
        self.links.remove(link)
        return has_item

    def _handle_deleted(self, link, task):
        """Follows what happened to a To Do or Daily that is gone from Habitica."""
        with self.database.transaction():
            self.links.remove(link)
            is_deleted_there = self.account.missing_answer == "delete" or not self._was_away_long()
            is_open_there = link.kind == DAILY or not link.is_done
            if not is_open_there or not is_deleted_there:
                return
            if link.kind == TODO and task.rrule is not None:
                # It was the To Do of one date.
                self.ours.skip(task)
            else:
                self.ours.delete(task)
        # Without its link, a task that is still open is sent again.

    def _was_away_long(self):
        """Returns whether the last round is too long ago to know what is gone."""
        last_sync_at = self.account.last_sync_at
        return last_sync_at is None or self.ours.tasks.now() - last_sync_at > LONGEST_PAUSE_SECONDS

    def _sync_finished_item(self, link, item, task):
        """Handles a To Do that is finished at Habitica. Returns whether anything went
        there."""
        if task.completed_at is not None:
            if not link.is_done:
                self.links.change(link, is_done=True)
            return False
        if link.is_done:
            # The person opened it again here.
            self.score(link, DOWN)
            self.sync_fields(self.links.find(link.item_id), {**item, "completed": False})
            return True
        with self.database.transaction():
            link = self._take_changes(link, item)
            self.links.change(link, is_done=True)
            self.ours.finish(self._find_task(link))
        return False

    def _reopen_ours(self, link, task):
        """Opens a task that the person opened again at Habitica."""
        with self.database.transaction():
            self.links.change(link, is_done=False)
            self.ours.reopen(task)

    def sync_fields(self, link, item):
        """Merges what a task says, and writes it on both sides. Returns whether
        anything went to Habitica."""
        task = self._find_task(link)
        fields, _sent = self._find_changes_for_habitica(link, task, item)
        if fields:
            # It may have changed since the round began.
            item = self.client.read_task(self.login, link.habitica_id)
        fields, sent = self._find_changes_for_habitica(link, task, item)
        if fields:
            agreed, ours, _theirs = self._compare(link, task, item)
            item = self.client.change_task(self.login, link.habitica_id, fields)
            link = dataclasses.replace(link, agreed=agreed_after_sending(agreed, ours, sent))
            if link.kind == DAILY:
                # The start that we gave it is no change by the person.
                day = from_habitica(item, self.time_zone).day
                link = dataclasses.replace(link, agreed=dataclasses.replace(link.agreed, day=day))
        with self.database.transaction():
            self._take_changes(link, item)
        return bool(fields)

    def _compare(self, link, task, item):
        """Returns what both sides agreed on, ours, and theirs, as SharedFields."""
        if link.kind == DAILY:
            return self.dailies.compare(link, task, item)
        theirs = from_habitica(item, self.time_zone)
        agreed = link.agreed or first_agreed(theirs)
        if task.rrule is not None:
            # Our rule says the day. Another one at Habitica is put back.
            agreed = dataclasses.replace(agreed, day=theirs.day)
        return agreed, self.ours.read_shared(task), theirs

    def _find_changes_for_habitica(self, link, task, item):
        """Returns the values that differ here and win: under Habitica's names, and as
        shared fields."""
        agreed, ours, theirs = self._compare(link, task, item)
        _for_kevin, sent, _agreed = merge(agreed, ours, theirs)
        names = [name for name in sent if name != "schedule"]
        fields = write_fields(dataclasses.replace(theirs, **sent), names, self.time_zone)
        if link.kind == DAILY:
            is_same_schedule = ours.schedule == theirs.schedule
            has_new_start = is_same_schedule and self.dailies.has_new_start(link, task, theirs)
            if "schedule" in sent or has_new_start:
                fields |= self.dailies.write_changed_schedule(link, task)
        return fields, sent

    def _take_changes(self, link, item):
        """Writes to our store what Habitica changed, and what both sides now have.
        Returns the link."""
        task = self._find_task(link)
        if task is None:
            return link
        agreed, ours, theirs = self._compare(link, task, item)
        for_kevin, _for_habitica, _agreed = merge(agreed, ours, theirs)
        if for_kevin:
            self.ours.change(task, for_kevin)
        # What the person changed here a moment ago differs from this, so it is sent
        # the next time.
        agreed = theirs
        if link.kind == DAILY:
            if "schedule" in for_kevin:
                self.dailies.follow_schedule(link, item)
            else:
                self.dailies.follow_start(link, theirs)
            agreed = self.dailies.keep_agreed(link, theirs)
        return self.links.change(link, agreed=agreed)

    def take_checklist(self, link, task, item):
        """Takes over the checklist of a Daily, before the date that it is for is
        finished."""
        agreed, ours, theirs = self._compare(link, task, item)
        for_kevin, _for_habitica, _agreed = merge(agreed, ours, theirs)
        if "checklist" in for_kevin:
            self.ours.change(task, {"checklist": for_kevin["checklist"]})

    def start_date_of(self, item):
        """Returns the day that a Daily counts from, where the person is."""
        return start_date_of(item, self.time_zone)

    def leave_out(self, item, reason):
        """Lists an item that stays at Habitica only."""
        self.not_copied.append({"title": _title_of(item), "reason": reason})

    def score(self, link, direction):
        """Ticks a To Do or Daily, or takes the tick back."""
        link = self.links.change(link, pending_score=direction)
        stats = self.client.score_task(self.login, link.habitica_id, direction)
        with self.database.transaction():
            self.links.change(link, is_done=direction == UP, pending_score=None)
            if stats is not None:
                self._keep_stats(stats)

    def _keep_stats(self, stats):
        """Shows the reward for a tick in the app right away."""
        self.accounts.change(self.user_id, **read_stats(stats))

    def _pair_by_title(self, items):
        """Links open tasks with the same title on both sides, the first time. A title
        that one side has twice is left alone."""
        ours = self._group_by_title(self._list_unlinked_tasks(), kind_of, lambda task: task.title)
        theirs = self._group_by_title(
            self._list_unlinked_items(items), lambda item: item["type"],
            lambda item: from_habitica(item, self.time_zone).title)
        for key, tasks in ours.items():
            matching_items = theirs.get(key, [])
            if len(tasks) == 1 and len(matching_items) == 1:
                link = self._link(tasks[0], matching_items[0])
                if self.sync_link(link, matching_items[0]):
                    self.pause(SECONDS_BETWEEN_WRITES)

    def _group_by_title(self, things, read_kind, read_title):
        """Returns things of the same kind and title together."""
        groups = {}
        for thing in things:
            groups.setdefault((read_kind(thing), read_title(thing)), []).append(thing)
        return groups

    def _list_unlinked_tasks(self):
        """Returns our open tasks that Habitica doesn't have."""
        linked_ids = {link.item_id for link in self.links.everything(self.user_id)}
        unlinked = []
        for task in self.ours.tasks.list_open_for_habitica(self.user_id):
            if item_id_of(task) not in linked_ids:
                unlinked.append(task)
        return unlinked

    def _list_unlinked_items(self, items):
        """Returns the open items at Habitica that we don't have."""
        linked_ids = {link.habitica_id for link in self.links.everything(self.user_id)}
        unlinked = []
        for item in items.values():
            if item["id"] in linked_ids:
                continue
            if item["type"] == DAILY and from_habitica(item, self.time_zone).schedule is None:
                self.leave_out(item, explain_no_rule(item))
                continue
            unlinked.append(item)
        return unlinked

    def _link(self, task, item):
        """Remembers that a task and an item belong together."""
        return self.links.save(HabiticaLink(
            item_id=item_id_of(task), user_id=self.user_id, task_id=task.id, habitica_id=item["id"],
            kind=item["type"], done_at_cron=self.day.last_cron if item["type"] == DAILY else None))

    def _add_from_habitica(self, new_items):
        """Makes a task for each new item at Habitica."""
        # Each new task goes on top, so the first one comes last.
        for item in reversed(new_items):
            self._check_connected()
            task = self._find_task_by_alias(item)
            if task is not None:
                # We made it, and stopped before we could write that down.
                self.sync_link(self._link(task, item), item)
                continue
            try:
                self._add_ours(item)
            except Refused:
                self.leave_out(item, NO_ROOM)

    def _find_task_by_alias(self, item):
        """Returns the task that an item was made for, or None."""
        alias = item.get("alias") or ""
        for task in self._list_unlinked_tasks():
            if alias == alias_of(task) and item["type"] == kind_of(task):
                return task
        return self._find_finished_by_alias(item, alias)

    def _find_finished_by_alias(self, item, alias):
        """Returns a finished task that an open To Do was made for, or None."""
        task = self.ours.find(alias.removeprefix(ALIAS_START))
        is_same = task is not None and alias == alias_of(task) and item["type"] == kind_of(task)
        return task if is_same and task.completed_at is not None else None

    def _add_ours(self, item):
        """Makes a task for an item from Habitica."""
        shared = from_habitica(item, self.time_zone)
        # What is done today at Habitica comes here with its next date.
        is_done = item["type"] == DAILY and item["completed"]
        ours, rule = shared, None
        if item["type"] == DAILY:
            rule = shared.schedule.rule
            ours = dataclasses.replace(shared, day=self.dailies.find_first_date(shared, is_done))
        with self.database.transaction():
            list_id = self.accounts.find(self.user_id).new_tasks_list_id
            task = self.ours.add(item["id"], ours, list_id, rule)
            link = self.links.change(self._link(task, item), is_done=is_done)
            agreed = shared if rule is None else self.dailies.keep_agreed(link, shared)
            self.links.change(link, agreed=agreed)

    def _add_to_habitica(self):
        """Makes an item for each new task of ours."""
        tasks = self._list_unlinked_tasks()
        for start in range(0, len(tasks), MOST_NEW_TASKS):
            if start > 0:
                self.pause(SECONDS_BETWEEN_WRITES)
            self._check_connected()
            self.send_new_tasks(self._drop_sent(tasks[start:start + MOST_NEW_TASKS]))

    def send_new_tasks(self, tasks):
        """Makes items for some tasks in one call. When Habitica refuses that because of
        one of them, each goes alone."""
        if not tasks:
            return
        try:
            items = self.client.create_tasks(self.login, [self._write_new_item(task) for task in tasks])
        except HabiticaInvalid:
            if len(tasks) == 1:
                self._link_by_alias(tasks[0])
                return
            for task in tasks:
                self.send_new_tasks([task])
            return
        for task, item in zip(tasks, items):
            self._remember_sent(task, item)

    def _drop_sent(self, tasks):
        """Returns the tasks as they are now, without those that went out or away during
        a pause."""
        open_tasks = []
        for task in tasks:
            task_now = self.ours.find(task.id)
            is_open = task_now is not None and task_now.completed_at is None
            if is_open and self.links.find(item_id_of(task_now)) is None:
                open_tasks.append(task_now)
        return open_tasks

    def _write_new_item(self, task):
        """Returns a task as Habitica makes one."""
        shared = self.ours.read_shared(task)
        fields = {"type": kind_of(task), "alias": alias_of(task)}
        if fields["type"] == DAILY:
            fields |= write_fields(shared, DAILY_FIELDS, self.time_zone)
            return fields | self.dailies.write_schedule(task, self.day.today)
        return fields | write_fields(shared, TODO_FIELDS, self.time_zone)

    def _remember_sent(self, task, item):
        """Links a task with the item that was just made for it."""
        link = self._link(task, item)
        self.links.change(link, agreed=from_habitica(item, self.time_zone))
        if link.kind == DAILY:
            # Dates before the start of the Daily are over.
            self.sync_link(self.links.find(link.item_id), item)

    def _link_by_alias(self, task):
        """Links a task with an item that we made for it earlier. Any other problem of
        Habitica with this task is left for the next round."""
        try:
            item = self.client.read_task(self.login, alias_of(task))
        except HabiticaNotFound:
            return
        link = self._link(task, item)
        # It is open here, so a finished one was opened again.
        link = self.links.change(link, is_done=item["completed"] and item["type"] == TODO)
        self.sync_link(link, item)

    def send_recent(self, task_ids):
        """Sends what the person changed a moment ago, without reading the rest."""
        root_ids = {self._find_root_id(task_id) for task_id in task_ids}
        for root_id in sorted(root_ids):
            for link in self._find_links(root_id):
                if self._has_news(link):
                    self.sync_link(link, self._read_item(link))
            self._send_new_task(root_id)

    def _find_links(self, root_id):
        """Returns the links of a task. One that was a date of a repeating task has its own."""
        links = self.links.list_for_task(self.user_id, root_id)
        own_link = self.links.find(root_id)
        if own_link is not None and own_link not in links:
            links.append(own_link)
        return links

    def _has_news(self, link):
        """Returns whether our side of a link differs from what both sides had. What the
        sync itself wrote here doesn't."""
        task = self._find_task(link)
        if task is None or link.pending_score is not None:
            return True
        if link.kind == DAILY:
            return self.dailies.has_news(link, task)
        is_finished = task.completed_at is not None
        return is_finished != link.is_done or self.ours.read_shared(task) != link.agreed

    def _find_root_id(self, task_id):
        """Returns the id of the task that has the link: the parent of a subtask, and the
        repeating task that a copy came from."""
        try:
            task = self.ours.tasks.get_with_deleted(self.user_id, task_id)
            if task.parent_id is not None:
                task = self.ours.tasks.get_with_deleted(self.user_id, task.parent_id)
        except NotFound:
            return task_id
        return task.series_id or task.id

    def _send_new_task(self, task_id):
        """Makes the item for a task that Habitica doesn't have yet."""
        task = self.ours.find(task_id)
        if task is None or task.completed_at is not None:
            return
        if self.links.find(item_id_of(task)) is None:
            self.send_new_tasks([task])


def _title_of(item):
    """Returns the title of an item, short enough to show."""
    return item["text"][:LONGEST_TITLE]
