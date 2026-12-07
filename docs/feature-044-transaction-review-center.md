# BusinessPilot — Feature 044: Transaction Review Center

## Feature description (staging acceptance candidate)

**Goal:** Give a business owner one safe place to investigate, approve or
exclude imported sales/refunds and inspect the immutable history of those
decisions. Unapproved transactions do **not** contribute to approved analytics.

### User journey
1. **Overview → Pending transaction reviews:** See pending records from any
   imported source, with receipt ID, date, source, amount, and cancellation
   status. Refresh or page through the queue (20 per page).
2. **Overview → Needs attention:** See possible cross-source duplicates.
   Compare both source records side-by-side before making any decision.
3. **Review:** Select one pending record, choose **Approve** or **Exclude**,
   and enter a written reason (12–1000 characters).
4. **Preflight:** The app calls the authenticated
   `businesspilot-review-transaction` Edge Function with `dry_run:true`.
   Any authorization, stale-state or duplicate issue must be resolved before
   an actual decision. The backend checks source overlap again atomically.
5. **Final confirmation:** Only an explicit final click submits
   `dry_run:false` and `confirm:true`. The backend performs an atomic
   transaction state change and writes one audit entry, or rejects the action.
   No canonical financial table is updated directly by Flutter.
6. **Post-decision:** Refresh pending transactions, duplicate alerts,
   approved analytics and review history. On ambiguous network failures,
   inspect state/history before attempting any retry.
7. **Overview → Transaction review history:** See read-only decisions
   ordered newest-first, including receipt, source, amount, historical decision,
   current state, reason, review time and owner-authorized audit metadata.
   History is paginated (20 records) and cannot be edited.

### Data protection
- Review decisions are owner-scoped; database procedure checks ownership,
  pending state and cross-source matching under a business-level lock.
- New `get_business_review_history` RPC is `STABLE`, read-only, and
  `SECURITY DEFINER` with an explicit owner check and fixed search_path.
  Only the authenticated role has EXECUTE privileges; anon/PUBLIC do not.
- History responses omit credentials, token references, private source
  connection information and irrelevant tenants.
- History RPC returns a bounded result (1–50 items, max offset 10,000).
- Cancel has no writes; no automatic approval, exclusion, or rollback on
  error. App does not blindly retry uncertain financial operations.

## Automated checks / evidence

### Previous feature checks
- User reported `flutter analyze` clean and initial review widget tests passed.
- User verified the staged approval/exclusion dialog, cancel and reason input.
- Staging Edge Function logs and owner-authored audit records show real
  `pending_review → excluded` on Dec 5 and
  `pending_review → approved` on Dec 7, 2026.
- Rollback-only SQL review checks passed:
  `superbase/tests/044B_review_decision_rollback.sql`.
- Read-only SQL audit evidence:
  `superbase/tests/044C_staging_exclusion_evidence.sql`
  (fixture-specific; may now fail because the last pending record was approved).

### Current full-feature checks
- Supabase Staging migration
  `superbase/migrations/044_get_business_review_history.sql` applied.
- Owner JWT simulation retrieved all three audit records.
- Wrong-user simulation denied; pagination returns one record with
  `more_available:true`; invalid limit denied.
- `superbase/tests/044D_review_history_authorization.sql` executed against
  Staging; audit count remained 3.
- Flutter widget tests:
  `test/transaction_review_flow_test.dart`,
  `test/pending_review_panel_test.dart`,
  `test/review_history_panel_test.dart`.
- GitHub Actions checks configured at
  `.github/workflows/flutter-checks.yml` to run `flutter pub get`,
  `flutter analyze`, and `flutter test` on branch pushes / PRs.
  Confirm GitHub workflow conclusion before declaring automated tests green.

## Manual acceptance test — perform once, after CI green

**Environment:** GitHub feature branch `feature/044-transaction-review-ui`;
Flutter configured for **BusinessPilot-staging** only. Never connect the
original project for these tests.

1. In Android Studio Terminal run:
   ```powershell
   git pull --ff-only origin feature/044-transaction-review-ui
   flutter pub get
   flutter analyze
   flutter test
   ```
   Expected: analyze has zero errors, all tests pass.
2. Launch BusinessPilot Staging, sign in as the owner, open Overview.
   Expected: **Pending transaction reviews**, **Needs attention**, and
   **Transaction review history** are visible; layout fits desktop/mobile
   without overflow.
3. On the currently verified synthetic fixture, expect **zero pending
   transactions** after the Dec 7 approval. Refresh and verify the
   empty-state message. No Approve/Exclude action should be available for
   completed records. If the fixture changed, investigate rather than
   altering data to match this checklist.
4. In **Transaction review history**, verify three entries, newest first:
   - `RACE-002`: **Approved**, AED 100, Synthetic Test CSV,
     recorded Dec 7, 2026.
   - `RACE-001`: **Excluded**, AED 100, Synthetic Test POS,
     recorded Dec 5, 2026.
   - `RACE-003`: **Approved**, AED 40, Synthetic Test POS,
     recorded Nov 30, 2026.
   All three must show a nonempty reason and device-local review time.
5. Click **Refresh history**; entries should remain unchanged and no
   duplicates appear. Verify pagination controls are disabled when the
   first page has no more results. For >20 future events, use Next and
   Previous and check stable ordering.
6. Open **Needs attention**. Since only completed fixture transactions
   remain, expected: no pending duplicate pairs using the current warning
   rule. This is not evidence that imports are globally duplicate-free.
7. Verify **Sales analytics** approved totals for the fixture: AED 140
   approved net sales (AED 100 + AED 40), with excluded AED 100 not
   counted. Compare against the Staging dashboard and record discrepancies.
8. Verify logout/login again loads history for the same business.
   Optional second-account test: create a separate staging test user and
   ensure they cannot access another business's history. Never try this
   in the original project.
9. **No new financial decision is needed** to pass these tests. For future
   real approval/exclusion testing, use expressly authorized disposable
   staging records with known source evidence and an audit baseline.
   Never approve an uncertain or duplicate transaction just for testing.

## Acceptance conditions

The feature is accepted only when all automated Flutter tests pass,
customer UI checks above pass, displayed analytics match the database, the
history permission tests pass, and the user explicitly accepts this feature.
Do not merge to main or begin the next feature before that point.
