"""Contract tests. The Godot runner checks the same cases."""

import copy
import tempfile
import unittest
from pathlib import Path

from synthmind import contract
from synthmind.schema_validator import SchemaError, validate

FIXTURES = contract.SHARED_DIR / "fixtures"


def build_case(case):
    """Take a valid document and apply the case's edits."""
    kind = case["schema"]
    path = contract.SPEC_PATH if kind == "mind_spec" else FIXTURES / f"{kind}.valid.json"
    document = contract.read_json(path)
    for edit in case["set"]:
        _parent(document, edit["path"])[edit["path"][-1]] = copy.deepcopy(edit["value"])
    for path in case["remove"]:
        del _parent(document, path)[path[-1]]
    return document


def _parent(document, path):
    for key in path[:-1]:
        document = document[key]
    return document


class ContractTests(unittest.TestCase):
    def test_shared_cases(self):
        cases = contract.read_json(FIXTURES / "cases.json")
        self.assertTrue(cases)
        for case in cases:
            with self.subTest(case["name"]):
                self.assertEqual(contract.check(case["schema"], build_case(case)), case["errors"])
        print(f"CASES_CHECKED {len(cases)}")

    def test_spec_loads(self):
        spec = contract.load_spec()
        self.assertEqual([layer["id"] for layer in spec["layers"]],
                         ["pixels", "edges", "shapes", "objects", "concepts"])
        print(f"SPEC_FINGERPRINT {contract.fingerprint()}")

    def test_unsupported_keyword_is_rejected(self):
        with self.assertRaises(SchemaError):
            validate(1, {"multipleOf": 2})

    def test_non_finite_numbers_are_rejected(self):
        for value in (float("nan"), float("inf")):
            self.assertEqual(validate(value, {"type": "number", "minimum": 0}), ["type $"])

    def test_unresolved_ref_is_rejected(self):
        with self.assertRaises(SchemaError):
            validate(1, {"$ref": "#/$defs/nope"})

    def test_malformed_and_missing_files(self):
        with tempfile.TemporaryDirectory() as folder:
            bad = Path(folder) / "bad.json"
            bad.write_text("{ not json", encoding="utf-8")
            for path in (bad, Path(folder) / "missing.json"):
                with self.assertRaises(contract.ContractError):
                    contract.load("mind_spec", path)
