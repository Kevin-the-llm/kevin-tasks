"""The calls about tasks."""

import dataclasses

from ..models import Task
from ..store.problems import NotRepeating
from ..times import format_seconds
from . import validate
from .errors import bad_request

# What only the store needs to know.
HIDDEN_FIELDS = ("deleted_at", "repeat_start", "series_id", "series_next_date")


def write_task(task):
    """Returns a task as the API has it."""
    body = dataclasses.asdict(task)
    for name in HIDDEN_FIELDS:
        del body[name]
    body["links"] = list(task.links)
    body["tags"] = list(task.tags)
    body["starred_at"] = format_seconds(task.starred_at)
    body["completed_at"] = format_seconds(task.completed_at)
    return body


def write_tasks(tasks):
    """Returns the answer of the calls that can change several tasks."""
    return {"tasks": [write_task(task) for task in tasks]}


def post_task(request):
    """POST /v1/tasks"""
    fields = validate.new_task(request.read_json())
    if fields.pop("is_starred", False):
        fields["starred_at"] = request.services.tasks.now()
    task, is_new = request.services.tasks.add(request.person.id, Task(**fields))
    return 201 if is_new else 200, write_task(task)


def patch_task(request):
    """PATCH /v1/tasks/{id}"""
    fields = validate.task_change(request.read_json())
    task = request.services.tasks.change(request.person.id, request.path_values["id"], fields)
    return 200, write_task(task)


def delete_task(request):
    """DELETE /v1/tasks/{id}"""
    request.services.tasks.delete(request.person.id, request.path_values["id"])
    return 200, {}


def move_task(request):
    """POST /v1/tasks/{id}/move"""
    place = validate.task_move(request.read_json())
    task = request.services.task_mover.move(request.person.id, request.path_values["id"], **place)
    return 200, write_task(task)


def complete_task(request):
    """POST /v1/tasks/{id}/complete"""
    date, finished_at = validate.finish(request.read_json())
    tasks = request.services.task_finisher.complete(
        request.person.id, request.path_values["id"], date, finished_at)
    return 200, write_tasks(tasks)


def skip_task(request):
    """POST /v1/tasks/{id}/skip"""
    date = validate.on_date(request.read_json())
    try:
        tasks = request.services.task_finisher.skip(request.person.id, request.path_values["id"], date)
    except NotRepeating:
        raise bad_request("this task does not repeat") from None
    return 200, write_tasks(tasks)


def reopen_task(request):
    """POST /v1/tasks/{id}/reopen"""
    tasks = request.services.task_finisher.reopen(request.person.id, request.path_values["id"])
    return 200, write_tasks(tasks)


def restore_task(request):
    """POST /v1/tasks/{id}/restore"""
    tasks = request.services.tasks.restore(request.person.id, request.path_values["id"])
    return 200, write_tasks(tasks)


def get_completed(request):
    """GET /v1/completed?list_id=&before="""
    list_id, before = validate.completed_query(request.query)
    tasks, next_before = request.services.tasks.list_completed(request.person.id, list_id, before)
    return 200, {**write_tasks(tasks), "next_before": _write_page_start(next_before)}


def _write_page_start(page_start):
    """Returns what the app sends to get the next page. validate.py reads it."""
    if page_start is None:
        return None
    completed_at, task_id = page_start
    return f"{completed_at}.{task_id}"


def clear_completed(request):
    """POST /v1/lists/{id}/clear-completed"""
    count = request.services.tasks.clear_completed(request.person.id, request.path_values["id"])
    return 200, {"deleted_count": count}


ROUTES = [
    ("POST", "/v1/tasks", post_task),
    ("PATCH", "/v1/tasks/{id}", patch_task),
    ("DELETE", "/v1/tasks/{id}", delete_task),
    ("POST", "/v1/tasks/{id}/move", move_task),
    ("POST", "/v1/tasks/{id}/complete", complete_task),
    ("POST", "/v1/tasks/{id}/skip", skip_task),
    ("POST", "/v1/tasks/{id}/reopen", reopen_task),
    ("POST", "/v1/tasks/{id}/restore", restore_task),
    ("GET", "/v1/completed", get_completed),
    ("POST", "/v1/lists/{id}/clear-completed", clear_completed),
]
