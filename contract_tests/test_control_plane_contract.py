import copy
import hashlib
import json
import unittest
from datetime import datetime, timezone
from pathlib import Path
from jsonschema import ValidationError
from control_plane_reference import (validate, check_upload, check_lease,
    check_manifest, check_decision, check_approval, check_posting,
    replay_disposition, check_metric, check_qualified_metric)

ROOT = Path(__file__).resolve().parents[1]
BATCH = json.loads((ROOT / "contracts/v1/fixtures/assessment-batch.json").read_text())
B = BATCH["business_id"]
OTHER = "88888888-8888-4888-8888-888888888888"
ID = "99999999-9999-4999-8999-999999999999"
H = "b"*64
NOW = datetime(2026, 12, 8, 9, tzinfo=timezone.utc)
INVENTORY = {row['row_id']: (row['source_record'], frozenset(c['column_id'] for c in row['cells']))
             for row in BATCH['rows']}
def msg(op, **kwargs):
    return dict(contract_version="1.0", operation=op, business_id=B, **kwargs)

def make_lease():
    return msg("lease", **{k:BATCH[k] for k in
        ("source_id","upload_id","dataset_id","version_id","job_id","attempt",
         "source_sha256","ruleset_version")}, mapping_sha256=H,
        lease_expires_at="2026-12-08T09:10:00+00:00")

def make_manifest(lease, batches):
    entries = [dict(batch_index=i,sha256=hashlib.sha256(p).hexdigest(),
        row_count=len(json.loads(p)["rows"]),issue_count=len(json.loads(p)["issues"]))
        for i,p in sorted(batches.items())]
    return dict(lease, operation="manifest", batches=entries,
        row_count=sum(x["row_count"] for x in entries),
        issue_count=sum(x["issue_count"] for x in entries))

def version():
    return dict(dataset_id=BATCH["dataset_id"],version_id=BATCH["version_id"],
        version_sha256=H,expected_revision=2)

