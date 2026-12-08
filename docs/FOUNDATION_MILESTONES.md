# BusinessPilot — Revised Foundation Milestones
Date: 2026-12-08 · Status: F1/F2 accepted; F3 secure ingestion active.

## Product promise
BusinessPilot is a scalable, source-independent business data intelligence SaaS, NOT an expense-tracking app with optional charts. Customer experience: **Upload → Data Doctor → Approved Data → Trusted Analytics → Automation & Intelligence**. Never claim uncertain financial data is verified.

## Delivery constraints
- One verified milestone at a time; current scoped implementation **F2** only.
- F1 design direction is owner accepted and responsive automated checks passed; real-device/browser QA remains a pilot requirement. F2 is contracts and architecture, not authorization to begin Python processing or ingestion implementation.
- December 20, 2026 is a controlled design-partner pilot target, not a commitment to ship all platform capabilities.
- Production database, genuine financial records, staging 67-row NEWVAT.xlsx posting, and current POS credentials MUST remain untouched.
- All future services require isolation by business ID, RLS/least privilege, job provenance, financial reconciliation, auditability and rollback tests.

## Foundation milestones — sequential, separate approvals

### F1 — Product Structure and Premium UI Blueprint [DESIGN ACCEPTED / CI PASSED]
**Scope:** Document user journey and major modules, create responsive read-only interactive Flutter blueprint. Reuse existing premium theme. No new ingestion, approvals, analytics or accounting writes.
**Preview flow:** Business Overview → Platform Blueprint → Data Hub / Data Doctor / Analytics / Automation / Intelligence. Prominent preview-only banner; module descriptions are future-state designs.
**Deliverables:** `lib/features/home/platform_blueprint_page.dart`, navigation entry in existing premium shell, mobile/tablet/desktop widget tests, status log.
**Acceptance:** analyzer and Flutter tests green; verify 360/768/1280px; navigate to every preview module; no false live financial values; manual responsive visual acceptance on staging/local. No production merge.
**Rollback:** revert UI navigation and new widget file in isolated branch; no database rollback required.

### F2 — Product & Data Contracts [DESIGN VERIFIED / ACCEPTED]
Specify versioned source file identities, dataset/row identifiers, canonical types, per-field uncertainties, approval states, traceable rules/decisions, analytics eligibility and job contracts. Review existing schema and reconcile duplicates before new migrations.
**Acceptance:** reviewed API/data contract and isolation/permission threat model, plus fixtures and contract tests.

### F3 — Secure Ingestion Boundary [ACTIVE]
Private tenant-scoped object storage, signed upload sessions, content scanning, hashing, upload metadata, configurable size limits, durable queue and job transitions. Upload never posts money.
**Acceptance:** isolation, malicious-file, retries, cancellation, idempotency, size limits, audit and restore tests.

### F4 — Python Processing Worker [BLOCKED]
Containerized Python worker with pandas/openpyxl/Decimal; benchmark Polars/Arrow/DuckDB only where justified. Parsed evidence and proposed changes return to reviewed dataset versions; no unrestricted ledger writes.
**Acceptance:** deterministic messy-date/number normalization; 1k/10k/100k/1m synthetic benchmarks, bounded memory, worker restart/retry, reproducible output and precision checks.

### F5 — Data Doctor Core [BLOCKED]
Typed issues, severity, complete-row review, evidence-based category/date/duplicate decisions, bulk rule preview, owner approval, immutable revision and server revalidation.
**Acceptance:** full workflow for affected mixed file and repeat upload without double counting; unavailable values are not guessed.

### F6 — Trusted Analytics Gate [BLOCKED]
Canonical reporting from approved and reconciled versions only; per-KPI eligibility, provenance, freshness/completeness warnings. Optional AI answers grounded in reviewed metrics later.
**Acceptance:** month/date integrity, VAT/money reconciliation, cross-tenant denial, reproducible totals and partial coverage verification.

### F7 — Controlled Design-Partner Pilot Gate [BLOCKED]
Operational readiness, product usability, security, monitoring and rollback, isolated tenant tests and customer acceptance. Defer unsupported modules.

## Non-negotiable F1 visual direction
- Calm premium business interface; mobile-first and responsive desktop workspace.
- **Data Hub** is upload and source status, **Data Doctor** is all cleaning/correction, **Analytics** shows only qualified facts.
- Never simulate real company numbers in production pages; static sample inside explicit blueprint only.
- No Python dependency or Supabase migration during F1.

## Existing work / blockers
See `docs/DEVELOPMENT_STATUS.md`: source-aware VAT date checks exist on `feature/049-universal-data-profiling`; prior UX Milestone 1 manual sign-off incomplete; 67 genuinely posted staging expense dates need original Excel evidence and audited owner-approved repair. This issue is not solved by the blueprint.

