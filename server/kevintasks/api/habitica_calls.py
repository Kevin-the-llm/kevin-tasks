"""The calls that connect Habitica.

Without KEVINTASKS_HABITICA_CLIENT they all answer 404, and the app hides Habitica.
"""

from ..habitica import (
    HabiticaBusy,
    HabiticaDown,
    HabiticaInvalid,
    HabiticaLogin,
    HabiticaNotFound,
    HabiticaRefused,
)
from ..habitica.mapping import kind_of
from ..habitica.tasks import DAILY, is_own_task, read_profile
from ..store.habitica_accounts import ASKS, LEAVING, ON, UNREACHABLE, HabiticaAccount
from ..times import day_in_zone, format_seconds
from . import validate
from .errors import (
    bad_request,
    habitica_down,
    habitica_password_refused,
    habitica_refused,
    not_found,
)

# Habitica also ignores spaces around both.
PASSWORD_CHECKS = {
    "username": validate.filled_text_up_to(320),
    "password": validate.filled_text_up_to(1024),
}
LOGIN_CHECKS = {"user_id": validate.app_made_id, "api_token": validate.app_made_id}
CONNECT_CHECKS = {**LOGIN_CHECKS, "new_tasks_list_id": validate.app_made_id}
CHANGE_CHECKS = {"new_tasks_list_id": validate.app_made_id}
MISSING_CHECKS = {"action": validate.one_of(("delete", "send_again"))}
DISCONNECT_CHECKS = {"deletes_in_habitica": validate.switch}

NOT_CONNECTED = {
    "state": "off",
    "username": None,
    "level": None,
    "health": None,
    "experience": None,
    "gold": None,
    "new_tasks_list_id": None,
    "last_sync_at": None,
    "missing_count": 0,
    "not_copied": [],
}


def get_habitica(request):
    """GET /v1/habitica"""
    check_is_on(request)
    account = request.services.habitica_accounts.find(request.person.id)
    if account is not None and account.state in (ON, UNREACHABLE):
        request.services.habitica_syncer.ask_for_round(account)
    return 200, account_json(account)


def post_habitica_login(request):
    """POST /v1/habitica/login"""
    check_is_on(request)
    fields = validate.checked_fields(
        request.read_json(), PASSWORD_CHECKS, required=PASSWORD_CHECKS)
    client = request.services.habitica_client.for_waiting_person()
    try:
        login = client.log_in(fields["username"], fields["password"])
    except (HabiticaInvalid, HabiticaRefused):
        raise habitica_password_refused() from None
    except (HabiticaBusy, HabiticaDown, HabiticaNotFound):
        raise habitica_down() from None
    return 200, {"user_id": login.user_id, "api_token": login.api_token}


def post_habitica_check(request):
    """POST /v1/habitica/check"""
    check_is_on(request)
    fields = validate.checked_fields(request.read_json(), LOGIN_CHECKS, required=LOGIN_CHECKS)
    login = HabiticaLogin(fields["user_id"], fields["api_token"])
    client = request.services.habitica_client.for_waiting_person()
    profile = read_profile(ask_habitica(client.read_user, login))
    counts = {"todo": 0, "daily": 0}
    for item in ask_habitica(client.list_tasks, login):
        if is_own_task(item):
            counts[item["type"]] += 1
    tasks = request.services.tasks.list_open_for_habitica(request.person.id)
    our_daily_count = len([task for task in tasks if kind_of(task) == DAILY])
    return 200, {
        "username": profile["username"],
        "todo_count": counts["todo"],
        "daily_count": counts["daily"],
        "kevin_todo_count": len(tasks) - our_daily_count,
        "kevin_daily_count": our_daily_count,
    }


def put_habitica(request):
    """PUT /v1/habitica"""
    check_is_on(request)
    fields = validate.checked_fields(request.read_json(), CONNECT_CHECKS, required=CONNECT_CHECKS)
    login = HabiticaLogin(fields["user_id"], fields["api_token"])
    client = request.services.habitica_client.for_waiting_person()
    profile = read_profile(ask_habitica(client.read_user, login))
    if request.services.habitica_accounts.is_in_use(login.user_id, request.person.id):
        raise bad_request("Somebody else here has connected this Habitica account.")
    with request.services.database.transaction():
        _use_list(request, fields["new_tasks_list_id"])
        account = _connect(request, login, fields["new_tasks_list_id"], profile)
    request.services.habitica_syncer.want_round(request.person.id)
    return 200, account_json(account)