class ControlPlaneTests(unittest.TestCase):
    def test_upload_binding_and_quota(self):
        i=msg("upload_intent",source_id=BATCH["source_id"],file_name="example.csv",
            media_type="text/csv",declared_bytes=100,client_sha256=H,idempotency_key=ID)
        v=msg("upload_verified",source_id=BATCH["source_id"],upload_id=BATCH["upload_id"],
            verified_bytes=100,source_sha256=H,object_revision="object-1",scan_status="passed",intent_key=ID)
        check_upload(i,v,B,100,BATCH['upload_id'])
        for changed in (dict(v,business_id=OTHER),dict(v,source_sha256="c"*64),
                        dict(v,verified_bytes=99),dict(v,scan_status="failed"),
                        dict(v,upload_id=OTHER),dict(v,intent_key=OTHER)):
            with self.assertRaises((ValueError,ValidationError)):
                check_upload(i,changed,B,100,BATCH['upload_id'])
        with self.assertRaises(ValueError):
            check_upload(i,v,B,99,BATCH['upload_id'])

    def test_lease_fencing_and_expiry(self):
        lease=make_lease()
        active=dict(lease,state="running")
        check_lease(lease,active,NOW)
        for changed in (dict(active,attempt=2),dict(active,state="cancelled"),
                        dict(active,business_id=OTHER),dict(active,mapping_sha256="c"*64)):
            with self.assertRaises(ValueError):
                check_lease(lease,changed,NOW)
        with self.assertRaises(ValueError):
            check_lease(lease,active,datetime(2026,12,8,9,10,tzinfo=timezone.utc))

    def test_manifest_integrity(self):
        lease=make_lease()
        active=dict(lease,state="running")
        batches={0:json.dumps(BATCH).encode()}
        m=make_manifest(lease,batches)
        m.pop("lease_expires_at")
        self.assertTrue(check_manifest(m,lease,active,NOW,batches,INVENTORY))
        for changed in (dict(m,row_count=2),dict(m,business_id=OTHER),
                        dict(m,attempt=2),dict(m,batches=[])):
            with self.assertRaises((ValueError,ValidationError)):
                check_manifest(changed,lease,active,NOW,batches,INVENTORY)
        with self.assertRaises(ValueError):
            check_manifest(m,lease,active,NOW,{0:batches[0]+b" "},INVENTORY)
        with self.assertRaises(ValueError):
            check_manifest(m,lease,active,NOW,batches,{OTHER: next(iter(INVENTORY.values()))})

    def test_cross_batch_duplicate(self):
        lease=make_lease()
        batches={0:json.dumps(BATCH).encode(),1:json.dumps(dict(BATCH,batch_index=1)).encode()}
        m=make_manifest(lease,batches)
        m.pop("lease_expires_at")
        with self.assertRaises(ValueError):
            check_manifest(m,lease,dict(lease,state="running"),NOW,batches,INVENTORY)

    def test_decision_scoped_and_non_authorizing(self):
        d=msg("decision",**version(),issue_id=ID,action="edit_value",
              proposed_value="2026-10-02",reason="checked invoice",
              evidence_refs=["invoice-12"],idempotency_key=ID)
        c=dict(version(),business_id=B,state="needs_review")
        issue=dict(business_id=B,dataset_id=c["dataset_id"],version_id=c["version_id"],issue_id=ID)
        check_decision(d,c,B,issue)
        for changed in (dict(d,business_id=OTHER),dict(d,expected_revision=1),
                        dict(d,evidence_refs=[]),dict(d,action="accept_proposal")):
            with self.assertRaises((ValueError,ValidationError)):
                check_decision(changed,c,B,issue)
        with self.assertRaises(ValueError):
            check_decision(d,c,B,dict(issue,business_id=OTHER))

    def test_approval_requires_latest_revalidated_version(self):
        a=msg("approval",**version(),decision_set_sha256=H,validation_sha256=H,idempotency_key=ID)
        c=dict(version(),business_id=B,state="ready_for_approval",blocking_issues=0,
               validation_passed=True,decision_set_sha256=H,validation_sha256=H)
        check_approval(a,c,B)
        for changed in (dict(c,blocking_issues=1),dict(c,validation_passed=False),
                        dict(c,state="needs_review"),dict(c,expected_revision=3),
                        dict(c,validation_sha256="c"*64)):
            with self.assertRaises(ValueError):
                check_approval(a,changed,B)

    def test_posting_and_replay(self):
        p=msg("posting",**version(),approval_id=ID,posting_plan_sha256=H,
              reconciliation_sha256=H,idempotency_key=ID)
        c=dict(version(),business_id=B,state="approved")
        approval=dict(version(),business_id=B,approval_id=ID)
        recon=dict(version(),business_id=B,posting_plan_sha256=H,
                   reconciliation_sha256=H,passed=True,
                   totals=[dict(currency="AED",net="100.00",tax="5.00",gross="105.00")])
        check_posting(p,c,B,approval,recon)
        with self.assertRaises(ValueError):
            check_posting(p,c,B,dict(approval,business_id=OTHER),recon)
        with self.assertRaises(ValueError):
            check_posting(p,c,B,approval,dict(recon,totals=[dict(net="100",tax="5",gross="106")]))
        with self.assertRaises(ValueError):
            check_posting(p,dict(c,state="needs_review"),B,approval,recon)
        self.assertEqual(replay_disposition(p,dict(p,idempotency_key=OTHER)),"return_existing")
        with self.assertRaises(ValueError):
            replay_disposition(p,dict(p,posting_plan_sha256="c"*64))

    def test_analytics_blocks_unknown_and_labels_partial(self):
        m=msg("metric_result",dataset_id=BATCH["dataset_id"],version_id=BATCH["version_id"],
            metric="monthly_expense",status="blocked",amount=None,currency="AED",
            reporting_period=dict(start="2026-10-01",end="2026-10-31"),
            included_rows=0,excluded_rows=1,source_rows=1,
            reasons=["ambiguous date"],computed_at="2026-12-08T09:00:00+00:00")
        check_metric(m,B)
        with self.assertRaises(ValueError):
            check_metric(dict(m,amount="0.00"),B)
        partial=dict(m,status="partial",amount="105.00",included_rows=1,source_rows=2)
        check_metric(partial,B)
        for changed in (dict(partial,reasons=[]),dict(partial,excluded_rows=0),
                        dict(partial,status="eligible"),dict(partial,currency=None),
                        dict(partial,reporting_period=None)):
            with self.assertRaises(ValueError):
                check_metric(changed,B)

    def test_reject_worker_self_approval(self):
        lease=make_lease()
        with self.assertRaises(ValidationError):
            validate(dict(lease,approved=True))

    def test_manifest_rejects_wrong_column_inventory(self):
        lease=make_lease()
        batches={0:json.dumps(BATCH).encode()}
        m=make_manifest(lease,batches)
        m.pop("lease_expires_at")
        wrong={rid:(pos,cols | {"not-in-source"}) for rid,(pos,cols) in INVENTORY.items()}
        with self.assertRaises(ValueError):
            check_manifest(m,lease,dict(lease,state="running"),NOW,batches,wrong)

    def test_qualification_blocks_wrong_kind_and_unverified_dates(self):
        m=msg("metric_result",dataset_id=BATCH["dataset_id"],version_id=BATCH["version_id"],
            metric="monthly_expense",status="eligible",amount="105.00",currency="AED",
            reporting_period=dict(start="2026-10-01",end="2026-10-31"),
            included_rows=1,excluded_rows=0,source_rows=1,
            reasons=[],computed_at="2026-12-08T09:00:00+00:00")
        trusted=dict(business_id=B,dataset_id=m["dataset_id"],version_id=m["version_id"],
            state="approved",dataset_kind="expenses",coverage_verified=True,
            currency_verified=True,amount_basis_verified=True,cost_basis_verified=False,
            reconciled_posting=True,period_verified=True,included_rows=1,excluded_rows=0,source_rows=1)
        check_qualified_metric(m,B,trusted)
        for changed in (dict(trusted,period_verified=False),dict(trusted,dataset_kind="quotations"),
                        dict(trusted,state="needs_review"),dict(trusted,reconciled_posting=False),
                        dict(trusted,coverage_verified=False),dict(trusted,version_id=OTHER)):
            with self.assertRaises(ValueError):
                check_qualified_metric(m,B,changed)
        blocked=dict(m,status="blocked",amount=None,included_rows=0,excluded_rows=1,
                     reasons=["ambiguous dates"])
        check_qualified_metric(blocked,B,dict(trusted,period_verified=False))
        with self.assertRaises(ValueError):
            check_qualified_metric(dict(m,metric="gross_profit"),B,
                                   dict(trusted,dataset_kind="sales"))
