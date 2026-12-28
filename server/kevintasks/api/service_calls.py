"""The calls for Kevin's other services in the cluster. No app makes them."""

import hmac
import uuid

from ..models import Task
from ..times import DAY_FORMAT, day_in_zone
from . import validate
from .auth import user_id_for
from .errors import bad_request, not_found, sign_in_again
from .task_calls import complete_task, delete_task, write_task

TASKS_PATH = "/v1/service/tasks"
TASK_PATH = "/v1/service/tasks/{id}"
COMPLETE_PATH = "/v1/service/tasks/{id}/complete"
SERVICE_PATHS = (TASKS_PATH, TASK_PATH, COMPLETE_PATH)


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
    days = validate.service_days(request.query)
    if request.person is None:
        return 200, {"tasks": []}
    user_id = request.person.id
    if days is None:
        tasks = request.services.tasks.list_open_before(user_id, _today(request.services, user_id))
    else:
        tasks = request.services.tasks.list_open_between(user_id, *days)
    titles = {}
    for task_list in request.services.lists.everything(user_id):
        titles[task_list.id] = task_list.title
    return 200, {"tasks": [_write_short(task, titles[task.list_id]) for task in tasks]}


def _today(services, user_id):
    """Returns the date where a person is."""
    time_zone = services.people.settings(user_id).time_zone
    return day_in_zone(services.tasks.now(), time_zone).strftime(DAY_FORMAT)


def _write_short(task, list_title):
    """Returns what another service needs to know about a task."""
    return {
        "id": task.id,
        "title": task.title,
        "list_title": list_title,
        "date": task.date,
        "time": task.time,
        "deadline": task.deadline,
    }


def post_task(request):
    """POST /v1/service/tasks"""
    if request.headers.get("Idempotency-Key") is None:
        raise bad_request("send an Idempotency-Key")
    fields = validate.new_service_task(request.read_json())
    default_list = request.services.lists.get_default(request.person.id)
    new_task = Task(id=str(uuid.uuid4()), list_id=default_list.id, **fields)
    task, _is_new = request.services.tasks.add(request.person.id, new_task)
    return 201, write_task(task)


ROUTES = [
    ("GET", TASKS_PATH, get_tasks),
    ("POST", TASKS_PATH, post_task),
    ("DELETE", TASK_PATH, delete_task),
    ("POST", COMPLETE_PATH, complete_task),
]
