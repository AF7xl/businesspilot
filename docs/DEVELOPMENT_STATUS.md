# BusinessPilot — Development Status
Updated: 2026-12-07 (UAE time)

## Active development
- Milestone: **2 — Universal Data Cleaning Engine** (partial implementation, **not complete**).
- Active branch: `feature/049-universal-data-profiling`.
- Review: [Draft pull request #6](https://github.com/AF7xl/businesspilot/pull/6) targeting Milestone 1 branch `feature/048-premium-ux-foundation`. **Do not merge** before Milestone 1 acceptance and milestone-specific checks.
- Target customer pilot: 2026-12-20.
- No production BusinessPilot database changes or production deployments in this milestone work.

## Milestone 1 — UX Cleanup & Premium Design Foundation
- Existing implementation on `feature/048-premium-ux-foundation` with premium workspace, responsive navigation and design foundation.
- [ ] Manual acceptance checklist and staging visual tests incomplete; not independently approved. See `docs/milestone-01-premium-ux-acceptance.md`.
- Existing VAT worksheet problem: 20 displayed errors (limit of displayed messages, not necessarily 20 bad rows). Validation deliberately blocks saving; real errors/source workbook still needed to diagnose.

## Milestone 2 — Verified / implemented / open
### Implemented and committed
- Multi-domain classification and conservative dataset quality/analysis-eligibility profiler.
- Non-destructive column-role and numeric locale preview, with explicit data-type selector.
- Original-data save kept separate from cleaned review and financial posting.
- `superbase/migrations/050_universal_dataset_reviews.sql`: tenant-scoped immutable mapping versions, server-derived numeric cleaning, row quarantine, exact-duplicate review, idempotent replays, owner-only access.
- Flutter review persistence via `save_business_dataset_review`, read history via `get_business_dataset_reviews`, deduplicated source-category coverage (no speculative financial totals).
- Unit/widget tests added and existing widget test updated for renamed Save button.

### Staging deployed / tested
- Supabase project: **BusinessPilot-staging** (reference `jebtzfbywaemiwargyxb`).
- Migration `bp_050_universal_dataset_reviews`: **applied successfully in staging**; production not changed.
- Verified RLS enabled; authenticated role has SELECT but not INSERT; anonymous role lacks execute on save; authenticated can execute owner-scoped RPC.
- Transaction-rollback SQL integration checks: owner review and idempotent retry; unauthorized owner and review read rejected; three-row synthetic dirty fixture produced one reviewed row, two quarantined rows and one exact duplicate; invalid mapping rejected; test transaction rolled back.
- Staging security advisor reported leaked-password protection disabled and SECURITY DEFINER audit warnings (some preexisting). The new callable functions contain explicit owner checks; independent assessment still required.

### Flutter verification
- CI run at commit `9684f15` passed Flutter static analysis and 85 tests prior to this session.
- CI at commit `abfdea4b` passed after fixing the CSV fixture used by the new confirmed-mapping widget test. CI also passed on commit `1b7fc350` for the classification, mapping, review persistence, and deduplicated coverage UI. Latest regression test for unavailable review RPC must still pass on the newest commit before declaring final branch green.
- No real-browser or real-device staging walkthrough verified for new mapping review workflow.

### Not complete / release blockers
- [ ] User-approved Milestone 1 manual acceptance.
- [ ] Realistic anonymized files across representative formats and industries, including VAT report error diagnosis.
- [ ] Source-specific date parsing and timezone confirmation, currency and status semantics.
- [ ] User-editable row correction and revalidation of quarantined rows.
- [ ] Formal financial record mapping/approval into canonical ledgers, safe atomic posting, reconciliation and no cross-source double counting.
- [ ] Money totals only when currency, transaction status, direction and reporting basis verified; data-specific chart/UI beyond source coverage.
- [ ] True multi-user RLS authenticated HTTP integration and concurrent-request retry tests.
- [ ] Full responsive/accessibility and mobile/web staging acceptance, plus verified rollback procedure.
- [ ] Pilot readiness check and sign-off before production migration or PR merge.

## Safe next step
Finish checks for latest CI and user-facing staging workflow; then implement correction/revalidation plus approved type-specific analysis and reconciliation. Do not count invoices, quotations or payments as sales solely because their monetary fields are present.

## Additional integration verification, 2026-12-07
- Rollback-only staging fixture `superbase/tests/050_universal_dataset_reviews_rollback.sql` executed successfully: 1 valid reviewed row, 2 quarantined rows (duplicate and invalid numeric format), repeat review returns identical ID, invalid mapping rejected, unauthorized review read denied. Test transaction rolled back.
- Confirmed staging database retains 0 business_dataset_reviews outside test transactions; no test rows were left behind.
- Compatibility: review-history fetch failure now leaves original uploaded files visible and shows a non-destructive warning. New Flutter regression test added.
- Remaining checks include latest CI green, real authenticated HTTP/RLS integration, real-device preview, and the broader cleaning/financial reconciliation functionality; do **not** mark Milestone 2 complete.

## New verified work — 2026-12-07: Correction and adaptive analysis

### Committed in feature/049-universal-data-profiling
- `superbase/migrations/051_universal_dataset_corrections.sql`: immutable correction sets by review, server-side revalidation, recomputed duplicate count, owner-only APIs and RLS.
- `superbase/migrations/052_revalidate_corrections_from_original.sql`: essential financial accuracy patch; original unmodified source values are used for every correction replay (prevents comma-decimal reinterpretation).
- `superbase/migrations/053_latest_corrections_in_review_history.sql`: latest correction counts and issues reflected in owner review history.
- `lib/features/uploads/dataset_corrections_panel.dart`: owner-accessible row corrections, explicit confirmation, row-specific errors, warning states and read-only financial boundary.
- `lib/features/uploads/safe_dataset_insights.dart`: category-specific reviewed row/status/product/supplier counts, excludes quarantined records and never computes unverified monetary totals.
- `lib/features/uploads/general_data_page.dart`: review correction entry and refreshed coverage/history.
- New `test/dataset_corrections_panel_test.dart`, `test/safe_dataset_insights_test.dart`, and database rollback-only `superbase/tests/052_universal_correction_roundtrip_rollback.sql`. 
- `docs/milestone-02-staging-rollback.md` documents non-destructive disable procedure and remaining safety gates.

### Staging state
- Project `jebtzfbywaemiwargyxb`: migrations `bp_051`, `bp_052`, `bp_053` were successfully applied in staging **only**.
- Executed rollback-only SQL tests (all returned no exceptions): invalid numeric and duplicate correction -> all rows valid after edits; identical corrections in reordered input idempotently return same revision; changed records reflected in history; comma decimal `1.234,50` safely remains `1234.50` after replay; invalid duplicate edits and unauthorized access denied.
- Security check: new correction table RLS enabled, direct authenticated insert denied, anon RPC execution denied, authenticated owner-scoped RPC available. Zero stored synthetic correction batches after rollback tests.
- Advisory warnings remain: leaked-password protection disabled and existing/added exposed SECURITY DEFINER owner-scoped functions need security review.
- **Latest branch CI must still pass**: initial new widget test failed due to Dart Map equality assertion, corrected in `0976e426`; do not mark this milestone verified until post-fix CI succeeds.
- UI/browser and actual customer data walkthrough unverified.

### Remaining blockers
- Date format/timezone and currency/business semantics confirmed server-side; replace current unverified date handling.
- Type-specific source accounting rules, approved atomic financial posting, cross-source reconciliation and finance golden fixtures.
- Multi-user authenticated HTTP tenant isolation; parallel retries and reconciliation test.
- Real-world messy VAT workbook validation error diagnosis; real sample data and responsive workflow verification.
- Confirm Milestone 1 manual acceptance; do not merge PR #6 or deploy to production before acceptance.

## Verified checkpoint — 2026-12-07
- Latest confirmed **green** Flutter Actions runs on code commit `0976e426` (after fixing the value-based widget test assertion). See GitHub Actions history for this branch; later feature/doc-only commits still require checking their own latest run before final branch sign-off.
- RLS regression executed in staging under actual `SET LOCAL ROLE authenticated`: owner could read one synthetic correction, unrelated user read zero, authenticated direct INSERT rejected. Entire test transaction rolled back.
- Staging migration `bp_053_latest_corrections_in_review_history` tested: owner review listing reflects the latest corrected counts and correction ID (two reviewed, zero quarantined in synthetic sample). Test transaction rolled back.
- `superbase/tests/054_correction_rls_rollback.sql` committed to reproduce owner/non-owner checks.
- No production changes, no canonical financial postings; category analyses remain safe source counts, not reconciled financial performance.
- Milestone 2 remains **in progress** until date/timezone/currency semantics, source-type postings and reconciliation, real anonymized sample verification, real authenticated HTTP multi-tenant tests, responsive live walkthrough, and Milestone 1 acceptance gates are met.

## VAT worksheet generic-preview investigation — 2026-12-07
- User's screenshots showed a confirmed `expenses` dataset, dot-decimal selection, `56 issues` in the local normalization preview; first 20 visible errors concern `VAT` numeric parsing. `Column7` and `Column8` each showed 67 missing values; `DATE` sample values were ISO timestamps including time. This establishes UI observations, **not the underlying offending VAT cell contents**.
- Root cause not yet proven: the screenshots did not expose original VAT cell strings. Do not automatically reinterpret dashes, currency symbols, percentages, floating-point noise, or empty cells as zero.
- Implemented role recognition for `INV AMT` and `TOT AMOUNT` (monetary fields) alongside `VAT` in `universal_data_assessment.dart`.
- Local mapping issue model now retains original source text, shown in the Data Workspace error panel with row and column. Date timestamp and dedicated VAT reconciliation warnings added; misleading preview-only confirmation copy corrected to explain later reviewed save.
- Added regression tests verifying VAT headings map to money, and exact invalid VAT values appear in diagnostics without mutating originals. **CI status: pending run for newest commit**.
- No staging schema/production/financial changes in this VAT diagnostics work.
- Next required evidence: exact exposed VAT cell values from user's regenerated preview or anonymized original workbook, then choose a provider-specific, verified correction rule plus arithmetic reconciliation tests. Do not mark prior VAT import blocker resolved until the dedicated VAT Expense Report also succeeds.

## VAT numerical precision fix — 2026-12-07 (evidence-based)
- User screenshot exposed **actual source values** including `5.952499999999997`, `2.549999999999998`, `8.571500000000003`, `180.00150000000002`, and `0.9525000000000001`. Their long fractional tails are artifacts consistent with spreadsheet binary floating-point calculations; 4dp normalizations are `5.9525`, `2.5500`, `8.5715`, `180.0015`, `0.9525`.
- `lib/features/uploads/universal_data_mapping.dart`: exact `BigInt` decimal comparison to 4dp; only normalize strings differing by at most `0.0000000001`; retain original file data and show any proposed preview edits. Meaningful precision such as `5.95251` is rejected.
- `superbase/migrations/055_vat_float_tail_normalization.sql`: corresponding SQL numeric normalizer and server-side integration into review creation and correction revalidation. Successfully applied to **BusinessPilot-staging** only. Existing finance tables unchanged. Source-specific authorization preserved.
- Rollback-only staging integration executed and passed using the screenshot-like VAT values, rejected meaningful fifth decimal and malformed inputs, revalidated corrected row, and rolled back all fixture data. Confirmed 0 persisted review/correction test records and no anonymous execute on the normalization helper.
- `lib/features/uploads/vat_import.dart`: dedicated VAT importer now shares strict value normalization; ISO unzoned timestamp source `2026-02-10T00:18:48.000` gives a **date-only suggestion requiring explicit user confirmation**, not an automatic conversion. `lib/features/expenses/expense_insights_page.dart` adds bulk date-suggestion confirmation for multirow sheets.
- Regression tests added to universal mapping and VAT import tests, plus reproducible `superbase/tests/055_vat_float_precision_rollback.sql`. **Final Flutter CI after newest source code changes must be checked.**
- **Unresolved**: the full actual VAT workbook has not been uploaded or independently verified end-to-end; source-based net+VAT=gross reconciliation and confirmation in the dedicated VAT Expense Report remain mandatory. Do not mark Milestone 2 complete or post customer expenses automatically.

## Dart lint follow-up — 2026-12-07
- User reported three `flutter analyze` informational lints on Milestone 2 branch: missing `if` blocks in `dataset_corrections_panel.dart:141` and `general_data_page.dart:182`, plus unnecessary interpolation braces in `general_data_page.dart:633`.
- Fixed and committed on feature branch: `1c343c0dca20161abecb21a4beea3eeaac6f697c` and `2f5a1316cc7b5cad1fa226eda4e2d52b0f7f59bc`.
- Re-fetched edited code and verified targeted expressions. No schema or production changes; behavior unaffected. Full Flutter analyzer/test CI on current head remains to be verified.

## VAT date warnings UX — 2026-12-07
- User screenshot shows rows with explicit proposed dates (e.g., `2026-02-10`, `2026-03-10`, `2026-05-10`, `2026-06-10`). These are **suggestions** generated from ISO timestamp values; data posting remains blocked until user confirms and VAT arithmetic passes.
- Moved existing bulk `Review all ... suggested dates` action **above** the expanded validation errors so customers can find it without scrolling past 20 errors. Limit repeated per-row date buttons to the first five while retaining all suggestions in the confirmation dialog. No automatic date approval, backend, or financial changes. Commit `c4ebe900`.
- Next manual validation: confirm source dates against original workbook, use bulk confirmation, examine remaining VAT errors / before-VAT + VAT vs total, do not post expenses until reconciliation and duplicate check.

## Remaining VAT date failures — 2026-12-07
- User confirmed bulk timestamp suggestions. VAT Expense Report now shows **three remaining errors at rows 39, 40 and 41**: "Check the date. We accept dates such as 31/10/2026." This screenshot does **not** show original date strings; never guess or silently correct dates.
- Traced root UX limitation: `suggestVatDateCorrection` proposes only a few safely recognizable patterns. Other malformed values were surfaced as generic errors but no per-row editing workflow existed.
- `VatImportPreview.dateErrors` now includes exact original date values for rows with no safe suggestion. Dedicated VAT page renders per-row date correction fields and a confirmation dialog. Correction must pass the existing date validator; file source remains unchanged; only preview overrides are used; no expense is imported by this action.
- Manual drafts and overrides are reset on new upload, worksheet change, and business change to avoid cross-source leakage.
- Unit tests cover original date visibility, invalid correction rejection and explicit overrides; widget test verifies cancel preserves block and confirmation unlocks only when the complete row passes.
- **Latest Flutter CI pending**; no production or Supabase migration in this patch. The three source dates and financial reconciliation still require user's independent verification against NEWVAT.xlsx.

## VAT workbook manual acceptance checkpoint — 2026-12-07
- User-provided screenshot of **NEWVAT.xlsx** in the dedicated VAT Expense Report shows **all 67 VAT rows match their totals** after user-confirmed date corrections. Reported totals: before VAT **AED 19,012.81**, VAT **AED 950.64**, including VAT **AED 19,963.45**; aggregate arithmetic reconciles. This is **user-observed preview validation**, not proof of an actual financial import, ledger reconciliation, or tax deductibility.
- Screenshot has **Including VAT** selected as expense basis; user previously tested Before VAT. Do not infer correct tax treatment or import basis. User must confirm accounting treatment and absence of duplicate/overlapping source postings before import.
- GitHub Actions run 47839713083 verified **success** at commit fd8106d8 (preceding this status-only update), including new VAT correction tests; user-specific workbook was not executed by CI.
- Existing original-file storage/review of 67 rows is independent of the dedicated VAT financial import. Financial posting remains unverified and not authorized; no production mutation.
- Milestone 2 stays open for final posting-idempotency/reconciliation and broader source-type testing, and Milestone 1 acceptance is still pending.

## Expense reconciliation guard — 2026-12-07 (synthetic staging only)
- Added `056_vat_import_read_only_preflight.sql` and `057_enforce_vat_overlap_guard.sql`: owner-scoped read-only VAT preflight plus **independent server-side enforcement under business lock**. Compare established expense IDs and flag possible cross-file overlap for different IDs with matching date/currency/vendor/amount/tax. Existing exact-ID replay remains idempotent; conflicts block all posting.
- Added `058_detect_within_file_vat_overlaps.sql`: flag potentially repeated VAT expenses **inside the same incoming batch**, and check description mismatches for repeated external IDs.
- Added `059_expense_import_read_only_preflight.sql` and `060_enforce_standard_expense_overlap_guard.sql`: equivalent read-only preflight and server-enforced lock protection for standard mapped CSV/Excel expense imports. No change to income, quotation, invoice or payment accounting semantics.
- All five additive migrations applied to **BusinessPilot-staging project jebtzfbywaemiwargyxb only**. Production not changed. `NEWVAT.xlsx` was **not** imported as financial expenses.
- Rollback-only, synthetic staging SQL tests **passed**: first import accepted; repeated same batch idempotent; matching different-source ID flagged and blocked; tentative duplicates inside same file blocked; cross-user preflight access denied; actual `authenticated` role owner could preview and unrelated user was denied. No synthetic test records retained. Tests committed to `superbase/tests/057_vat_preflight_replay_overlap_rollback.sql`, `058_vat_infile_duplicate_rollback.sql`, and `060_expense_preflight_replay_rollback.sql`.
- Flutter `ExpenseInsightsPage`: VAT and standard expense import buttons now call **read-only** server preflight before showing confirmation. Fail-closed behavior on unknown/error; display affected row numbers; confirmation explains coverage limitations; original importer separately repeats guard under lock. Tests added in `test/vat_expense_page_test.dart` and `test/expense_insights_page_test.dart`.
- Expense analytics now explicitly state **partial coverage / only posted BusinessPilot expenses**, never comprehensive business spending or profit, with UI assertion.
- Staging state after tests: 5 existing business_expenses, 4 existing expense import batches, 0 VAT detail postings, 1 reviewed dataset, 1 correction batch. These represent pre-existing staging records; do not mutate without owner approval.
- **Important limits:** exact transaction-level reconciliation is still not established for bank/POS/external accounting sources; candidate fingerprints are intentionally conservative and may flag genuine same-day equal-amount purchases. There is **no audited manual overlap-resolution workflow** yet. Never add a blind override to force posting.
- Newest GitHub Actions branch-head CI must pass before code acceptance; manual staging UI walkthrough, source accuracy and date/currency governance remain open; Milestone 1 UX acceptance not yet signed off.

## CI and security follow-up — 2026-12-07
- Verified **both Flutter Actions runs passed** for source commit `87c1b81ced7b34822ccb445cbed9ae5058d80709`, which includes the VAT and standard expense preflight UI changes and their blocking regression tests; see runs 47842838369 and 47842824625. Subsequent commits are SQL test and documentation only; latest branch-head CI may still be running.
- Reconfirmed staging synthetic tests did not increase persisted counts: **5** business expenses, **4** expense import batches, **0** VAT tax detail postings. These are pre-existing staging rows and must not be modified without owner approval.
- Staging advisor continues to warn that leaked-password protection is disabled and 19 signed-in callable `SECURITY DEFINER` functions require security assessment. New owner checks and anonymous EXECUTE denials passed targeted tests, but an independent audit is outstanding.
- **Decision:** Milestone 2 not yet accepted. Require source-level audit/reconciliation of bank/POS/external data, audited manual overlap resolution, representative multi-format customer file QA, and real staging web/device walkthrough, plus Milestone 1 UX acceptance, before merging or production deployment.

## Real-file overlap warning observed — 2026-12-07
- Customer test screenshot shows `Import blocked for review: 1 possible overlaps, 0 conflicting IDs. Affected source rows: 47. Nothing was imported.` This indicates conservative duplicate-check gate is active in the client. The screenshot **does not show whether** the match is another row within this file or a posted BusinessPilot expense. No duplicate verdict can be made from this alone.
- Existing VAT preflight at migration 058 flags both same-file fingerprints (date/currency/vendor/net/VAT/gross) and matching posted expenses. In either case a second same-amount purchase may be legitimate. Never auto-delete, force import or modify source data to pass a match.
- New `superbase/migrations/061_vat_overlap_source_row_evidence.sql` adds `matching_source_row` to same-file candidates; **applied staging only**, tested in rollback-only SQL: row 3 matched row 2, read-only result retained.
- New `lib/features/expenses/expense_overlap_explanations.dart` displays whether a match is same-file or previously posted, with source row linkage when known. `ExpenseInsightsPage` displays that evidence and continues to block posting. Added unit tests in `test/expense_overlap_explanations_test.dart`.
- No financial posting, production changes, or permissions relaxed. Latest Flutter CI for these commits pending; real source record 47 still requires manual comparison of underlying business receipt/invoice and matching candidate. Manual evidence-based resolution workflow is NOT implemented.

## Milestone 2 — Evidence-based same-file VAT reconciliation (2026-12-07)

### Source issue and requirements
- User demonstrated a **real file** where row 47 resembled row 43 (same date, merchant, currency and amounts) and correctly noted that a driver can legitimately buy fuel twice in one day for the same amount.
- Matching descriptive fields are a **possible overlap only**, never proof of a duplicate. Owner must inspect receipts or another supporting reference.
- Production and the real `NEWVAT.xlsx` financial ledger have **not** been altered in this implementation.

### Implementation and commits (isolated branch `feature/049-universal-data-profiling`)
- Migration `062_audited_vat_overlap_decisions.sql`: owner-authorized, immutable, RLS-protected decisions for **only verified same-file candidates**, tied to exact source hash, basis, source/matching row numbers and IDs. Decisions: separate_purchase (receipt/time reference mandatory), confirmed_duplicate, needs_review. No posting on decision save.
- Migration `063_vat_overlap_decision_revision_order.sql`: monotonic audit revision fixes a test-discovered issue where two decisions in one transaction shared a timestamp and the earlier decision could appear newest.
- Migration `064_verified_vat_reconciled_import.sql`: a **separate**, audited reviewed VAT import RPC. Recomputes candidates server-side under tenant lock; refuses cross-file collisions, conflicts, missing or pending decisions, stale source hashes, and unapproved import. Includes validated distinct purchases, excludes confirmed duplicates without altering source data, stores reviewed batch audit, preserves tax breakdowns, enforces idempotency. Core helper resides in `bp_private` with authenticated/anon EXECUTE and schema USAGE denied. Original import endpoint remains strict.
- Migration `065_reviewed_vat_replay_result_contract.sql`: consistent `reconciled:true` flag on idempotent replay.
- Flutter: `vat_overlap_decision_dialog.dart` and `expense_insights_page.dart` now show both matching source rows, require reason and evidence reference for a separate purchase, save an auditable review (not an import), fetch persisted owner decisions, unlock a **separately confirmed** reviewed-import flow only after all same-file pairs are resolved. Cross-file/posting conflicts remain blocked.
- Added `test/vat_expense_page_test.dart` widget scenarios for review-only decisions and two-stage reviewed import confirmation.
- Added reproducible `superbase/tests/065_vat_reconciled_purchases_rollback.sql` for separate purchases, confirmed duplicate exclusion, exact replay, unauthorized access, VAT detail and accounting audit.
- Fixed temporary indeterminate loader during final confirmation in commit `aa836b04` after widget CI identified an animation timeout.

### Staging verification
- Applied `bp_062`, `bp_063`, `bp_064` and `bp_065` to **BusinessPilot-staging** (`jebtzfbywaemiwargyxb`) only.
- Transaction-rolled-back synthetic staging tests PASSED: no decision -> import denied; two genuine same-day purchases -> 2 expense and 2 VAT details; confirmed repeated row -> 1 expense, 1 excluded; exact batch replay -> idempotent; forged candidate/evidence-free decision denied; owner-only audit; same-transaction decisions select correct latest revision.
- Actual `SET LOCAL ROLE authenticated` test PASSED for owner-reviewed import; nonowner could not write a decision.
- Verified via privilege queries: `bp_private` unavailable to authenticated users; private posting helper EXECUTE denied; reviewed public RPC denied to anon; audit tables have RLS.
- Verified staging persisted counts after rollback: 5 existing expenses, 4 existing batches, 0 VAT expense tax postings, 0 overlap decisions, 0 reconciled batches. **No real financial data was posted.**
- Flutter CI: earlier `9c7ebc2f` run had **109 passing, 1 failing** test due to persistent progress indicator during confirmation; `aa836b04` corrected that UX behavior. **Latest post-fix CI requires confirmation before acceptance**.

### Remaining gates
- Manual browser/staging acceptance with *synthetic* duplicates, device-width testing and user-readable error/evidence flow.
- Independently verify source receipts/transaction time for actual row 43 and row 47. No assumption of duplicate/separate status.
- Cross-file, POS, bank and external accounting reconciliation still requires an evidence-based owner workflow; reviewed import deliberately refuses these.
- VAT recoverability/accounting basis must be confirmed by owner; existing security advisor warnings and prior Milestone 1 acceptance remain open.
- Do not mark Milestone 2 complete, merge, or deploy to production until all release gates pass.

## Final code verification watch — 2026-12-07
- A new widget integration test initially failed with `pumpAndSettle timed out` because the reviewed-import confirmation displayed an indeterminate progress indicator behind its dialog. Fixed in `expense_insights_page.dart` commit `aa836b04`: stop loading before opening the confirmation, resume loading only after explicit confirmation.
- Removed deprecated DropdownButtonFormField `value` in new reconciliation dialog (commit `f1bf179b`); use `initialValue` instead.
- Reproducible SQL regression `superbase/tests/065_vat_reconciled_purchases_rollback.sql` executed successfully in staging, covering authentic duplicate exclusion, separate receipt evidence, exact batch replay, VAT details, and owner-only access.
- New UI integration tests committed, awaiting full latest CI green. Staging currently has **zero** persisted audited overlap decisions and **zero** reconciled import batches following synthetic rollbacks. No genuine financial imports occurred.
- Customer manual acceptance must inspect source records 43/47, choose separate only with verifiable receipts/time, and never post the real file without owner authorization. Cross-source overlap resolution still not implemented.

## Local Flutter SDK compatibility fix — 2026-12-07
- User-provided local PowerShell log on `feature/049-universal-data-profiling` shows `flutter analyze` blocked by `DropdownButtonFormField(initialValue: ...)` at `lib/features/expenses/vat_overlap_decision_dialog.dart:74`: named parameter unsupported by user's installed Flutter/Dart SDK (earlier logs show Dart 3.7.2). This single compile error cascaded through multiple widget test loaders; not a database failure.
- Commit `3c79e644`: changed the new dialog to legacy-compatible `value: _selected` without altering decision semantics. Modern GitHub Flutter SDK reported deprecation as info only, but backward compatibility is necessary for local client.
- Commit `cc990f73`: enclosed five reported `if` statements in braces in `expense_insights_page.dart` (lines formerly 312, 316, 338, 350 and 434). No import logic or database migration modified.
- Before these new commits, branch CI at `018b5659` passed with newer Flutter SDK; **latest fix-specific CI and user's local Flutter 3.7.2 analyze/test remain unverified** as of this note. Do not claim full Milestone 2 acceptance or production readiness.
- Next QA: user pulls `feature/049-universal-data-profiling`, runs `flutter analyze`, `flutter test`; confirm output with the installed Flutter version and complete staging UI approval without posting actual customer expenses.

## VAT reconciliation action visibility — 2026-12-07
- User screenshot repeated the safe warning: **1 possible same-file overlap, row 47 resembles row 43**. Nothing was imported. This is expected candidate detection, not a confirmed duplicate.
- UI diagnosis: review action was rendered deeper in `_preview()` while the blocking message appeared above upload card; customers saw no immediate path forward.
- Commit `5f22741f`: moved matching-row **Compare row 47 with row 43** review CTA and separately gated **Review approved import** action into a dedicated card immediately beneath the top message, leaving backend guards intact and avoiding duplicate controls in VAT preview.
- Previous Flutter CI and lint-fix CI passed through `6be8744d`. New action-placement commit needs its own CI and browser-width acceptance. No real business data or production changes.

## URGENT: October VAT workbook date-locale defect — 2026-12-07

### Verified staging facts (read-only investigation)
- User's monthly expense screenshot placed October workbook NEWVAT.xlsx across February, March, May, June, July, August, September, October and November.
- Read-only staging check confirmed NEWVAT.xlsx [Sheet1] posted 67 records (0 skipped). Records identified as VAT worksheet (Sheet1) have 67 unique external IDs: **32 in October (AED 4,823.95), 35 outside October (AED 15,139.50)**. All 67 amount totals equal **AED 19,963.45** including VAT, but this does NOT validate their recorded dates. Other staging expenses and currencies are separate.
- The saved ORIGINAL DATA copy already includes parsed text such as 2026-02-10T00:18:48.000. This is NOT proof of the original Excel cell's display format or underlying date serial. Hypothesis: 02/10/2026 intended as 2 October was interpreted as February 10. Original NEWVAT.xlsx and source date formats must be inspected before any correction.
- **No corrections, deletions or re-imports** of these real posted expenses were performed during this investigation.

### Prevention and analytics safeguards
- New local VAT date-pattern check flags repeated day-of-month across 4+ months and prevents new suspicious VAT imports; never silently swaps dates. Unit tests cover synthetic October swap and genuine dates.
- Staging-only migration bp_066_vat_date_inversion_guard successfully applied after fixing a malformed SQL draft. This blocks suspicious dates during server preflight. Synthetic rollback test passed for incorrect dates rejected and genuine October dates accepted; regression test stored under superbase/tests/066_vat_date_inversion_rollback.sql.
- Staging-only migration bp_067_expense_date_quality_flag successfully applied. Read-only analytics returns date_quality warning for currently affected VAT rows; authenticated owner-scoped test passed. UI displays a clear warning on monthly spending, removes misleading claims of complete records. Flutter widget regression test added.
- Latest branch-head GitHub CI pending; no production merge or deployment.

### Data repair remains explicitly unapproved
- **Do not re-import corrected file**: current external_id incorporates date, making corrected dates look like entirely new expenses and risking double counting.
- Need original XLSX file (not merely screenshots or parsed source copy) and owner-reviewed evidence for original date convention. Build explicit source-row to posted-expense reconciliation with old/new date diff, immutable audit, ownership checks, atomic update, post-write amount and VAT conservation tests, and safe rollback. Do not modify posted financial records without explicit authorization.
- This is an active Milestone 2 blocker; do not advance milestones.

## Milestone 2 — source-aware date review foundation (2026-12-08)
- Continued **only Milestone 2**, on isolated branch `feature/049-universal-data-profiling`; first focus: prevent date ambiguity from silently corrupting VAT expense analytics. Pilot target remains December 20.
- `lib/features/uploads/excel_date_evidence.dart`: XLSX OOXML date-cell evidence reader preserves **raw stored Excel value, cell reference, type and number format** (including custom `numFmt` formats), in memory. This is diagnostic provenance, **not proof** of which calendar date a business intended; no formulas are executed.
- `lib/features/uploads/business_file_reader.dart`: selected VAT worksheets carry `dateEvidence`, separate from the existing cleaned `rows`. CSV, formula-cache and existing accounting parser remain unchanged. Source XLSX bytes are not re-uploaded or stored by this code.
- `lib/features/uploads/vat_reporting_period.dart`: pure validation for owner-declared one-month or multi-month worksheets. An October 2026 declaration rejects February 2026 interpreted dates and identifies row numbers. Never automatically swaps month and day.
- `lib/features/expenses/expense_insights_page.dart`: XLSX VAT preview now requests a reporting-period declaration; single-month imports require valid `YYYY-MM` and every normalized row date in that month. Displays original Excel source cell serial/format examples when present. Both normal and reviewed VAT posting actions are **blocked client-side** until period check passes; previously added server-side inversion guard remains active independently. Date interpretations are not rewritten.
- Tests committed: `test/excel_date_evidence_test.dart` covers original OOXML serial and custom style; `test/vat_reporting_period_test.dart` covers month mismatch, correct month, no declaration, multi-month declaration and invalid month strings.
- **Verification:** earlier branch CI at `8097d066` and `00bb6950` passed; the latest integrated UI/provenance commits and tests require branch-head CI result and manual Flutter 3.7.2 local test before acceptance.
- **No new Supabase migrations, deployments, production changes, posted expense edits or financial imports in this change.** Existing staging 67-row NEWVAT.xlsx expense posting remains under remediation hold because dates are suspect; cannot be fixed without the original XLSX and explicit owner approval.
- **Known limitation:** the declared period is presently a Flutter UI gate; existing server preflight independently blocks its known statistical inversion pattern, but does NOT yet enforce a declared accounting period for arbitrary dates. Mixed-date CSV and general data require further review. Do not mark date intelligence or Milestone 2 complete.
- Next: inspect branch-head Flutter analyzer/tests, investigate client compatibility, verify source-evidence UI with a representative true XLSX, then design server-enforced period/provenance declaration and audited correction of already-posted records only after owner approval.

## Source-aware XLSX date review CI checkpoint — 2026-12-08
- Verified GitHub Actions **passed** both checks for source/test commit `7278704c`: runs `48008623153` and `48008616628`. That commit includes date-evidence reader, VAT worksheet attachment, XLSX period-review UI, read-only original cell evidence display and unit regression tests. The subsequent `0edbe8c4` commit only updated this progress report.
- Target local Flutter SDK (Dart 3.7.2), representative October workbook user acceptance and server-enforced reporting period declarations remain unverified. Do not call the date workflow production-ready.

## Revised platform foundation / F1 — 2026-12-08
- User approved restructuring the long-term BusinessPilot architecture around Data Hub → Data Doctor → approved versions → Trusted Analytics → Automation and Intelligence, using Python/pandas and scalable workers **in later gated milestones**. Quality/reconciliation/tenant isolation remain non-negotiable.
- **Isolated F1 branch:** `feature/foundation-f1-platform-blueprint`, branched from `feature/049-universal-data-profiling`; no merges.
- New `docs/FOUNDATION_MILESTONES.md` defines sequential F1–F7, acceptance and rollback requirements. F1 is a *read-only product structure and premium UI blueprint*, not a new ingestion backend.
- Flutter page `lib/features/home/platform_blueprint_page.dart` previews Data Hub, Data Doctor, Analytics, Automation, and Intelligence using explicit non-live illustrative text. Premium workspace nav exposes **Platform Blueprint**; original upload and accounting flows are unchanged.
- Added 360/768/1280px Flutter widget checks in `test/platform_blueprint_page_test.dart`. GitHub Flutter Actions workflow extended to the isolated branch to obtain CI results. **Latest analyzer/tests pending** until the branch-head workflow completes; manual web/mobile visual acceptance also pending.
- No Python worker, no SQL/storage changes, no production deployment, no genuine accounting changes. The previous 67-row October VAT date anomaly is still held for original-source verification and owner-approved audited repair.
- **Next step remains F1 QA**, not F2. Do not claim F1 passed until GitHub CI and actual UI acceptance are complete. Previous Milestone 1 UX sign-off remains pending; this branch is for the user's revised visual approval.

## Foundation F1 — focused UI and safe code decluttering (2026-12-08)
- Founder-approved product focus: BusinessPilot platform modules are Data Hub → Data Doctor → Approved Data → Analytics, with later Automation and Intelligence. See `docs/FOUNDATION_MILESTONES.md` for sequential F1–F7 gates. F1 is ONLY a read-only design UI foundation and cleanup, not data-engine or Python development.
- Isolated branch: `feature/foundation-f1-platform-blueprint` based on `feature/049-universal-data-profiling`. The old Milestone 1 visual acceptance and Milestone 2 financial reconciliation remain pending; branch must not be merged to production without acceptance.
- Committed `lib/features/home/platform_blueprint_page.dart`, linked via a separate Platform Blueprint nav entry. This preview uses illustrative rows with prominent read-only labeling; no API requests for its samples.
- In `lib/features/uploads/data_upload_center.dart`, removed the two legacy category-choice panels from the DEFAULT first-screen view; existing expense/general data screens remain accessible through **Show existing import tools**, intentionally closed by default. No implemented import capability was destroyed.
- `premium_home_page.dart` now flags the existing date-quality issue when returned by the owner-scoped insights RPC, and no longer describes unverified posted expenses as financially verified. The 67 imported expenses in staging remain unmodified.
- Updated `test/premium_workspace_test.dart` to assert focused default view and gated legacy controls. Existing `test/platform_blueprint_page_test.dart` covers 360px, 768px and 1280px viewports, module switching and read-only behavior. Full F1 branch CI currently in progress; manual browser acceptance remains open.
- Destructive code cleanup is deliberately DEFERRED. LegacyHomePage developer panels and unused paths are deletion candidates, but dependency/route analysis and Flutter + DB security tests must pass before removing code. Do not delete migrations, audit tables, credentials or rollback history merely to declutter UI.
- No Supabase migrations, production deployments, new financial postings or user-data edits were made in F1.

## F1 — mobile heading correction and legacy dashboard removal (2026-12-08)
- Baseline F1 CI run 48027678858 at f00ca733: static analysis step succeeded (52 diagnostics were reported under existing CI policy); 123 Flutter tests passed, 2 failed. Both failures at 360px and 768px expected the Platform Blueprint heading, which was present only in desktop shell. Desktop 1280px test passed.
- Commit e8e434ca: add an actual visible Platform Blueprint heading to the page itself, rather than relax responsive test assertions.
- Reviewed 57 other Dart source/test files in lib and test (including core theme). No runtime or test reference to LegacyHomePage was found; business_gate.dart imports home_page.dart for the active HomePage export. The legacy file's only other public class was LegacyHomePage; its section enum and state were private.
- Commit 6810049c: remove the unreachable 6,478-line legacy dashboard, leaving a two-line stable export facade. No other import, correction, POS, security, migration, or financial logic was deleted. Commit 91938a43 corrects the active shell documentation. Rollback: revert 6810049c and 91938a43 on this feature branch if necessary; original source remains in the predecessor commits and original feature/049-universal-data-profiling branch.
- Latest CI for changes is not yet verified. No production merge/deployment, no database operations and no financial modifications were made. Manual F1 visual approval and original UX acceptance remain open; do not advance to F2 or mark F1 complete.

## F1 local analyzer follow-up — 2026-12-08
- User reported exactly one local analyzer info diagnostic: curly_braces_in_flow_control_structures in excel_date_evidence.dart at 83:61.
- Commit 39b4813d encloses the existing multiline guard's continue statement in braces; condition and data behavior are unchanged. No database operations or new milestone work. Local analyzer rerun and CI at the updated code revision remain pending.

## F1 final verification checkpoint — 2026-12-08
- Latest lint-fix baseline commit 213bbf40: GitHub Actions run 48030644017 completed successfully. Job log confirms **125 tests passed**; static-analysis step succeeded under the existing CI policy, with informational deprecations on the newer CI Flutter SDK. This is not a claim that local Flutter analyzer is clean.
- Commit 931288ca extends responsive widget tests to exercise Automation, Intelligence and returning to Data Hub, as well as the existing Data Doctor and Analytics checks, at 360/768/1280px. New test revision CI pending.
- Final manual acceptance: pull this branch, run flutter analyze and flutter test locally, launch with existing staging configuration; verify Overview, uncluttered Data Workspace, all five read-only Blueprint tabs, settings, mobile/tablet/desktop layout and no live-looking illustrative financial values. Owner must confirm actual UI acceptance. Do not import or alter real expenses during this review.
- F1 remains active; F2 architecture/data contracts blocked until the UI acceptance gate passes. No new schema, financial changes, production deployment or Python service work.

## Revised foundation F2 — architecture & data contracts started (2026-12-08)
- Founder approved the F1 design direction ("design is good but make attractive") and explicitly requested F2. Latest F1 automated checks passed at a0f98b23 (run 48031584130) and expanded module switching tests at 931288ca (run 48031545758). Treat F1 design gate as owner accepted; real-browser responsive walkthrough and latest local analyzer output were not independently supplied, so record residual visual/device QA for pilot. Earlier financial remediation is still outstanding.
- Created isolated branch feature/foundation-f2-data-contracts from F1 commit a0f98b23. No merge or deployment. Only F2 is active.
- Read-only staging schema inspection confirmed existing business_data_sources, spreadsheet_import_jobs, generic upload/review/correction history, canonical sales, expenses/VAT, POS provider structures. Current business_uploaded_datasets stores bounded JSONB parsed rows, not original binary evidence; business_expenses lacks direct source version/row link. Observed owner-scoped SELECT policies for generic uploads/reviews/corrections and expenses. RLS presence alone is not security proof; detailed RPC/ACL/tenant tests remain.
- Commit 4a87a3d0: docs/F2_ARCHITECTURE_AND_CONTRACTS.md documents architecture, schema reuse map, separate job/review/posting/analytics lifecycle, stable source IDs, exact financial decimal strings, provenance and threat model. Added contracts/v1/assessment-batch.schema.json, illustrative fixture, contract_tests/test_assessment_contract.py and dedicated Python contract CI. Contract only specifies an unapproved bounded assessment batch, not production API/worker.
- Founder request for more attractive premium UI captured in F2 requirements; actual UI changes deferred to the relevant module so F2 remains bounded.
- Acceptance pending: contract CI, upload/job lease/manifest/decision/approval/posting/analytics contracts, version and tenant-boundary review. No F3 or F4 implementation, no Python processing service, no database writes or migrations. Existing 67 staging VAT expenses remain untouched and require original workbook evidence plus audited repair approval.

## F2 assessment-contract CI checkpoint — 2026-12-08
- Verified successful Python contract checks at commits 4a87a3d0 and 65dbe478 (runs 48032552011 / 48032679290). Job 147361430034 log reports 13/13 tests passing, including malformed dates, floating-point money payloads, unbound issue/column references, duplicate row/column IDs, missing identity, invalid hashes, unsupported contract versions, excessive batch rows and unauthorized approval field. These are shape/reference contract tests only, not real tenant authorization or worker integration tests.
- Next F2 task: define upload intent, scoped lease and completion manifest; then decision/approval/posting/metric eligibility contracts and independent security review. Do not mark F2 complete. No UI redesign or F3/F4 work performed.

## F2 control-plane contract completion — 2026-12-08
- Commit fd96f243: added contracts/v1/control-plane.schema.json covering upload intent/verified receipt, lease, manifest, correction decision, approval, posting, metric-result envelopes; docs/F2_CONTROL_PLANE_AND_SECURITY.md describes security boundaries, source evidence, lifecycle, reconciliation, idempotency and F3 handoff. Pure Python reference tests in contract_tests, not live application services.
- Commit a95dcec5: strengthened receipt binding to registered upload and intent, exact trusted source row/column inventory checks (not merely totals), and conservative metric eligibility examples for dataset kind, approval, reconciliation, dates, cost and coverage.
- Verified GitHub Actions run 48033996004 at fd96f243: 22/22 Python contract tests passed. Run 48034266749 at a95dcec5: 24/24 passed (job 147366885121). Test logs reviewed. No live RLS, database transaction, Storage, worker or API integration tests performed by this reference suite.
- F2 planned design deliverables and reference tests are complete; ready for founder review/acceptance. F3 has NOT started. Decisions requiring implementation validation: actual storage and queue capabilities, hosting region, scanning/retention/privacy policy, measured resource quotas, session authorization, persistent transactional checks and legacy compatibility. Keep owner-only initial scope. Full threat-control integration and independent security review are pilot gates, not claims of implemented protection. No database changes, deployment, merges or posted financial-record changes.
- Next gated milestone F3: secure unified Data Hub ingestion boundary, private original storage and authenticated upload sessions, durable job/lease registry with retries and cancellation, attractive upload progress/status UI, and tests against staging; design/verify migrations individually. Python processing remains F4; no new financial imports in F3.

## F3.1 — secure upload intent registry (2026-12-08)
- Founder accepted F2 and authorized next step. F2 latest CI run 48034427539 passed; design/reference contracts accepted, not live security guarantees.
- Isolated branch feature/foundation-f3-secure-ingestion created from f93d771f. F3 only; Python F4 remains blocked.
- Read-only project/schema inspection identified BusinessPilot-staging (jebtzfbywaemiwargyxb), PostgreSQL 17, ap-northeast-2 region; no existing Storage bucket or pgmq extension. Existing business_data_sources composite (business_id,id) uniqueness reused; no replacement source registry.
- Draft commit 52132ce7, now recorded under superbase/migrations/20261208100257_bp_f3_01_upload_intent_registry.sql using the actual staging migration ledger timestamp (CLI unavailable in this session). New private bp_ingest.upload_intents table, RLS deny-direct-access, owner-scoped private SECURITY DEFINER reserve_upload with fixed empty search_path, public SECURITY INVOKER bp_reserve_upload_intent wrapper granted only to authenticated. Uses tenant-scoped source FK, business row lock to serialize quota/retries, immutable upload ID and unique business/intent key. Metadata-only: returns reserved/expired, file_bytes_verified=false and processing_enabled=false; no object capability or processing job.
- Conservative provisional staging limits: CSV/XLSX filename + declared media, 1–50 MiB (minimum 1 byte), lowercase SHA256 declaration, 10 active reservations per business, 15-minute expiry. Actual bytes, malware, storage and file contents not verified by this step. Same retry returns same ID; conflict rejects; expired retry never revives. Historical reservations accumulate until controlled retention implemented. Service role cannot directly insert registry rows under verified ACLs.
- Pre-deployment rollback test against two synthetic businesses/authenticated roles returned F3_UPLOAD_INTENT_ROLLBACK_PASS. Confirmed schema absent after rollback, 1 business and 72 expense records unchanged. Applied additive migration bp_f3_01_upload_intent_registry to staging only; migration ledger version 20261208100257. Post-deployment rollback test returned F3_DEPLOYED_ROLLBACK_PASS; registry 0 rows, original 1 business and 72 expenses unchanged. Verified RLS true; anon RPC false, authenticated RPC true; authenticated table SELECT/INSERT false; service_role table INSERT false; public wrapper invoker true. Tests use simulated JWT claims with SQL roles, not real REST sessions or concurrent clients.
- Staging security advisors: intentional RLS enabled/no policy on private registry (direct access denied); preexisting warnings on legacy public SECURITY DEFINER RPCs remain pilot security-review items. Need verify actual Data API exposed schemas, live-session expiry/revocation and actual HTTP tenant isolation before enabling any upload capabilities. No storage bucket created, scan/retention provider not selected, no job queue, no UI modifications, no genuine uploads, no production changes.
- F3.1 staging SQL implementation verified for tested cases; not complete F3. Next F3.2: private object storage + scoped reservation-to-object authorization, immutable bytes and independent verification/quarantine; assess limits, region and retention before real data. Then durable jobs/lease tests, attractive Data Hub and live integration QA. No financial posting or F4 work. Safe disable: revoke public wrapper execution on staging under approval; preserve reservation history. No destructive rollback executed.

## F3.2a — private quarantine transport probe (2026-12-08)
- Verified F3.1 branch CI at c851fd1b passed both Flutter (48035866929) and contract (48035867041) runs. Staging still had 72 expenses, empty upload registry, no existing Storage buckets/policies. Reviewed current Supabase storage docs and changelog (private buckets, policy-based access, SQL bucket creation explicitly documented; never insert/delete storage.objects metadata manually).
- Draft c2b93f72; migration bp_f3_02a_quarantine_probe applied to staging only after successful transactional synthetic policy-helper tests. Actual migration ledger version 20261208105533; source in superbase/migrations/20261208105533_bp_f3_02a_quarantine_probe.sql (recorded using actual migration ledger because CLI unavailable). Pre- and post-deployment rollback tests returned F3_STORAGE_PROBE_POLICY_PASS. Rollback before apply confirmed bucket/RPC absent and expense count unchanged.
- Deployed private bp-f3-probe bucket, max 4096 bytes, declared MIME text/csv, versioning disabled. Authenticated owner-only reservation for a dedicated synthetic source and exact <business>/<upload>/probe.csv path; checks active spreadsheet source, same actor, expiry, declared fixed sample hash/length. Insert-only RLS with restrictive select/update/delete denies and scoped insert/anon deny. Status RPC owner-scoped, exposes only metadata existence and reserved/expired/quarantined_unverified status. file_bytes_verified=false, scan_verified=false, processing_enabled=false always. No worker/job or ledger write.
- IMPORTANT limitation: a client can declare the expected synthetic hash and submit different bytes within the 4096-byte bucket limit. Policy is not byte verification; the probe is intentionally quarantined with no client downloads, no processing. Do not use it for real customer files, production or general ingestion. Current reservation quotas restrict active sessions, not cumulative object retention; disable probe after smoke test and remove synthetic objects using supported Storage API under separate approved cleanup. No object metadata manipulation. Actual bytes/hash/type/scan verification and normal private storage/retention boundary remain F3.2b work.
- Commit b0001d45 added scripts/f3_storage_probe.py, fixed synthetic CSV payload only, staging URL pinned, publishable/anon key only, hidden local login prompt, no credentials printed/sent to ChatGPT. Actual HTTP test checks authenticated reservation/retry, arbitrary path denial, upload, quarantined receipt, duplicate/overwrite and owner/public download denial. One synthetic object and dedicated source/intent remain if test succeeds, for inspection. Requires real staging password session; no second-tenant live session/parallel HTTP tests yet. Do not interpret HTTP smoke test as full security proof.
- Verified Python contract CI run 48044824619: 28/28 offline tests passed (24 existing + 4 probe guards), job 147403152968. Latest Flutter run 48044824611 pending at this checkpoint; unchanged app code. Staging post-deployment catalog verified bucket private, correct size/MIME, 6 expected policies, zero objects/reservations, anonymous prepare denied, 72 expenses unchanged. Security advisor: intentional private table deny-all RLS info and existing legacy public definer/auth warnings; no new exposed definer warning for probe. 
- First genuine user-side gate: run `python scripts/f3_storage_probe.py` from F3 branch, defaults to config/staging.json or prompts for existing local staging JSON path, use existing staging login privately. Report final PASS/FAIL and steps only, no credentials. Stop if any failure; do not rerun repeatedly or use production/real customer files. F3.2 remains incomplete until transport verified and actual bytes + scanning boundary built. F3.3/F3.4/F3.5 and F4 not started. No production changes.

## F3.2a HTTP acceptance and F3.2b reference checkpoint — 2026-12-08
- Founder reported F3_STORAGE_HTTP_PROBE_PASS using separate staging JSON. Independent staging inspection found exactly one private bp-f3-probe object, declared and metadata length 44 bytes, matching reservation path and owner. No probe-linked sales or spreadsheet import jobs; no expenses or expense batches created for that business since reservation. Re-ran repository rollback policy/registry tests; storage returned F3_STORAGE_PROBE_POLICY_PASS, registry completed without exception. SQL role simulation is not a second real HTTP tenant.
- Commits 459ef625 and cc39b0d6 add bounded synthetic CSV verifier reference and four offline test cases. Checks actual input bytes, length, SHA256, exact fixture and trusted scanner callback; scanner errors or non-clean verdicts fail closed. Processing always disabled. No real scanner, Storage download, immutable persisted receipt, general upload, or live server integration is implemented. CI pending. No database changes or production deployments in this checkpoint.
- F3.2b remains active. Next gate: trusted bounded Storage download and actual scanner integration, immutable verified receipt, retention and restore policy. F3.3 jobs, F3.4 UI, F3.5 integration remain pending; F4 blocked. No customer file uploads. Founder requested autonomous work and local testing only when needed.

## F3.2b server-side synthetic inspection — 2026-12-08
- Previous CI at de1d1084 passed contract run 48048501991 and Flutter run 48048502032. Commit 3892fa56 adds bp-f3-inspect-probe staging-only Edge Function; deployed version 1 with verify_jwt=true. Uses live Auth user lookup and owner-scoped status RPC before privileged fixed-bucket download, canonical UUID path, bounded response, SHA256 and exact synthetic fixture comparison. No raw bytes returned, no ledger or receipt writes. Scan and processing flags always false. No real scanner configured. Deployment confirmed but authenticated execution and negative-path tests not yet verified. General uploads remain disabled; F3.3 onward blocked. Production untouched. Changelog markdown unavailable; reviewed official Edge secrets and private downloads documentation.

## F3.2b authenticated inspection checkpoint — 2026-12-08
- Founder ran the read-only inspection script (commit 8ef3686c) and reported F3_SERVER_BYTES_INSPECTION_PASS, unknown upload HTTP 403, malware scan pending and processing disabled. The script's success requires exact expected response flags, unauthenticated and unowned-business denial, and known synthetic fixture inspection. This is owner-reported authenticated runtime evidence, not independent malware scanning or a second live tenant test.
- CI snapshot at 8ef3686c: [{"id":48054891611,"name":"BusinessPilot data contract checks","status":"completed","conclusion":"success"},{"id":48054891726,"name":"BusinessPilot Flutter checks","status":"completed","conclusion":"success"}].
- Actual synthetic byte integrity subgate passed for one existing quarantined object. No persistent receipt, general file acceptance, scanner integration, job queue, or UI yet. No production changes. F3.2b remains active; next implement trusted scanning and immutable receipts. F4 blocked.