## F1 verification record
- Branch: `feature/foundation-f1-platform-blueprint`, created from `feature/049-universal-data-profiling`.
- New UI and test commits: check latest GitHub Actions result before marking tests passed.
- Manual 360/768/1280 navigation and real-browser visual acceptance remains required even after CI.

## F1 code and navigation decluttering decision — 2026-12-08
- Founder requirement: remove unrelated/legacy/experimental work from the **customer experience**, keep only the planned BusinessPilot platform modules.
- Implemented: `DataUploadCenter` now shows a concise unified-upload *foundation preview*. Existing Expense Records and Other Business Data workflows are inside a collapsed, clearly labeled **Show existing import tools** section, still recoverable for QA. The new Data Doctor and Python worker are NOT yet implemented. Added disclosure navigation in `premium_home_page.dart` and an isolated platform blueprint.
- Corrected misleading `Verified expenses` copy in the overview; warning appears if the existing read-only insights response flags a suspected date inversion. Existing financial totals were not changed.
- Reuse inventory (do not delete): `premium_home_page.dart` is the active customer shell; `business_gate.dart` imports `home_page.dart`, which exports the premium HomePage. `data_upload_center.dart` still owns staging access to `expense_insights_page.dart` and `general_data_page.dart`. `general_data_page.dart`, `dataset_corrections_panel.dart`, VAT import and the Supabase review tables contain security/audit/business logic to be migrated or retained before removal.
- Legacy/deletion candidates for subsequent isolated cleanup commits: `LegacyHomePage` within `home_page.dart` with developer POS/CSV diagnostics and duplicated dashboards; obsolete demonstration routes and unused screenshots/assets; dead code only if proven unreferenced by runtime, tests and rollback. Do not delete existing migrations, tenant-scoped audit trails, POS integration code, tokens or database columns merely because the UI is hidden.
- Deletion gates: reference/import search, route reachability analysis, Flutter analyzer + test suite, migration and RLS dependency audit, documented rollback, founder approval for major removals. No destructive file deletion or production data operation executed during F1.
- F1 acceptance now includes checking default Data Workspace is uncluttered, legacy testing disclosure restores the two former workflows, and the blueprint is clearly marked preview-only across 360/768/1280px.

## F1 follow-up — dependency-audited legacy removal
- Supersedes the earlier LegacyHomePage deletion-candidate note: 57 other Dart files in lib/test were scanned. The only actual home_page.dart consumer is business_gate.dart, requiring the premium HomePage export. Commit 6810049c removes the unreachable legacy dashboard and retains that export. Git rollback: revert 6810049c and shell comment commit 91938a43 if needed. No schema or ledger changes.
- Initial run 48027678858: 123 passing, 2 failing widget tests because the blueprint lacked a visible mobile/tablet heading. Commit e8e434ca adds the heading; CI run 48028161742 succeeded. Latest full cleanup checks and manual visual acceptance still required.
- F1 remains active. F2 must not begin before acceptance.

## F2 handoff — 2026-12-08
Owner explicitly accepted F1's design and requested F2, with a more attractive premium visual direction. F1 checks passed at a0f98b23 (run 48031584130); residual browser/device QA stays on the pilot checklist. Active branch: feature/foundation-f2-data-contracts. Architecture and first assessment schema: docs/F2_ARCHITECTURE_AND_CONTRACTS.md. F2 is not complete; remaining contracts, threat-model review and CI must pass before F3. Historical F1 notes above describe their original status and are superseded by this checkpoint.

## F2 completion checkpoint — 2026-12-08
F2 architecture, assessment/control-plane schemas, security design, reference fixtures and tests committed. Latest code CI run 48034266749 passed 24/24 contract tests at a95dcec5. See docs/F2_ARCHITECTURE_AND_CONTRACTS.md and docs/F2_CONTROL_PLANE_AND_SECURITY.md. Implementation is design/reference only; production authorization, storage, queue, worker, ledger and analytics controls must be built/tested in their respective milestones. Await founder acceptance before F3. No merges or database changes.

## F3.1 checkpoint — 2026-12-08
Founder authorized F3. Staging additive migration bp_f3_01_upload_intent_registry (20261208100257) deployed; synthetic rollback tests and ACL verification passed. Only metadata reservations implemented, not actual file storage or jobs. F3.2 storage/verification boundary next; queue, UI and live integration gates remain open. F4 blocked. See DEVELOPMENT_STATUS.md.

## F3.2a checkpoint — 2026-12-08
Staging private quarantine probe migration 20261208105533 applied, rollback policy tests passed, 28/28 Python reference/offline tests passed. Actual authenticated HTTP probe requires founder's staging session. No UI, general uploads, worker, queue or financial posting enabled. F3.2b and subsequent checkpoints remain blocked on verification. See F3_SECURE_DATA_HUB.md.
