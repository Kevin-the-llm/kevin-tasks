"""Tests for the logs that the app sends when something went wrong."""

import datetime
import tempfile
import unittest

from kevintasks.store.debug_reports import DebugReportStore, clean_line
from tests.test_api import ApiTestCase

NOW = datetime.datetime(2026, 12, 25, 11, tzinfo=datetime.UTC)
PATH = "/v1/debug-reports"
REPORT = {
    "reason": "crash",
    "app_version": "1.0.0",
    "platform": "android 15",
    "note": "It closed when I opened a task.",
    "lines": ["started version=1.0.0", "  #0 build (package:kevintasksendar/ui/task_details.dart:171:7)"],
}


class DebugReportStoreTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.now = NOW
        self.store = DebugReportStore(folder.name, reports_kept=3, clock=lambda: self.now)

    def add(self, user_id="alex", **changes):
        self.now += datetime.timedelta(milliseconds=1)
        return self.store.add(user_id, {**REPORT, **changes})

    def test_keeps_only_the_newest(self):
        for number in range(5):
            self.add(note=str(number))
        self.assertEqual([report["note"] for report in self.store.newest("alex")], ["4", "3", "2"])

    def test_each_person_sees_their_own(self):
        self.add("alex", note="mine")
        self.add("sam", note="other")
        self.assertEqual([report["note"] for report in self.store.newest("alex")], ["mine"])

    def test_lines_are_cleaned_again(self):
        self.assertEqual(
            clean_line("sent by dana@example.com with Bearer abc.def"), "sent by [email] with Bearer [token]")


class DebugReportApiTest(ApiTestCase):
    def test_keeps_a_report(self):
        report = self.call_ok("POST", PATH, REPORT, schema="DebugReport")
        listed = self.call_ok("GET", PATH, schema="DebugReportList")
        self.assertEqual(listed["reports"], [report])

    def test_refuses_wrong_reports(self):
        for changes in (
                {"lines": []}, {"lines": "text"}, {"lines": [1]}, {"lines": ["x" * 501]},
                {"lines": ["x"] * 1001}, {"reason": "because"}, {"note": "x" * 1001}, {"note": None}):
            with self.subTest(changes=str(changes)[:60]):
                self.assert_refused(400, "POST", PATH, {**REPORT, **changes})
        self.assertEqual(self.call_ok("GET", PATH, schema="DebugReportList")["reports"], [])


if __name__ == "__main__":
    unittest.main()