def _connect(request, login, new_tasks_list_id, profile):
    """Keeps the login. For the account that was there before, the links stay."""
    user_id = request.person.id
    accounts = request.services.habitica_accounts
    old_account = accounts.find(user_id)
    if old_account is not None and old_account.login.user_id == login.user_id:
        return accounts.change(
            user_id, login=login, state=ON, new_tasks_list_id=new_tasks_list_id, **profile)
    accounts.remove(user_id)
    time_zone = request.services.people.settings(user_id).time_zone
    today = day_in_zone(request.services.tasks.now(), time_zone)
    account = HabiticaAccount(
        user_id=user_id, login=login, state=ON, new_tasks_list_id=new_tasks_list_id,
        linked_on=today.isoformat(), **profile)
    accounts.save(account)
    return account


def patch_habitica(request):
    """PATCH /v1/habitica"""
    check_is_on(request)
    fields = validate.checked_fields(request.read_json(), CHANGE_CHECKS, required=CHANGE_CHECKS)
    find_account(request)
    _use_list(request, fields["new_tasks_list_id"])
    return 200, account_json(
        request.services.habitica_accounts.change(request.person.id, **fields))


def _use_list(request, list_id):
    """Lets a list take new tasks from Habitica. It then has to be in Habitica."""
    task_list = request.services.lists.get(request.person.id, list_id)
    if not task_list.is_in_habitica:
        request.services.lists.change(request.person.id, list_id, {"is_in_habitica": True})


def post_habitica_missing(request):
    """POST /v1/habitica/missing"""
    check_is_on(request)
    fields = validate.checked_fields(request.read_json(), MISSING_CHECKS, required=MISSING_CHECKS)
    account = find_account(request)
    if account.state == ASKS:
        account = request.services.habitica_accounts.change(
            request.person.id, state=ON, missing_count=0, missing_answer=fields["action"])
        request.services.habitica_syncer.want_round(request.person.id)
    return 200, account_json(account)


def delete_habitica(request):
    """DELETE /v1/habitica"""
    check_is_on(request)
    fields = validate.checked_fields(
        request.read_json(), DISCONNECT_CHECKS, required=DISCONNECT_CHECKS)
    accounts = request.services.habitica_accounts
    if not fields["deletes_in_habitica"]:
        accounts.remove(request.person.id)
    elif accounts.change(request.person.id, state=LEAVING) is not None:
        # That takes a while, so it goes on after this answer.
        request.services.habitica_syncer.want_round(request.person.id)
    return 200, {}


def check_is_on(request):
    """Answers as if there were no such call when this home has no Habitica."""
    if request.services.habitica_client is None:
        raise not_found()


def find_account(request):
    """Returns the person's account. Stops the call without one."""
    account = request.services.habitica_accounts.find(request.person.id)
    if account is None or account.state == LEAVING:
        raise not_found()
    return account


def ask_habitica(ask, *arguments):
    """Calls the client, and turns its problems into answers for the app."""
    try:
        return ask(*arguments)
    except HabiticaRefused:
        raise habitica_refused() from None
    except (HabiticaBusy, HabiticaDown, HabiticaInvalid, HabiticaNotFound):
        raise habitica_down() from None


def account_json(account):
    """Writes an account in the API's form, without the login."""
    if account is None or account.state == LEAVING:
        return NOT_CONNECTED
    return {
        "state": account.state,
        "username": account.username,
        "level": account.level,
        "health": account.health,
        "experience": account.experience,
        "gold": account.gold,
        "new_tasks_list_id": account.new_tasks_list_id,
        "last_sync_at": format_seconds(account.last_sync_at),
        "missing_count": account.missing_count,
        "not_copied": list(account.not_copied),
    }


ROUTES = [
    ("GET", "/v1/habitica", get_habitica),
    ("PUT", "/v1/habitica", put_habitica),
    ("PATCH", "/v1/habitica", patch_habitica),
    ("DELETE", "/v1/habitica", delete_habitica),
    ("POST", "/v1/habitica/login", post_habitica_login),
    ("POST", "/v1/habitica/check", post_habitica_check),
    ("POST", "/v1/habitica/missing", post_habitica_missing),
]
