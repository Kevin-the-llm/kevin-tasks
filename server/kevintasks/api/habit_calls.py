"""The calls for the Habits of a connected Habitica account.

Habits are only at Habitica, so each call asks there. Without an account they all
answer 404.
"""

from ..habitica import HabiticaNotFound
from ..habitica.client import HabiticaClient
from ..habitica.habits import read_habit, write_habit
from ..habitica.tasks import read_stats
from . import validate
from .errors import not_found
from .habitica_calls import account_json, ask_habitica, check_is_on, find_account


def get_habits(request):
    """GET /v1/habitica/habits"""
    login = _find_login(request)
    items = _ask(request, HabiticaClient.list_habits, login)
    return 200, {"habits": [read_habit(item) for item in items]}


def post_habit(request):
    """POST /v1/habitica/habits"""
    login = _find_login(request)
    fields = validate.new_habit(request.read_json())
    new_item = {"type": "habit", **write_habit(fields)}
    [item] = _ask(request, HabiticaClient.create_tasks, login, [new_item])
    return 201, read_habit(item)


def patch_habit(request):
    """PATCH /v1/habitica/habits/{id}"""
    login = _find_login(request)
    changes = write_habit(validate.habit_change(request.read_json()))
    item = _ask(request, HabiticaClient.change_task, login, request.path_values["id"], changes)
    return 200, read_habit(item)


def delete_habit(request):
    """DELETE /v1/habitica/habits/{id}"""
    login = _find_login(request)
    _ask(request, HabiticaClient.delete_task, login, request.path_values["id"])
    return 200, {}


def post_habit_score(request):
    """POST /v1/habitica/habits/{id}/score"""
    login = _find_login(request)
    direction = validate.habit_direction(request.read_json())
    stats = _ask(request, HabiticaClient.score_task, login, request.path_values["id"], direction)
    if stats is None:
        # A To Do that was ticked already. A Habit counts each time.
        raise not_found()
    accounts = request.services.habitica_accounts
    return 200, account_json(accounts.change(request.person.id, **read_stats(stats)))


def _find_login(request):
    """Returns the person's login at Habitica. Stops the call without one."""
    check_is_on(request)
    return find_account(request).login


def _ask(request, call, *arguments):
    """Makes a call of the client that gives up soon, because the person waits."""
    client = request.services.habitica_client.for_waiting_person()

    def ask():
        try:
            return call(client, *arguments)
        except HabiticaNotFound:
            raise not_found() from None
    return ask_habitica(ask)


ROUTES = [
    ("GET", "/v1/habitica/habits", get_habits),
    ("POST", "/v1/habitica/habits", post_habit),
    ("PATCH", "/v1/habitica/habits/{id}", patch_habit),
    ("DELETE", "/v1/habitica/habits/{id}", delete_habit),
    ("POST", "/v1/habitica/habits/{id}/score", post_habit_score),
]

# They wait for Habitica, so the server doesn't keep their answers.
WRITES = (post_habit, patch_habit, delete_habit, post_habit_score)
