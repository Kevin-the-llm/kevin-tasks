"""The API's calls. Each function answers one, and ROUTES says which.

A call function takes the request and returns (status, JSON body).
"""

import dataclasses

from ..times import known_time_zones
from . import (
    debug_calls,
    google_calls,
    habit_calls,
    habitica_calls,
    list_calls,
    service_calls,
    sync_calls,
    task_calls,
    validate,
)
from .connection import describe_connection


def get_health(_request):
    """GET /v1/health"""
    return 200, {"ok": True}


def get_me(request):
    """GET /v1/me"""
    return 200, {
        "user": dataclasses.asdict(request.person),
        "google_client_id": _google_client_id(request),
    }


def _google_client_id(request):
    """Returns the ID that the phone needs for an import from Google, or None."""
    google_access = request.services.google_access
    return None if google_access is None else google_access.client_id


def get_connection(request):
    """GET /v1/connection"""
    connection = describe_connection(
        request.headers.get("X-SSL-Curve", ""),
        request.headers.get("X-Real-IP", ""),
        request.services.vpn_networks)
    return 200, connection


def get_settings(request):
    """GET /v1/settings"""
    settings = request.services.people.settings(request.person.id)
    return 200, dataclasses.asdict(settings)


def put_settings(request):
    """PUT /v1/settings"""
    changes = validate.settings_change(request.read_json())
    settings = request.services.people.change_settings(request.person.id, changes)
    return 200, dataclasses.asdict(settings)


def get_zones(_request):
    """GET /v1/zones"""
    return 200, {"zones": sorted(known_time_zones())}


HEALTH_PATH = "/v1/health"
PATHS_WITHOUT_LOGIN = (HEALTH_PATH,)

# (method, path template, call function)
ROUTES = [
    ("GET", HEALTH_PATH, get_health),
    ("GET", "/v1/me", get_me),
    ("GET", "/v1/connection", get_connection),
    ("GET", "/v1/settings", get_settings),
    ("PUT", "/v1/settings", put_settings),
    ("GET", "/v1/zones", get_zones),
    *debug_calls.ROUTES,
    *list_calls.ROUTES,
    *task_calls.ROUTES,
    *sync_calls.ROUTES,
    *google_calls.ROUTES,
    *habitica_calls.ROUTES,
    *habit_calls.ROUTES,
    *service_calls.ROUTES,
]
