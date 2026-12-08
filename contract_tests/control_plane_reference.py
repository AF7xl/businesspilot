"""Pure reference invariants for F2; not production endpoints or auth middleware."""
from datetime import datetime
from decimal import Decimal
import hashlib
import json
from pathlib import Path
from jsonschema import Draft202012Validator, FormatChecker

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = json.loads((ROOT / "contracts/v1/control-plane.schema.json").read_text())
Draft202012Validator.check_schema(SCHEMA)
VALIDATOR = Draft202012Validator(SCHEMA, format_checker=FormatChecker())
BOUND = ("business_id", "source_id", "upload_id", "dataset_id", "version_id",
         "job_id", "attempt", "source_sha256", "ruleset_version")

def require(ok, message):
    if not ok:
        raise ValueError(message)

def validate(message):
    VALIDATOR.validate(message)
    return message

def scope(message, trusted_business_id):
    require(message["business_id"] == trusted_business_id, "tenant mismatch")

def check_upload(intent, verified, trusted_business_id, quota_bytes, registered_upload_id):
    validate(intent)
    validate(verified)
    scope(intent, trusted_business_id)
    scope(verified, trusted_business_id)
    require(intent["operation"] == "upload_intent" and
            verified["operation"] == "upload_verified", "wrong operation")
    require(intent["source_id"] == verified["source_id"] and
            verified["upload_id"] == registered_upload_id and
            verified["intent_key"] == intent["idempotency_key"], "wrong upload session")
    require(verified["verified_bytes"] == intent["declared_bytes"] <= quota_bytes,
            "byte count or quota mismatch")
    require(verified["source_sha256"] == intent["client_sha256"], "hash mismatch")

def check_lease(lease, active, now):
    validate(lease)
    require(lease["operation"] == "lease" and active["state"] == "running",
            "job not active")
    require(all(lease[k] == active[k] for k in BOUND + ("mapping_sha256",)),
            "stale or mismatched lease")
    require(lease["lease_expires_at"] == active["lease_expires_at"] and
            now < datetime.fromisoformat(active["lease_expires_at"]),
            "expired lease")

def check_manifest(manifest, lease, active, now, stored_batches, expected_inventory):
    """expected_inventory maps trusted row IDs to (source record, column-ID set).
    stored_batches are previously schema-validated, immutable accepted bytes.
    Production uses streamed inventory checks and persistent unique row keys.
    """
    validate(manifest)
    check_lease(lease, active, now)
    require(manifest["operation"] == "manifest", "wrong operation")
    require(all(manifest[k] == lease[k] for k in BOUND + ("mapping_sha256",)),
            "manifest binding mismatch")
    entries = manifest["batches"]
    require(len(entries) == len(stored_batches), "missing or extra batch")
    require([e["batch_index"] for e in entries] == list(range(len(entries))),
            "noncontiguous batch indexes")
    ids, positions = set(), set()
    total_rows = total_issues = 0
    for e in entries:
        payload = stored_batches[e["batch_index"]]
        require(hashlib.sha256(payload).hexdigest() == e["sha256"], "batch hash mismatch")
        batch = json.loads(payload)
        require(all(batch[k] == lease[k] for k in BOUND), "batch binding mismatch")
        require(batch["batch_index"] == e["batch_index"], "batch index mismatch")
        require(len(batch["rows"]) == e["row_count"] and
                len(batch["issues"]) == e["issue_count"], "batch count mismatch")
        for row in batch["rows"]:
            require(row["row_id"] not in ids and row["source_record"] not in positions,
                    "duplicate cross-batch identity")
            require(expected_inventory.get(row["row_id"]) ==
                    (row["source_record"], frozenset(c["column_id"] for c in row["cells"])),
                    "row or columns outside source inventory")
            ids.add(row["row_id"])
            positions.add(row["source_record"])
        total_rows += e["row_count"]
        total_issues += e["issue_count"]
    require(ids == set(expected_inventory) and
            total_rows == manifest["row_count"] == len(expected_inventory) and
            total_issues == manifest["issue_count"], "manifest inventory or totals mismatch")
    return True

def check_version(message, current, trusted_business_id):
    validate(message)
    scope(message, trusted_business_id)
    require(all(message[k] == current[k] for k in
                ("business_id", "dataset_id", "version_id", "version_sha256",
                 "expected_revision")), "stale or wrong version")

def check_decision(message, current, trusted_business_id, issue):
    check_version(message, current, trusted_business_id)
    require(message["operation"] == "decision" and current["state"] == "needs_review",
            "not reviewable")
    require(issue["issue_id"] == message["issue_id"] and
            all(issue[k] == current[k] for k in ("business_id", "dataset_id", "version_id")),
            "wrong issue")
    require(message["action"] == "edit_value" or message["proposed_value"] is None,
            "unexpected edited value")
    if message["action"] in ("edit_value", "exclude_row"):
        require(bool(message["evidence_refs"]), "evidence required")
    # A decision alone never resolves a blocker: server must revalidate a child version.

