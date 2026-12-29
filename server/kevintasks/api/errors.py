"""The answers that stop a call early."""


class ApiError(Exception):
    """Ends the call with this status. The message is shown to the person."""

    def __init__(self, status, message, code=None, headers=None):
        super().__init__(message)
        self.status = status
        self.message = message
        self.code = code
        self.headers = headers or {}


def bad_request(message):
    """The request is not valid."""
    return ApiError(400, message)


def not_found():
    """There is no such thing, or the person may not see it."""
    return ApiError(404, "not found")


REFUSALS = {
    "default_list": "Your default list can't be deleted.",
    "habitica_list": "New tasks from Habitica go to this list. Pick another list for them first.",
    "needs_date": "A time or a repeat needs a date.",
    "repeats_with_deadline": "A repeating task can't have a deadline.",
    "shared_habit": "A challenge or a group has this Habit, so it can only be scored.",
    "subtask_repeats": "A subtask can't repeat.",
    "too_deep": "A subtask can't have subtasks.",
    "too_many": "There is no room for more.",
}


def refused(code):
    """The change does not fit with what is there. The app knows the code."""
    return ApiError(409, REFUSALS[code], code=code)


def sign_in_again():
    """The login is missing, expired or not one of the owners'."""
    return ApiError(401, "sign in again")


def login_check_down():
    """LibreChat could not be asked. The app must not sign the person out."""
    return ApiError(
        503, "Can't check your login right now. Try again in a minute.",
        code="login_check_down", headers={"Retry-After": "30"})


def google_sign_in():
    """Google wants a new access token. The person's Kevin login is fine."""
    return ApiError(400, "Google asks you to sign in again.", code="google_sign_in")


def habitica_refused():
    """Habitica doesn't know the login. The person's Kevin login is fine."""
    return ApiError(
        400, "Habitica does not know this user ID and token.", code="habitica_refused")


def habitica_password_refused():
    """Habitica doesn't know the username and password, or the account has no password."""
    return ApiError(
        400,
        "Habitica does not know this username and password. If you sign in there with Google "
        "or Apple, use your API token instead.",
        code="habitica_refused")


def habitica_down():
    """Habitica doesn't answer, and everything else still works."""
    return ApiError(
        502, "Habitica can't be reached right now. Try again in a minute.", code="habitica_down")


def google_setup_wrong():
    """Whoever runs this server has to look at its ID and secret."""
    return ApiError(502, "Google doesn't take this server's own key. Check its Google settings.")


def google_down():
    """Google doesn't answer, and everything else still works."""
    return ApiError(502, "Google can't be reached right now. Try again in a minute.", code="google_down")
