# Foundation F2 — Architecture & data contracts v1
Date: 2026-12-08 | Status: F2 design/reference verification passed; awaiting founder acceptance; no production deployment

## 1. Product and system boundary
BusinessPilot is a business data intelligence platform. Flutter handles a single Data Hub, Data Doctor, and Analytics. PostgreSQL remains the authority for business ownership, approval, transaction identities and reporting. A separate containerized Python worker (pandas, openpyxl, Decimal; evaluate Polars/Arrow/DuckDB from benchmarks) performs extraction, profiling and candidate transformations, not ledger writes. No new service or migration is deployed by F2.

```mermaid
flowchart TD
  A[Flutter Data Hub] --> B[Authenticated ingestion API]
  B --> C[Private immutable source storage]
  B --> D[Durable scoped job registry]
  D --> E[Bounded Python worker]
  C --> E
  E --> F[Versioned assessment staging]
  F --> G[Flutter Data Doctor]
  G --> H[Authorized approval + revalidation]
  H --> I[Canonical posting + reconciliation]
  I --> J[Quality-gated Analytics]
```

## 2. Reuse map — observed staging schema
Read-only inspection of staging on Dec 8 confirms these structures. RLS enabled is not equivalent to verified security.

| Existing structure | Decision |
| --- | --- |
| businesses (owner_id) | Retain ownership authority; future memberships only after explicit authorization design |
| business_data_sources | Retain source registry; do not create overlapping provider registry |
| spreadsheet_mapping_templates | Reuse versioned mappings; source schema drift requires review |
| spreadsheet_import_jobs, pos_sync_runs/state | Preserve existing semantics and history; design a separate ingestion job contract then assess reuse/adapters before migration |
| business_uploaded_datasets (data_rows JSONB, payload_hash) | Legacy bounded parsed snapshot, not original binary evidence. Preserve read access; future private raw object + chunk manifests |
| business_dataset_reviews and business_dataset_correction_batches | Preserve immutable review history; transition via explicit version mapping to paginated row/issue storage, not overwrite |
| business_upload_audit, business_sales_review_events | Preserve existing audit records; add lineage for future approval/correction only after schema review |
| business_sales_transactions | Retain canonical sales with source/import-job link |
| business_expenses, business_expense_tax_details, business_expense_import_batches | Retain ledger and VAT details; current expense lacks direct dataset row/version link, so do not infer identity from date/description |
| business_vat_overlap_decisions/reconciled_batches | Preserve reconciliation evidence and approval decisions |
| POS provider tables | Retain provider-specific staging; normalize only through controlled adapters |

Observed owner-only SELECT policies on uploaded datasets, reviews, corrections and expenses. Some source/sales tables have no policy returned by inspection; review actual privileges/RPC access in F3. Existing owner model does not establish multi-user roles. No live data copied into fixtures.

## 3. Identities & immutable evidence
- Source identity: business_id + registered source_id. Scope every foreign reference and dedupe key by business.
- Original file: server-generated upload_id, private object key, SHA-256 of original bytes verified server-side, size, media type and authorized uploader. File fingerprint is NOT transaction identity. Identical bytes may reuse processing; different files can contain same receipt.
- Dataset identity: upload_id + stable worksheet/table locator; distinct dataset_id per logical table, version_id immutable, parent_version_id for subsequent revisions. Never treat filename or sheet display label alone as identity.
- Source row: immutable row_id assigned by trusted ingestion to physical sheet/record position; preserve raw record, column IDs, raw Excel serial, type, format, workbook epoch and relevant formula/cache evidence. Same row_id persists through corrections to the same source version lineage; a new upload needs explicit cross-file reconciliation. CSV logical record ordinal differs from physical line number. Values stored as strings/null before interpretation. Never run formulas or macros.
- Canonical transaction identity: provider receipt ID and account/store namespace when reliable, or reconciled assigned stable business transaction ID. Fingerprints are match candidates, not proof. Do not include mutable corrected date or amount in durable ledger identity. Never auto-merge two equal fuel purchases.
- Every approval binds immutable version hash, rule/engine version, exact issue decisions, actor, reason, source evidence, expected prior revision, and reconciliation result. Server computes/validates authoritative hashes. Old dates remain in audit; repair posted data by approved adjustment/correction plan, not reimport.

