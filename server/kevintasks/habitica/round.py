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
from .mapping import (
    ALIAS_START,
    LONGEST_TITLE,
    alias_of,
    from_habitica,
    item_id_of,
    kind_of,
    write_fields,
)
from .merge import agreed_after_sending, first_agreed, merge
from .tasks import TODO, is_own_task, read_profile, read_stats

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

ALL_FIELDS = ("title", "notes", "day", "difficulty", "checklist")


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

    def __init__(self, account, client, accounts, links, ours, time_zone, pause):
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
        self.accounts.change(self.user_id, **read_profile(self.user))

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
        open_links = [link for link, _item in found if not link.is_done]
        missing_count = len([link for link, item in found if item is None and not link.is_done])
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
        if item["completed"]:
            return self._sync_finished_item(link, item, task)
        if task.completed_at is not None and link.is_done:
            self._reopen_ours(link, task)
            task = self._find_task(link)
            link = self.links.find(link.item_id)
        elif link.is_done:
            # It was reopened on both sides.
            link = self.links.change(link, is_done=False)
        has_sent = self._sync_fields(link, item)
        task = self._find_task(link)
        if task is not None and task.completed_at is not None:
            self._score(self.links.find(link.item_id), UP)
            has_sent = True
        return has_sent

    def _find_task(self, link):
        """Returns our side of a link, or None when it has no place at Habitica."""
        task = self.ours.find(link.task_id)
        if task is None or task.rrule is not None:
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
        """Deletes an open To Do whose task is gone here, or turned off. Returns whether
        there was one."""
        has_item = item is not None and not item["completed"]
        if has_item:
            try:
                self.client.delete_task(self.login, link.habitica_id)
            except HabiticaNotFound:
                has_item = False
        self.links.remove(link)
        return has_item

    def _handle_deleted(self, link, task):
        """Follows what happened to a To Do that is gone from Habitica."""
        with self.database.transaction():
            self.links.remove(link)
            is_deleted_there = self.account.missing_answer == "delete" or not self._was_away_long()
            if not link.is_done and is_deleted_there:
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
            self._score(link, DOWN)
            self._sync_fields(self.links.find(link.item_id), {**item, "completed": False})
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

    def _sync_fields(self, link, item):
        """Merges what a task says, and writes it on both sides. Returns whether
        anything went to Habitica."""
        ours = self.ours.read_shared(self._find_task(link))
        has_changes = self._find_changes_for_habitica(link, ours, item)
        if has_changes:
            # It may have changed since the round began.
            item = self.client.read_task(self.login, link.habitica_id)
        sent = self._find_changes_for_habitica(link, ours, item)
        if sent:
            in_habitica = from_habitica(item, self.time_zone)
            fields = write_fields(dataclasses.replace(in_habitica, **sent), sent, self.time_zone)
            item = self.client.change_task(self.login, link.habitica_id, fields)
            agreed = agreed_after_sending(link.agreed or first_agreed(in_habitica), ours, sent)
            link = dataclasses.replace(link, agreed=agreed)
        with self.database.transaction():
            self._take_changes(link, item)
        return bool(sent)

    def _find_changes_for_habitica(self, link, ours, item):
        """Returns the shared fields that have another value here than at Habitica, and
        that win."""
        in_habitica = from_habitica(item, self.time_zone)
        _for_kevin, for_habitica, _agreed = merge(link.agreed, ours, in_habitica)
        return for_habitica

    def _take_changes(self, link, item):
        """Writes to our store what Habitica changed, and what both sides now have.
        Returns the link."""
        task = self._find_task(link)
        in_habitica = from_habitica(item, self.time_zone)
        if task is None:
            return link
        for_kevin, _for_habitica, _agreed = merge(link.agreed, self.ours.read_shared(task), in_habitica)
        if for_kevin:
            self.ours.change(task, for_kevin)
        # What the person changed here a moment ago differs from this, so it is sent
        # the next time.
        return self.links.change(link, agreed=in_habitica)

    def _score(self, link, direction):
        """Ticks a To Do, or takes the tick back."""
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
            if self._can_send(task) and item_id_of(task) not in linked_ids:
                unlinked.append(task)
        return unlinked

    def _can_send(self, task):
        """Returns whether this version knows what to do with a task."""
        return task.rrule is None

    def _list_unlinked_items(self, items):
        """Returns the open items at Habitica that we don't have."""
        linked_ids = {link.habitica_id for link in self.links.everything(self.user_id)}
        unlinked = []
        for item in items.values():
            if self._can_take(item) and item["id"] not in linked_ids:
                unlinked.append(item)
        return unlinked

    def _can_take(self, item):
        """Returns whether this version knows what to do with an item."""
        return item["type"] == TODO and not item["completed"]

    def _link(self, task, item):
        """Remembers that a task and an item belong together."""
        return self.links.save(HabiticaLink(
            item_id=item_id_of(task), user_id=self.user_id, task_id=task.id, habitica_id=item["id"],
            kind=item["type"]))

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
                self.not_copied.append({"title": _title_of(item), "reason": NO_ROOM})

    def _find_task_by_alias(self, item):
        """Returns the task that an item was made for, or None."""
        alias = item.get("alias") or ""
        if not alias.startswith(ALIAS_START):
            return None
        return self._find_task_by_item_id(alias.removeprefix(ALIAS_START))

    def _find_task_by_item_id(self, item_id):
        """Returns the task that has this id at Habitica, or None."""
        task = self.ours.find(item_id)
        if task is None or not self._can_send(task):
            return None
        return task

    def _add_ours(self, item):
        """Makes a task for an item from Habitica."""
        shared = from_habitica(item, self.time_zone)
        with self.database.transaction():
            list_id = self.accounts.find(self.user_id).new_tasks_list_id
            task = self.ours.add(item["id"], shared, list_id)
            link = self._link(task, item)
            self.links.change(link, agreed=shared)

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
        return {
            "type": kind_of(task), "alias": alias_of(task),
            **write_fields(shared, ALL_FIELDS, self.time_zone)}

    def _remember_sent(self, task, item):
        """Links a task with the item that was just made for it."""
        link = self._link(task, item)
        self.links.change(link, agreed=from_habitica(item, self.time_zone))

    def _link_by_alias(self, task):
        """Links a task with an item that we made for it earlier. Any other problem of
        Habitica with this task is left for the next round."""
        try:
            item = self.client.read_task(self.login, alias_of(task))
        except HabiticaNotFound:
            return
        link = self._link(task, item)
        # It is open here, so a finished one was opened again.
        link = self.links.change(link, is_done=item["completed"])
        self.sync_link(link, item)

    def send_recent(self, task_ids):
        """Sends what the person changed a moment ago, without reading the rest."""
        for task_id in task_ids:
            root_id = self._find_root_id(task_id)
            links = self.links.list_for_task(self.user_id, root_id)
            for link in links:
                if self._has_news(link):
                    self.sync_link(link, self._read_item(link))
            if not links:
                self._send_new_task(root_id)

    def _has_news(self, link):
        """Returns whether our side of a link differs from what both sides had. What the
        sync itself wrote here doesn't."""
        task = self._find_task(link)
        if task is None or link.pending_score is not None:
            return True
        is_finished = task.completed_at is not None
        return is_finished != link.is_done or self.ours.read_shared(task) != link.agreed

    def _find_root_id(self, task_id):
        """Returns the id of a task's parent, or its own."""
        try:
            task = self.ours.tasks.get_with_deleted(self.user_id, task_id)
        except NotFound:
            return task_id
        return task.parent_id or task.id

    def _send_new_task(self, task_id):
        """Makes the item for a task that Habitica doesn't have yet."""
        task = self.ours.find(task_id)
        if task is not None and task.completed_at is None and self._can_send(task):
            self.send_new_tasks([task])


def _title_of(item):
    """Returns the title of an item, short enough to show."""
    return item["text"][:LONGEST_TITLE]
