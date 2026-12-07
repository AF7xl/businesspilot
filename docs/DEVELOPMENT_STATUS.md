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
