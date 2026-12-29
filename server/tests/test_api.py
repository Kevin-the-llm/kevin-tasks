"""The calls that have nothing to do with lists or tasks, over HTTP."""

import contextlib
import io
import unittest

from openapi_schema_validator import OAS30Validator, oas30_format_checker

from tests.service_for_tests import ALEX, ServiceForTests, wait_until
from tests.test_contracts import load_spec


class ApiTestCase(unittest.TestCase):
    """Starts a service, and keeps its log lines out of the test output."""

    def setUp(self):
        self.log_output = io.StringIO()
        capture = contextlib.redirect_stdout(self.log_output)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)
        self.service = ServiceForTests(self)

    def assert_matches_schema(self, body, schema_name):
        """Checks an answer against the API file."""
        spec = load_spec()
        schema = {
            "$ref": f"#/components/schemas/{schema_name}",
            "components": spec["components"],
        }
        OAS30Validator(schema, format_checker=oas30_format_checker).validate(body)

    def call_ok(self, method, path, body=None, schema=None, token="alex"):
        """Makes a call that must succeed, and returns its answer."""
        status, answer = self.service.call(method, path, body, token=token)
        self.assertIn(status, (200, 201), answer)
        if schema:
            self.assert_matches_schema(answer, schema)
        return answer

    def assert_refused(self, status, method, path, body=None, token="alex", code=None):
        """Makes a call that must fail in this way, and returns its answer."""
        actual_status, answer = self.service.call(method, path, body, token=token)
        self.assertEqual((actual_status, answer.get("code")), (status, code), answer)
        self.assert_matches_schema(answer, "Error")
        return answer


class LoginTest(ApiTestCase):
    def test_health_needs_no_login(self):
        self.assertEqual(self.service.call("GET", "/v1/health", token=None), (200, {"ok": True}))

    def test_a_call_without_a_known_login_is_refused(self):
        for token in (None, "nobody"):
            with self.subTest(token=token):
                status, body = self.service.call("GET", "/v1/me", token=token)
                self.assertEqual((status, body), (401, {"error": "sign in again"}))

    def test_a_login_that_cannot_be_checked_is_not_a_sign_out(self):
        self.service.auth.is_down = True
        status, body = self.service.call("GET", "/v1/me")
        self.assertEqual(status, 503)
        self.assertEqual(body["code"], "login_check_down")


class MeTest(ApiTestCase):
    def test_the_app_learns_who_is_signed_in(self):
        body = self.call_ok("GET", "/v1/me", schema="Me")
        self.assertEqual(body, {"user": {"id": ALEX.id, "name": "Alex"}, "google_client_id": None})


class ConnectionTest(ApiTestCase):
    def test_a_post_quantum_connection_over_the_vpn(self):
        headers = {"X-SSL-Curve": "X25519MLKEM768", "X-Real-IP": "10.13.13.4"}
        status, body = self.service.call("GET", "/v1/connection", headers=headers)
        self.assertEqual(status, 200)
        self.assertEqual(body, {"tls_group": "X25519MLKEM768", "post_quantum": True, "via": "vpn"})

    def test_a_connection_the_ingress_says_nothing_about(self):
        _status, body = self.service.call("GET", "/v1/connection")
        self.assertEqual(body, {"tls_group": "unknown", "post_quantum": False, "via": "home"})
        self.assert_matches_schema(body, "Connection")


class SettingsTest(ApiTestCase):
    def test_new_people_get_the_defaults(self):
        body = self.call_ok("GET", "/v1/settings", schema="Settings")
        self.assertEqual(body, {
            "time_zone": "Europe/Paris", "day_reminder_time": "09:00", "reminds_without_time": True})

    def test_a_change_keeps_the_other_settings(self):
        self.call_ok("PUT", "/v1/settings", {"day_reminder_time": "07:30"})
        body = self.call_ok("PUT", "/v1/settings", {"reminds_without_time": False}, schema="Settings")
        self.assertEqual((body["day_reminder_time"], body["reminds_without_time"]), ("07:30", False))
        self.assertEqual(self.call_ok("GET", "/v1/settings"), body)

    def test_settings_belong_to_one_person(self):
        self.call_ok("PUT", "/v1/settings", {"day_reminder_time": "07:30"})
        body = self.call_ok("GET", "/v1/settings", token="sam")
        self.assertEqual(body["day_reminder_time"], "09:00")

    def test_wrong_values_are_refused(self):
        wrong_changes = [
            {"time_zone": "Mars/Olympus"},
            {"time_zone": None},
            {"day_reminder_time": "9:00"},
            {"day_reminder_time": "24:00"},
            {"day_reminder_time": 9},
            {"reminds_without_time": "yes"},
            {"reminds_without_time": 1},
            ["time_zone"],
        ]
        for change in wrong_changes:
            with self.subTest(change=change):
                self.assert_refused(400, "PUT", "/v1/settings", change)

    def test_an_unknown_setting_is_ignored(self):
        status, body = self.service.call("PUT", "/v1/settings", {"from_a_newer_app": 1})
        self.assertEqual(status, 200)
        self.assertNotIn("from_a_newer_app", body)


class ZonesTest(ApiTestCase):
    def test_the_zones_that_a_setting_can_have(self):
        zones = self.call_ok("GET", "/v1/zones", schema="ZoneList")["zones"]
        self.assertIn("Europe/Paris", zones)
        self.assertEqual(zones, sorted(zones))


class PlumbingTest(ApiTestCase):
    def test_a_write_that_comes_again_is_done_once(self):
        headers = {"Idempotency-Key": "k1"}
        first = self.service.call("PUT", "/v1/settings", {"day_reminder_time": "07:30"}, headers=headers)
        self.call_ok("PUT", "/v1/settings", {"day_reminder_time": "08:00"})
        again = self.service.call("PUT", "/v1/settings", {"day_reminder_time": "07:30"}, headers=headers)
        self.assertEqual(again, first)
        self.assertEqual(self.call_ok("GET", "/v1/settings")["day_reminder_time"], "08:00")

    def test_a_path_the_api_does_not_have(self):
        self.assertEqual(self.service.call("GET", "/v1/nothing")[0], 404)

    def test_a_method_the_path_does_not_have(self):
        self.assertEqual(self.service.call("DELETE", "/v1/settings")[0], 405)

    def test_a_body_that_is_not_json(self):
        headers = {"Content-Type": "text/plain"}
        self.assertEqual(self.service.call("PUT", "/v1/settings", {}, headers=headers)[0], 400)

    def test_log_lines_hold_no_name_or_address(self):
        self.service.call("GET", "/v1/me")
        wait_until(lambda: self.log_output.getvalue())
        self.assertIn("/v1/me", self.log_output.getvalue())
        self.assertNotIn("alex", self.log_output.getvalue().lower())

    def test_requests_are_counted_by_route(self):
        self.service.call("GET", "/v1/me")
        count = 'kevintasks_http_requests_total{route="/v1/me",code="200"}'
        wait_until(lambda: count in self.service.services.metrics.text())
        self.assertIn(count, self.service.services.metrics.text())


if __name__ == "__main__":
    unittest.main()
