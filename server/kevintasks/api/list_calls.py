"""The calls about lists."""

import dataclasses

from . import validate


def post_list(request):
    """POST /v1/lists"""
    fields = validate.new_list(request.read_json())
    task_list, is_new = request.services.lists.add(request.person.id, fields["id"], fields["title"])
    return 201 if is_new else 200, dataclasses.asdict(task_list)


def patch_list(request):
    """PATCH /v1/lists/{id}"""
    fields = validate.list_change(request.read_json())
    task_list = request.services.lists.change(request.person.id, request.path_values["id"], fields)
    return 200, dataclasses.asdict(task_list)


def move_list(request):
    """POST /v1/lists/{id}/move"""
    previous_id = validate.list_move(request.read_json())
    task_list = request.services.lists.move(request.person.id, request.path_values["id"], previous_id)
    return 200, dataclasses.asdict(task_list)


def delete_list(request):
    """DELETE /v1/lists/{id}"""
    request.services.lists.delete(request.person.id, request.path_values["id"])
    return 200, {}


ROUTES = [
    ("POST", "/v1/lists", post_list),
    ("PATCH", "/v1/lists/{id}", patch_list),
    ("POST", "/v1/lists/{id}/move", move_list),
    ("DELETE", "/v1/lists/{id}", delete_list),
]
