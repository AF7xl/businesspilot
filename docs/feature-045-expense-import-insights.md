# BusinessPilot Feature 045 — Expense Data Import & Insights

**Status:** full feature candidate in GitHub PR #3; deployed to Supabase **Staging only**. Awaiting automated Flutter checks and owner acceptance.

## What this complete feature does

Business owners in **retail, services, construction, consultancy and other industries** can upload real expense records in a UTF-8 CSV file, tell BusinessPilot which columns represent expense ID, date, amount, currency and category, preview validation, explicitly confirm an import, and receive **expenditure insights** without POS integration.

**Supported scope:** up to **100 rows per file**, **1 MB maximum**, UTF-8 comma-separated CSV with standard quoting and escaped quotes. Dates are ISO `YYYY-MM-DD`; amounts are positive with a period decimal separator and up to four decimal places. Required fields are stable external expense ID, date, amount, currency, category; supplier and notes are optional. Excel workbooks (`.xlsx`), refunds/credits, taxes, repeated line-item expense aggregation, and automatic arbitrary-schema inference are **not yet supported** by this specific feature. Export an Excel worksheet as UTF-8 CSV first.

### Complete end-to-end workflow
1. **Expense insights** in the app side menu (desktop, mobile and web).
2. **Choose expense CSV** → select local file; parser rejects malformed CSV, invalid quotes/UTF-8, missing column names, nonuniform row widths, files >100 rows.
3. **Map columns** → suggested mapping, manual dropdown corrections; every required field must be mapped exactly once.
4. **Validate all rows** → checks IDs, unique IDs in this file, date format and range, positive decimal amount, currency code, category and text limits. Rejects the entire file if ANY row is invalid, without sending data to the backend.
5. **Preview normalized rows** → sees valid count, first five records, and error guidance.
6. **Explicit Confirm import** → uses a unique batch ID, atomic database RPC, owner check, full backend validation, source receipt ID idempotency, rejects conflicts rather than silently overwriting costs. A previously accepted identical batch replay returns its previous outcome.
7. **Expense insights** → separately displays currency totals, counts, category breakdown, monthly trends and last five imports. Never adds AED+INR together. Does NOT claim to compute net profit without revenue and other costs.
8. **Plain-language expense findings** → identifies the largest spending category as a percentage of each currency's total and flags notable change only between consecutive months, with evidence and completeness warnings. Never claims guaranteed savings.
9. **Refresh insights** → reloads securely, without another import.

### Security and correctness
- `public.business_expenses` and `public.business_expense_import_batches` have RLS; authenticated users may SELECT only rows belonging to businesses they own.
- Ordinary app users cannot INSERT/UPDATE/DELETE these tables directly.
- `import_business_expenses` is a tightly validated, owner-only `SECURITY DEFINER` RPC that locks the business row, validates all rows and commits an entire file atomically. A conflicting existing expense ID or invalid row fails the whole file, leaving existing data untouched.
- `get_business_expense_insights` is read-only, checks the caller owns the business and aggregates by currency.
- Access across businesses is denied, including when a caller supplies a foreign business UUID.
- Dates and identifiers are validated client-side and server-side.
- No automatic email, vendor payment, inventory adjustment, sales update, or expense transaction creation beyond this explicitly confirmed import.
- Failed/uncertain network response: refresh history/totals and investigate before attempting to retry.

## Automated verification
- Staging migration: `superbase/migrations/045_expense_import_insights.sql`
- Rollback-only database regression: `superbase/tests/045_expense_import_rollback.sql`
  - owner imports 2 rows; batch replay returns previously confirmed result
  - same receipt IDs in another batch are skipped, not double-counted
  - changed values for same receipt ID rejected; no overwrite
  - invalid later row rolls back earlier row
  - other-business user denied analytics/import
  - AED 125.50 and INR 20 remain distinct currency totals
  - test left zero persistent synthetic records
- Flutter tests: `test/expense_csv_test.dart` — CSV mapping, quoted fields, duplicated IDs, dates, amounts, UTF-8, row limits and malformed input; `test/expense_insights_page_test.dart` — file selection, cancellation, final confirmation, refresh and rejection before backend; `test/expense_findings_test.dart` — evidence-based category proportions and consecutive-month comparisons.
- GitHub Actions `flutter analyze --no-fatal-infos` and `flutter test` should pass before acceptance. Existing deprecation-only informational diagnostics are nonfatal, actual analyzer errors/warnings are fatal.

## Complete manual acceptance routine (ONE TIME)

**Prerequisites:** Android Studio branch `feature/045-expense-import-insights`, **Staging** Flutter run configuration and login. Original Supabase project must remain untouched.

### A. Install and run
```powershell
git fetch origin
git switch --track origin/feature/045-expense-import-insights
flutter pub get
flutter analyze
flutter test
```
If already on the feature branch, use `git pull --ff-only` instead of `git switch --track`. Both tests must pass; launch Staging in Android Studio. Look for **Expense insights** in the menu.

### B. Happy path: the provided synthetic CSV
Download or copy `docs/samples/feature045-expenses.csv` to a local folder, click **Choose expense CSV**, check seven mappings:
`Expense ID → external_id`, `Expense Date → date`, `Cost → amount`,
`Currency Code → currency`, `Expense Category → category`,
`Supplier → vendor`, `Notes → description`.
Click **Validate all rows**. Expect **3 valid rows**, with sample preview. Click **Import all validated expenses** → **Cancel**. Refresh insights: expected **0 expenses** (on a clean staging fixture).

Repeat and **Confirm import**. On success expect:
- **3 expense records**, 1 completed import
- AED **195.50** (Materials 125.50, Transport 70.00)
- INR **250.00** (Office 250.00), **not merged with AED**
- Three expense categories and month `2026-12` for the respective currencies
- Import history showing the CSV filename, 3 imported, 0 skipped

### C. Idempotency / duplicates
Upload the **same file again** and confirm. Expect **0 new**, **3 skipped**, still 3 total expense records; totals must remain unchanged. A second import history entry is allowed.

Edit a COPY of the file: keep `DEMO-EXP-045-001` but change its amount to 200, then upload and confirm. Expect rejection without modifying existing AED 195.50 total and without creating new records.

### D. All-or-nothing invalid-file test
Make another copy containing one entirely new valid ID plus one invalid negative amount. Run validation. Expected: error on invalid line, **no import button**, and **no newly inserted valid row**.

Try an invalid date `2026-02-30`, blank category, repeated ID, missing required mapped column, malformed quotes, and a file with **101 rows**. All must be blocked before import.

### E. History, reporting and UI behavior
Refresh analytics and navigate away/back. Totals should persist, category and month totals unchanged. On desktop and narrow mobile width, controls should fit without overflow. Close a file picker without selecting a file: no records should be imported.

Logout and log back in; only the owner's business expense reports should appear. If using a second test account, ensure it cannot access the first owner's expense totals; no need to share UUIDs or tokens.

### F. Acceptance questions
- Do the totals and categories match the exact file?
- Can you use the screen without technical knowledge?
- Are errors understandable for an ordinary business owner?
- Does an invalid/conflicting file leave the database unchanged?
- Can you see the same data after reopening on another device with your Staging login?

**Stop and report any unexpected result**. Do not test with private customer spreadsheets or Production. This feature will not be merged until you approve all applicable steps.

## Future boundaries
Feature 045 provides one **complete expense dataset workflow**, not a universal importer for arbitrary files. Future full features will support additional datasets (customers/invoices/projects), Excel workbook support, reusable mapping templates, more granular data quality reports, and cross-dataset intelligence without compromising existing retail ingestion.
