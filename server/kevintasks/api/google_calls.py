"""The calls that bring in tasks from Google."""

import dataclasses
import re
import time

from ..google import GoogleDown, GoogleRefused, GoogleSetupWrong
from ..google.tasks import read_list_title, read_tasks
from ..times import day_in_zone
from . import validate
from .errors import bad_request, google_down, google_setup_wrong, google_sign_in

# What a header can carry. Google's codes are like that too.
GOOGLE_KEY = re.compile(r"[\x21-\x7e]{1,4096}")


def google_key(name, value):
    """The field must be a code or a token of Google."""
    if not isinstance(value, str) or not GOOGLE_KEY.fullmatch(value):
        raise bad_request(f"{name} is not from Google")
    return value


CODE_CHECKS = {"code": google_key}
ACCESS_CHECKS = {"access_token": google_key}
IMPORT_CHECKS = {"access_token": google_key, "google_list_id": validate.filled_text_up_to(1000)}


def post_google_access(request):
    """POST /v1/google/access"""
    fields = validate.checked_fields(request.read_json(), CODE_CHECKS, required=("code",))
    google_access = request.services.google_access
    if google_access is None:
        raise bad_request("This server is not set up for an import from Google.")
    return 200, {"access_token": _ask_google(google_access.get_access_token, fields["code"])}


def post_google_lists(request):
    """POST /v1/google/lists"""
    fields = validate.checked_fields(request.read_json(), ACCESS_CHECKS, required=ACCESS_CHECKS)
    google_lists = _ask_google(request.services.google.list_lists, fields["access_token"])
    lists = []
    for google_list in google_lists:
        lists.append({"google_id": google_list["id"], "title": read_list_title(google_list)})
    return 200, {"lists": lists}


def post_google_import(request):
    """POST /v1/google/import"""
    fields = validate.checked_fields(request.read_json(), IMPORT_CHECKS, required=IMPORT_CHECKS)
    google = request.services.google
    place = (fields["access_token"], fields["google_list_id"])
    google_list = _ask_google(google.get_list, *place)
    # Everything is read before anything is written, so a break leaves no half list.
    found_tasks = read_tasks(_ask_google(google.list_tasks, *place), int(time.time()))
    user_id = request.person.id
    time_zone = request.services.people.settings(user_id).time_zone
    today = day_in_zone(request.services.tasks.now(), time_zone)
    report = request.services.google_importer.add_list(
        user_id, fields["google_list_id"], read_list_title(google_list), found_tasks, today)
    return 200, dataclasses.asdict(report)


def _ask_google(ask, *arguments):
    """Calls the client, and turns its problems into answers for the app."""
    try:
        return ask(*arguments)
    except GoogleRefused:
        raise google_sign_in() from None
    except GoogleDown:
        raise google_down() from None
    except GoogleSetupWrong:
        raise google_setup_wrong() from None


ROUTES = [
    ("POST", "/v1/google/access", post_google_access),
    ("POST", "/v1/google/lists", post_google_lists),
    ("POST", "/v1/google/import", post_google_import),
]
