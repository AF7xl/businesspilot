# Step 044C — transaction review end-to-end evidence (staging only)

## Verified 2026-12-05
- Supabase Edge Function logs show successful POST requests to `businesspilot-review-transaction` at **13:59:01 UTC** and **13:59:11 UTC**. These are consistent with the preflight + confirmation flow; request bodies are not present in the logs and should **not** be inferred.
- At **13:59:11.204764 UTC**, an owner-authored audit row records `RACE-001` moving from `pending_review` to `excluded`; the canonical transaction is now `excluded`.
- Read-only SQL assertion `superbase/tests/044C_staging_exclusion_evidence.sql` passed in staging.
- Read-only post-check: 1 approved, 1 excluded, 1 pending; 2 historical audit rows; approved net total AED 40. No permanent transactions created by this review.
- Existing rollback-only SQL in `044B_review_decision_rollback.sql` previously exercised database-level approve/exclude/audit/replay/duplicate and wrong-owner guards. It does **not** substitute for a full authenticated HTTP approval test.
- The remaining pending staging sale is AED 100 and currently has 0 unresolved cross-source candidates under the database overlap rule. It has **not** been approved and must not be approved automatically.

## Gap discovered and fixed
- A possible-duplicate warning is removed when either member of the pair is no longer pending. That made the remaining transaction unreachable via the existing comparison button.
- Added `PendingReviewPanel` to the overview using the existing authenticated, owner-scoped, read-only `businesspilot-reconciliation` preview endpoint.
- Pending review list supports paging and refresh, and invokes the existing preflight → reason → separate confirmation → audited decision flow. No direct canonical table writes.
- Added widget tests in `test/pending_review_panel_test.dart` for loading, review callback/refresh, unexpected non-pending response rejection, and empty-state handling.

## Must pass before PR merge
- [ ] Developer runs `flutter analyze`, `flutter test test/transaction_review_flow_test.dart` and `flutter test test/pending_review_panel_test.dart` on this updated branch.
- [ ] Developer confirms the pending review panel shows the remaining staging pending sale, and the cancel operation makes no writes.
- [ ] Authenticated live HTTP confirmation rejection tests (PR #1) passed with a valid staging user JWT.
- [ ] Controlled live APPROVAL test from Flutter, explicitly confirmed by user after checking the source record. Expected on the **currently observed** staging fixture: approved=2, excluded=1, pending=0, audit count=3 and approved net AED 140 (recheck baseline immediately before action). If data changes, recalculate expectations first.
- [ ] Check updated DB state, audit actor, decision and source isolation after approval; check second attempt is rejected.
- [ ] Confirm no Flutter overflow, repeated actions, or stale data. Review the final diff. Merge only after these checks.

## Environment safety
- Use **BusinessPilot-staging** only. Original Supabase project is untouched.
- No automatic approval or exclusion, no write credentials in repo, no direct table writes from UI.
- This is a draft PR; branch changes are not merged or deployed automatically.