def check_approval(message, current, trusted_business_id):
    check_version(message, current, trusted_business_id)
    require(message["operation"] == "approval" and current["state"] == "ready_for_approval",
            "not ready")
    require(current["blocking_issues"] == 0 and current["validation_passed"] is True,
            "validation incomplete")
    require(all(message[k] == current[k] for k in
                ("decision_set_sha256", "validation_sha256")), "validation changed")

def check_posting(message, current, trusted_business_id, approval, reconciliation):
    check_version(message, current, trusted_business_id)
    require(message["operation"] == "posting" and current["state"] == "approved",
            "not approved")
    require(message["approval_id"] == approval["approval_id"] and
            all(approval[k] == current[k] for k in
                ("business_id", "dataset_id", "version_id", "version_sha256")),
            "approval mismatch")
    require(all(message[k] == reconciliation[k] for k in
                ("posting_plan_sha256", "reconciliation_sha256")) and
            all(reconciliation[k] == current[k] for k in
                ("business_id", "dataset_id", "version_id", "version_sha256")) and
            reconciliation["passed"] is True, "unreconciled")
    # This sample checks net/tax/gross arithmetic only; production also reconciles
    # source row mapping, exclusions, payments, currencies and accounting basis.
    for total in reconciliation["totals"]:
        require(Decimal(total["net"]) + Decimal(total["tax"]) == Decimal(total["gross"]),
                "amount conservation failed")

def replay_disposition(existing, message):
    """Reference result for already-posted version; DB uniqueness/locks must enforce this."""
    require(all(existing[k] == message[k] for k in
                ("business_id", "dataset_id", "version_id")), "wrong prior posting")
    require(all(existing[k] == message[k] for k in
                ("version_sha256", "approval_id", "posting_plan_sha256",
                 "reconciliation_sha256")), "conflicting replay")
    return "return_existing"

def check_metric(message, trusted_business_id):
    validate(message)
    scope(message, trusted_business_id)
    require(message["operation"] == "metric_result", "wrong operation")
    require(message["included_rows"] + message["excluded_rows"] == message["source_rows"],
            "coverage mismatch")
    status = message["status"]
    if status == "blocked":
        require(message["amount"] is None and bool(message["reasons"]), "blocked value leaked")
    else:
        require(message["amount"] is not None and message["included_rows"] > 0,
                "no supported value")
        require(message["metric"] == "row_count" or message["currency"] is not None,
                "currency required")
        if status == "partial":
            require(message["excluded_rows"] > 0 and bool(message["reasons"]),
                    "partial coverage unexplained")
        else:
            require(message["excluded_rows"] == 0, "eligible result excludes rows")
        if message["metric"] == "monthly_expense":
            require(message["reporting_period"] is not None, "period required")
    period = message["reporting_period"]
    if period:
        require(period["start"] <= period["end"], "invalid period ordering")

def qualified_status(metric, trusted):
    """Illustrative conservative metric eligibility policy, NOT a computation.
    trusted fields represent server-verified evidence for this metric's scope.
    """
    if trusted["state"] != "approved" or not trusted["coverage_verified"]:
        return "blocked"
    kind = trusted["dataset_kind"]
    if metric in ("expense_total", "monthly_expense"):
        if kind != "expenses":
            return "blocked"
    elif metric == "sales_total":
        if kind != "sales":
            return "blocked"
    elif metric == "gross_profit":
        if kind != "sales" or not trusted["cost_basis_verified"]:
            return "blocked"
    elif metric == "quotation_total":
        if kind != "quotations":
            return "blocked"
    elif metric != "row_count":
        return "blocked"
    if metric != "row_count":
        if not (trusted["currency_verified"] and trusted["amount_basis_verified"]):
            return "blocked"
    if metric in ("expense_total", "monthly_expense", "sales_total", "gross_profit"):
        if not trusted["reconciled_posting"]:
            return "blocked"
    if metric == "monthly_expense" and not trusted["period_verified"]:
        return "blocked"
    if trusted["included_rows"] == 0:
        return "blocked"
    return "partial" if trusted["excluded_rows"] > 0 else "eligible"

def check_qualified_metric(message, trusted_business_id, trusted):
    check_metric(message, trusted_business_id)
    require(all(message[k] == trusted[k] for k in
                ("business_id", "dataset_id", "version_id")), "metric version mismatch")
    status = qualified_status(message["metric"], trusted)
    require(message["status"] == status, "unsupported metric eligibility")
    require(message["source_rows"] == trusted["source_rows"], "source coverage mismatch")
    if status == "blocked":
        require(message["included_rows"] == 0, "blocked metric contains included rows")
    else:
        require(all(message[k] == trusted[k] for k in
                    ("included_rows", "excluded_rows")), "eligible coverage mismatch")
