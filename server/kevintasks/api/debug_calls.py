"""The calls for the logs that the app sends when something went wrong."""

from ..logjson import log
from . import validate


def post_debug_report(request):
    """POST /v1/debug-reports"""
    new_report = validate.new_debug_report(request.read_json())
    services = request.services
    report = services.debug_reports.add(request.person.id, new_report)
    services.metrics.increase("kevintasks_debug_reports_total", reason=report["reason"])
    log("debug_report_kept", report=report["id"], lines=len(report["lines"]))
    return 201, report


def get_debug_reports(request):
    """GET /v1/debug-reports"""
    return 200, {"reports": request.services.debug_reports.newest(request.person.id)}


ROUTES = [
    ("POST", "/v1/debug-reports", post_debug_report),
    ("GET", "/v1/debug-reports", get_debug_reports),
]
