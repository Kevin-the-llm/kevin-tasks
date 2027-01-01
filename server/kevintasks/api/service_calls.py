"""The calls for Kevin's other services in the cluster. No app makes them."""

import hmac
import uuid

from ..models import Task
from ..times import DAY_FORMAT, day_in_zone, format_seconds
from . import validate
from .auth import user_id_for
from .errors import bad_request, not_found, sign_in_again
from .task_calls import complete_task, delete_task, reopen_task, write_task

TASKS_PATH = "/v1/service/tasks"
TASK_PATH = "/v1/service/tasks/{id}"
COMPLETE_PATH = "/v1/service/tasks/{id}/complete"
REOPEN_PATH = "/v1/service/tasks/{id}/reopen"
SERVICE_PATHS = (TASKS_PATH, TASK_PATH, COMPLETE_PATH, REOPEN_PATH)


def find_person(request):
    """Returns whom one of Kevin's services asks about, or None for somebody who
    doesn't use the app. That person gets no account here."""
    _require_secret(request)
    services = request.services
    user_id = user_id_for(request.headers.get("X-User-Email", ""))
    person = None
    if services.auth.is_owner(user_id):
        person = services.people.find(user_id)
    if person is None and request.command != "GET":
        raise not_found()
    return person


def _require_secret(request):
    """Stops the call unless it comes from one of Kevin's services."""
    secret = request.services.service_secret
    if not secret:
        raise not_found()
    given = request.headers.get("X-MCP-Secret", "")
    if not hmac.compare_digest(given.encode(), secret.encode()):
        raise sign_in_again()


def get_tasks(request):
    """GET /v1/service/tasks"""
    choice, value = validate.service_query(request.query)
    if request.person is None:
        return 200, {"tasks": []}
    user_id = request.person.id
    tasks = _find_tasks(request.services, user_id, choice, value)
    lists = {}
    for task_list in request.services.lists.everything(user_id):
        lists[task_list.id] = task_list
    return 200, {"tasks": [_write_short(task, lists[task.list_id]) for task in tasks]}


def _find_tasks(services, user_id, choice, value):
    """Returns the tasks that validate.service_query() says a service asks for."""
    if choice == "open":
        return services.tasks.list_all_open(user_id)
    if choice == "finished_since":
        return services.tasks.list_finished_since(user_id, value)
    if choice == "late":
        return services.tasks.list_open_before(user_id, _today(services, user_id))
    first_day, last_day = value
    return services.tasks.list_open_between(user_id, first_day, last_day)


def _today(services, user_id):
    """Returns the date where a person is."""
    time_zone = services.people.settings(user_id).time_zone
    return day_in_zone(services.tasks.now(), time_zone).strftime(DAY_FORMAT)


def _write_short(task, task_list):
    """Returns what another service needs to know about a task."""
    return {
        "id": task.id,
        "title": task.title,
        "links": list(task.links),
        "list_title": task_list.title,
        "is_default_list": task_list.is_default,
        "date": task.date,
        "time": task.time,
        "deadline": task.deadline,
        "tags": list(task.tags),
        "rrule": task.rrule,
        "completed_at": format_seconds(task.completed_at),
    }


def post_task(request):
    """POST /v1/service/tasks"""
    if request.headers.get("Idempotency-Key") is None:
        raise bad_request("send an Idempotency-Key")
    fields = validate.new_service_task(request.read_json())
    task_list = _pick_list(request.services.lists, request.person.id, fields.pop("list_title", None))
    new_task = Task(id=str(uuid.uuid4()), list_id=task_list.id, **fields)
    task, _is_new = request.services.tasks.add(request.person.id, new_task)
    return 201, write_task(task)


def _pick_list(lists, user_id, title):
    """Returns the list with a title, or the default list without one."""
    if title is None:
        return lists.get_default(user_id)
    return lists.find_or_add(user_id, title)


def patch_task(request):
    """PATCH /v1/service/tasks/{id}"""
    fields = validate.service_change(request.read_json())
    task = request.services.tasks.change(request.person.id, request.path_values["id"], fields)
    return 200, write_task(task)


ROUTES = [
    ("GET", TASKS_PATH, get_tasks),
    ("POST", TASKS_PATH, post_task),
    ("PATCH", TASK_PATH, patch_task),
    ("DELETE", TASK_PATH, delete_task),
    ("POST", COMPLETE_PATH, complete_task),
    ("POST", REOPEN_PATH, reopen_task),
]
