"""Tests for the settings that turn on the import from Google."""

import unittest

from kevintasks.main import make_google_access


class GoogleSettingsTest(unittest.TestCase):
    def test_the_import_needs_the_id_and_the_secret(self):
        settings = {"KEVINTASKS_GOOGLE_CLIENT_ID": "client", "KEVINTASKS_GOOGLE_CLIENT_SECRET": "secret"}
        self.assertEqual(make_google_access(settings).client_id, "client")
        for missing in settings:
            with self.subTest(missing=missing):
                self.assertIsNone(make_google_access({**settings, missing: ""}))


if __name__ == "__main__":
    unittest.main()
