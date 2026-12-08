"""Reference contract tests. Not worker code or an authorization boundary."""
import copy
import json
import unittest
from pathlib import Path
from jsonschema import Draft202012Validator, FormatChecker

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = json.loads((ROOT / "contracts/v1/assessment-batch.schema.json").read_text())
FIXTURE = json.loads((ROOT / "contracts/v1/fixtures/assessment-batch.json").read_text())
Draft202012Validator.check_schema(SCHEMA)
VALIDATOR = Draft202012Validator(SCHEMA, format_checker=FormatChecker())

def validate(batch):
    VALIDATOR.validate(batch)
    rows = {}
    positions = set()
    for row in batch["rows"]:
        rid = row["row_id"]
        position = row["source_record"]
        columns = [c["column_id"] for c in row["cells"]]
        if rid in rows or position in positions or len(set(columns)) != len(columns):
            raise ValueError("Duplicate row identity, source record or column")
        rows[rid] = set(columns)
        positions.add(position)
    for issue in batch["issues"]:
        rid = issue.get("row_id")
        if rid is not None and rid not in rows:
            raise ValueError("Issue points outside batch")
        if "column_id" in issue and issue["column_id"] not in rows[rid]:
            raise ValueError("Issue points outside row")
    return batch

class ContractTests(unittest.TestCase):
    def check_invalid(self, edit):
        batch = copy.deepcopy(FIXTURE)
        edit(batch)
        with self.assertRaises((ValueError, __import__("jsonschema").ValidationError)):
            validate(batch)

    def test_valid_unapproved_assessment(self):
        self.assertEqual(validate(copy.deepcopy(FIXTURE)), FIXTURE)
        self.assertIsNone(FIXTURE["rows"][0]["cells"][0]["proposed"])

    def test_reject_numeric_float(self):
        self.check_invalid(lambda b: b["rows"][0]["cells"][2].update(proposed=105.0))

    def test_reject_invalid_date(self):
        self.check_invalid(lambda b: b["rows"][0]["cells"][0].update(proposed="2026-02-30"))

    def test_reject_posting_authority(self):
        self.check_invalid(lambda b: b.update(approved=True))

    def test_reject_unbound_issue(self):
        self.check_invalid(lambda b: b["issues"][0].update(row_id=b["business_id"]))

    def test_reject_unbound_column(self):
        self.check_invalid(lambda b: b["issues"][0].update(column_id="not-present"))

    def test_reject_duplicate_rows(self):
        self.check_invalid(lambda b: b["rows"].append(copy.deepcopy(b["rows"][0])))

    def test_reject_duplicate_columns(self):
        self.check_invalid(lambda b: b["rows"][0]["cells"].append(copy.deepcopy(b["rows"][0]["cells"][0])))

    def test_reject_missing_identity(self):
        self.check_invalid(lambda b: b.pop("business_id"))

    def test_reject_invalid_hash(self):
        self.check_invalid(lambda b: b.update(source_sha256="not-a-hash"))

    def test_reject_bad_currency_shape(self):
        self.check_invalid(lambda b: b["rows"][0]["cells"][3].update(proposed="aed"))

    def test_reject_stale_contract_format(self):
        self.check_invalid(lambda b: b.update(contract_version="0.9"))

    def test_reject_unbounded_batch(self):
        self.check_invalid(lambda b: b.update(rows=b["rows"]*1001))

if __name__ == "__main__":
    unittest.main()
