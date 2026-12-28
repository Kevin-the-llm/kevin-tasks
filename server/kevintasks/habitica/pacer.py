"""Keeps the calls to Habitica under its limit of 30 a minute for each account."""

import threading
import time

from . import HabiticaBusy

CALLS_PER_MINUTE = 20
SECONDS_COUNTED = 60


class Pacer:
    """Says when an account may be asked again. The person's own Habitica app needs
    room under the same limit, so we use only a part of it."""

    def __init__(self, clock=time.monotonic, wait=time.sleep):
        self._clock = clock
        self._wait = wait
        self._lock = threading.Lock()
        # By account: when the calls of the last minute were, and when a 429 ends.
        self._call_times = {}
        self._held_back_until = {}

    def take_turn(self, account_id, most_seconds):
        """Waits until one more call is fine, and counts it.

        Raises HabiticaBusy when that takes longer than most_seconds."""
        give_up_at = self._clock() + most_seconds
        while True:
            with self._lock:
                seconds_left = self._seconds_until_free(account_id)
                if seconds_left <= 0:
                    self._call_times[account_id].append(self._clock())
                    return
                if self._clock() + seconds_left > give_up_at:
                    raise HabiticaBusy(seconds_left)
            self._wait(seconds_left)

    def hold_back(self, account_id, seconds):
        """Stops every call for an account for some time."""
        with self._lock:
            self._held_back_until[account_id] = self._clock() + seconds

    def _seconds_until_free(self, account_id):
        """Returns how long to wait. Forgets the calls that no longer count."""
        now = self._clock()
        call_times = self._call_times.get(account_id, [])
        call_times = [called_at for called_at in call_times if called_at > now - SECONDS_COUNTED]
        self._call_times[account_id] = call_times
        free_at = self._held_back_until.get(account_id, now)
        if len(call_times) >= CALLS_PER_MINUTE:
            free_at = max(free_at, call_times[0] + SECONDS_COUNTED)
        return free_at - now
