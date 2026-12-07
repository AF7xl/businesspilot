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
