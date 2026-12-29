"""Checks that shared/api holds together.

The app's tests parse the same example files, so both sides agree on the JSON.
"""

import functools
import json
import unittest
from pathlib import Path

import yaml
from openapi_schema_validator import OAS30Validator, oas30_format_checker
from openapi_spec_validator import validate

API_FOLDER = Path(__file__).resolve().parents[2] / "shared" / "api"
HTTP_METHODS = {"get", "post", "put", "patch", "delete"}
WRITING_METHODS = HTTP_METHODS - {"get"}
IDEMPOTENCY_KEY = {"$ref": "#/components/parameters/IdempotencyKey"}
PATHS_WITHOUT_LOGIN = {"/v1/health"}

# Kevin's other services make these calls, with a secret.
SERVICE_PATHS = "/v1/service/"

CALLS_WITHOUT_KEY = {
    # Its answer has a token that must not be kept.
    ("/v1/google/access", "post"),
    # A second copy of a report does no harm.
    ("/v1/debug-reports", "post"),
    # The first changes nothing, and the second adds each task once.
    ("/v1/google/lists", "post"),
    ("/v1/google/import", "post"),
    # They change nothing, and the first answers with a token that must not be kept.
    ("/v1/habitica/login", "post"),
    ("/v1/habitica/check", "post"),
    # The second connects the same account again.
    ("/v1/habitica", "put"),
    # Habits are only at Habitica, and home keeps nothing of them.
    ("/v1/habitica/habits", "post"),
    ("/v1/habitica/habits/{id}", "patch"),
    ("/v1/habitica/habits/{id}", "delete"),
    ("/v1/habitica/habits/{id}/score", "post"),
}


@functools.cache
def load_spec():
    """Reads the API file."""
    return yaml.safe_load((API_FOLDER / "openapi.yaml").read_text())


def list_operations(spec):
    """Returns (path, method, operation) for every call in the API file."""
    operations = []
    for path, path_item in spec["paths"].items():
        for method, operation in path_item.items():
            if method in HTTP_METHODS:
                operations.append((path, method, operation))
    return operations


class ApiFileTest(unittest.TestCase):
    def setUp(self):
        self.spec = load_spec()

    def test_the_api_file_is_valid_openapi(self):
        validate(self.spec)

    def test_every_example_matches_the_schema_it_is_named_after(self):
        example_files = sorted((API_FOLDER / "examples").glob("*.json"))
        self.assertTrue(example_files)
        for example_file in example_files:
            with self.subTest(example=example_file.name):
                self.assertIn(example_file.stem, self.spec["components"]["schemas"])
                schema = {
                    "$ref": f"#/components/schemas/{example_file.stem}",
                    "components": self.spec["components"],
                }
                validator = OAS30Validator(schema, format_checker=oas30_format_checker)
                validator.validate(json.loads(example_file.read_text()))

    def test_every_answer_has_an_example(self):
        for path, method, operation in list_operations(self.spec):
            for status, response in operation["responses"].items():
                schema = response.get("content", {}).get("application/json", {}).get("schema", {})
                if "$ref" not in schema:
                    continue
                with self.subTest(path=path, method=method, status=status):
                    schema_name = schema["$ref"].rsplit("/", 1)[-1]
                    self.assertTrue((API_FOLDER / "examples" / f"{schema_name}.json").exists())

    def test_every_other_call_needs_a_login(self):
        for path, method, operation in list_operations(self.spec):
            with self.subTest(path=path, method=method):
                if path in PATHS_WITHOUT_LOGIN:
                    self.assertEqual(operation["security"], [])
                    continue
                if path.startswith(SERVICE_PATHS):
                    self.assertEqual(operation["security"], [{"kevinService": []}])
                    self.assertIn("401", operation["responses"])
                    continue
                self.assertNotIn("security", operation, "uses the global login")
                self.assertIn("401", operation["responses"])
                self.assertIn("503", operation["responses"])

    def test_every_write_can_be_sent_again(self):
        for path, method, operation in list_operations(self.spec):
            if method in WRITING_METHODS and (path, method) not in CALLS_WITHOUT_KEY:
                with self.subTest(path=path, method=method):
                    self.assertIn(IDEMPOTENCY_KEY, operation.get("parameters", []))


if __name__ == "__main__":
    unittest.main()
