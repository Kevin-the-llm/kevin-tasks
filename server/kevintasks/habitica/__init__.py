"""Keeps a person's tasks in step with their account at Habitica."""

import dataclasses


@dataclasses.dataclass(frozen=True)
class HabiticaLogin:
    """What an account answers to. The token gives full access to it, so it is not
    shown when the login is printed."""

    user_id: str
    api_token: str = dataclasses.field(repr=False)


class HabiticaRefused(Exception):
    """Habitica doesn't know the user id and token."""


class HabiticaNotFound(Exception):
    """There is no such task at Habitica, or not any more."""


class HabiticaInvalid(Exception):
    """Habitica doesn't take what we sent, like an alias that is in use."""


class HabiticaBusy(Exception):
    """We have to wait before the next call."""

    def __init__(self, retry_after):
        super().__init__()
        self.retry_after = retry_after


class HabiticaDown(Exception):
    """Habitica can't be reached, is too slow, or has a problem of its own."""