## 4. Independent state machines
Transport/job: uploaded -> queued -> running -> completed; running -> retry_wait -> queued, failed or cancelled. Completed means assessment staged, NOT approved. Job lease, monotonically increasing attempt/fencing token, heartbeat, idempotency and bounded retries; stale completion cannot publish.
Dataset review: assessing -> needs_review or ready_for_approval -> approved / rejected. Changes create a child version, revalidate it and invalidate stale approvals. Explicit approved version only; no implicit approval on clean profile.
Posting: not_posted -> posting -> posted / failed. Only authorized server transaction, verified version and exact reconciliation. Retry same posting idempotency key returns prior result; conflicting payload fails. Approved generic dataset need not be posted. Corrections of posted records separate audited workflow.
Analytics: per-metric eligible/partial/blocked, with source/version and reasons. Date ambiguity blocks monthly metrics; missing cost blocks profit; quote is not revenue. Partial reports must label coverage and exclude unsupported rows; no currency mixing or misleading zeros.

## 5. Versioned interface
The machine-readable reference in contracts/v1/assessment-batch.schema.json defines **one bounded worker assessment batch**, not a complete dataset or approval. Rows are capped at 1,000 per envelope (initial protocol choice, not product capacity); workers stream/paginate across batches. Manifest completeness, ordering and aggregate reconciliation enforced by server on completion, not assumed from each batch. Hashes bind raw source and mapping/rule versions; batch identity (business, version, job, attempt, index) checked against the registered lease.
- Raw cells may be null or text. Proposed normalized values are text/null; decimal amounts exact base-10 strings, no float. Currency ISO code; canonical date YYYY-MM-DD requires actual calendar validity and source evidence. Unknown remains null. Worker proposes values, never marks them approved.
- Issues reference row and column, code, severity, explanation; a duplicate candidate isn't an automatic exclusion. Dataset-level issues may omit row references. Human decisions stored independently with authenticated actor and version preconditions. Approval and posting request contracts are specified in the control-plane schema; actual typed endpoints belong to later milestones.
- JSON schema + semantic reference tests are interface-level checks, not authorization, malicious-file screening or a production processor. Future implementation must validate payload byte limits, column/row identifiers, file and job binding, persisted rules, exact decimals and business membership independently. No arbitrary SQL from worker.

## 6. Security and failure model
| Threat | Required control before launch |
| --- | --- |
| Tenant ID tampering, IDOR, cross-tenant join | server derives membership; composite tenant FKs; RLS and API tests with two authenticated businesses; do not trust caller business ID |
| Worker credential theft | private job-scoped authenticated worker API; short-lived object access; worker no public service-role token, no unrestricted database or ledger privileges; revoke credentials |
| Replay/parallel workers | atomic claim/lease/fence; unique scoped idempotency keys; stale version/attempt rejected; transactionally publish complete assessment |
| Malicious XLSX/CSV | size/decompression/row/column/time limits; type validation, scan, isolated parser, no macros/network/formula execution; sanitize spreadsheet exports |
| Source change or corrections during review | immutable objects, verified hashes, version preconditions, server revalidation, append-only decisions |
| Sensitive data in logs/AI | no raw rows/tokens in logs; private storage, minimized access, retention/deletion policy and approved AI boundary |
| Partial upload or failed processing | no visible approved output until manifest verified; cleanup abandoned staging objects; bounded retries and recovery |
| Financial drift | exact Decimal/NUMERIC, explicit currency/net/tax/gross and basis; reconciliation independent of client/worker; atomic posting and audit |
| Analytics trust | metric-specific eligibility from server; no use of unapproved versions; freshness and coverage; quarantine unresolved legacy dates |
| Rollback | additive migrations later; preserve historic data, dry run, tested backup/restore; never silently reimport the 67 staging expenses |

## 7. Premium UX requirements carried from F1 approval
Founder approved design direction and requested stronger attractiveness. Keep warm neutral/teal/bronze visual language; build actual customer tabs in their designated milestones, rather than extra demo screens. Data Hub: single drop/upload control, progress and clear status, no accounting choice forms. Data Doctor: dataset queue, grouped issues and full-row side-by-side review, keyboard/mobile accessible, before/after and source evidence. Analytics: clear metric cards/charts with explanatory drill-down and quality/coverage state. No fake live numbers, decorative clutter or obsolete dev routes. Validate at mobile/tablet/desktop; show empty/loading/error/partial states. F2 does not implement these screens or Python processing.

## 8. Acceptance / open decisions
F2 assessment and control-plane contracts, schema reuse map and threat model are committed for review. See docs/F2_CONTROL_PLANE_AND_SECURITY.md and contracts/v1/control-plane.schema.json for upload, job, manifest, decision, approval, posting and metric-result envelopes. Latest code CI at a95dcec5 passed 24/24 reference tests (run 48034266749). The scope is design, not implemented production controls; founder acceptance precedes F3. Hosting region, worker quotas/benchmark budgets, retention and deletion policy, storage auth scheme and tenant membership model require explicit decisions before production. Existing October workbook requires original evidence and separate approval for any repair. F3/F4 are blocked until F2 is accepted; no migrations, data changes or production merge.
