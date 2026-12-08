# Milestone 2 — Staging verification and safe rollback

## Scope and deployment
- GitHub branch: `feature/049-universal-data-profiling`, draft PR #6.
- Staging database only: `BusinessPilot-staging` (project ref `jebtzfbywaemiwargyxb`).
- Applied sequential migrations: `bp_050_universal_dataset_reviews`, `bp_051_universal_dataset_corrections`, `bp_052_revalidate_corrections_from_original`, `bp_053_latest_corrections_in_review_history`.
- **Do not apply these to production until Milestone 1 acceptance, full green CI, authenticated integration tests, customer workflows and rollback approval.**
- The existing uploaded source and canonical accounting tables are preserved. Corrections and all review versions reside in separate immutable tables.

## Staging checks performed
- Rollback-only synthetic CSV test: duplicate row, invalid numeric value, correction to two cells, complete server-side revalidation, idempotent corrections in reordered request, invalid mapping and cross-user access rejected.
- Comma-decimal regression: original `1.234,50` remains `1234.50` after correction replay. Migration 052 ensures validation always starts from original source rows (never already normalized rows).
- Review history regression: counts and issue list reflect the latest versioned correction batch.
- DB privileges checked: RLS enabled on correction table, anonymous EXECUTE denied, authenticated direct INSERT denied. Explicit owner checks inside RPCs.
- Synthetic test transactions rolled back and persisted corrected-review count returned zero after testing.
- Static analyzer and Flutter widget/unit tests run through GitHub Actions. Check the **latest** branch head before declaring green.

## Safe disable / rollback plan (non-destructive)
1. If a serious issue appears, stop further imports by reverting the Flutter feature branch / deploying the previously accepted UI build (with approval).
2. In staging, disable only the new write RPCs with `REVOKE EXECUTE ON FUNCTION public.save_business_dataset_review(uuid,uuid,text,text,jsonb) FROM authenticated;` and `REVOKE EXECUTE ON FUNCTION public.save_business_dataset_corrections(uuid,uuid,jsonb) FROM authenticated;` after reviewing usage. This preserves audit data and original uploads.
3. Revert these restrictions only after remediation, using narrowly scoped `GRANT EXECUTE ... TO authenticated` and rechecking ownership/RLS.
4. **Do not drop review tables or erase customer records as a rollback.** Keep historical snapshots for recovery/audit and obtain explicit approval before any destructive schema migration.
5. Verify read-only original dataset listing still works and the UI clearly reports review unavailability.
6. If the review RPC is broken in an environment, generic upload history must remain visible (covered by Flutter regression test).

## Financial boundary
Reviewed rows and their corrected versions **are not accounting postings**. Quotations, invoices, payments, returns and sales must not be combined or reported as realized revenue without source-specific status, tax, direction, currency and cross-source reconciliation. The current type-specific insights show **only categorical counts** of reviewed rows; money/profit/VAT and longitudinal charts remain blocked.

## Remaining release acceptance
- Date convention + timezone confirmation; explicit currency and amount semantics.
- Financial posting only with owner-confirmed schema, atomic transaction, idempotent source identity and reconciliation.
- Correction UI tested on real devices and staging account, including cancellation and stale access.
- Full authenticated HTTP multi-user RLS, concurrent retry, source version and rollback exercises.
- Representative anonymized messy files including VAT troubleshooting.
- Staging security advisor warnings reviewed; production migration and merge authorized.

## Additional VAT and general expense import safeguards (migrations 056–060)
- Additive migrations `056_vat_import_read_only_preflight.sql`, `057_enforce_vat_overlap_guard.sql`, `058_detect_within_file_vat_overlaps.sql`, `059_expense_import_read_only_preflight.sql`, and `060_enforce_standard_expense_overlap_guard.sql` have been applied **only to staging**. The existing protected import RPCs now recheck overlap risks under the tenant row lock.
- New read-only preflight RPCs `preview_business_vat_expense_import(uuid,jsonb,text)` and `preview_business_expense_import(uuid,jsonb)` report posted-ID matches, possible cross-source overlaps, and possible duplicate rows in a single batch. They do not inspect banks, POS integrations, or external accounting systems; their clean result does NOT establish globally unique business transactions.
- Posting refuses ambiguous matches, including cases that may be legitimate repeat purchases. **Never change an expense's identifier or remove a collision warning just to force a save.** Actual owner-supported reconciliation is required.
- Synthetic rollback-only tests `057_vat_preflight_replay_overlap_rollback.sql`, `058_vat_infile_duplicate_rollback.sql`, `060_expense_preflight_replay_rollback.sql`, and `061_authenticated_role_vat_import_rollback.sql` verify owner execution, repeated import, VAT detail atomicity, and duplicate blocking without persistent test records. Staging direct authenticated role and cross-owner denied execution were also checked.
- If a regression affects posting, **do not revert SQL by dropping tables or rewriting posted rows**. With approval, stop the UI path, and in staging revoke `EXECUTE` on `import_business_vat_expenses(uuid,uuid,text,jsonb,text)` and `import_business_expenses(uuid,uuid,text,jsonb)` from `authenticated` as an emergency non-destructive kill switch. This disables posting for all tenant users, so obtain approval and communicate the outage. Leave read-only inspections available for diagnosis. Restoration requires an accepted patch and fresh authenticated-role and rollback tests.
- Known unresolved security advisor warnings: leaked-password protection disabled in staging and callable owner-checked SECURITY DEFINER functions. Independent audit required before production signoff.

## Reviewed same-file VAT overlap decisions (migrations 062–065)
- Only staging currently includes the decision/audit tables and reviewed import RPC; no production deployment.
- The existing `import_business_vat_expenses` endpoint remains strict. The new `import_business_vat_expenses_reviewed` endpoint requires exact source hash and matching candidate pairs with recorded owner decisions; cross-file overlaps cannot be approved through this path.
- If a serious issue appears, **do not delete decisions or posted rows**. With approval, disable only new reviewed posting in staging:
  `REVOKE EXECUTE ON FUNCTION public.import_business_vat_expenses_reviewed(uuid,uuid,text,jsonb,text) FROM authenticated;`
- This allows owner decision history to remain readable for investigation. Re-enable only after code review, fresh authenticated-role tenant-isolation and full synthetic posting/replay tests:
  `GRANT EXECUTE ON FUNCTION public.import_business_vat_expenses_reviewed(uuid,uuid,text,jsonb,text) TO authenticated;`
- Keep `bp_private.import_business_expenses_approved` inaccessible to anon/authenticated (no schema USAGE and no EXECUTE). A regression in those permissions is a release blocker.
- Do not backfill or change existing posted expenses automatically. Confirmed duplicate exclusions are preserved as source rows plus audited review decisions, not deleted records.
- Any real-data test with `NEWVAT.xlsx` must stop before the final posting confirmation unless the owner separately authorizes the actual import and the VAT basis/source reconciliation have been approved.
