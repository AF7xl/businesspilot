# BusinessPilot — Feature 047: Data Uploads (CSV & Excel)

## Customer goal

A business owner can provide business data **without connecting any software**.
The owner opens **Data Uploads**, chooses the intended kind of file,
selects a CSV or Excel workbook, reviews the relevant worksheet and rows,
confirms explicitly, and sees the saved result.

This first file-first feature offers two **complete, separate workflows**:

**Expense records** — structured financial import into the existing audited
business expense model, with named-column mapping, full-file validation,
duplicate-ID checks, transactional import, category/month summaries,
currency-separated spending totals, findings, upload history, and refresh.
**Other business data** — safely store unknown customer/project/inventory/
appointment worksheets with no financial interpretation. Show columns,
row counts, missing values and preview; list, refresh and delete datasets.
This is an exploratory data-quality overview, not yet a full analyst for
all possible types. No unverified uploaded records are added to sales,
profit or revenue reports.

### Supported files

- UTF-8 CSV with named headers, standard quoting and comma delimiter.
- Genuine Excel .xlsx workbooks with one or more worksheets. Select a
  worksheet and review its data separately; worksheets are **never**
  silently combined. The workbook decoder may not recognize every
  Excel-specific custom date format; use YYYY-MM-DD for dates.
- Maximum **1 MB** file size, **100 data rows per worksheet**, **40 columns**,
  **15 worksheets**, and 1,000 characters per cell. A larger file needs
  splitting or a future bulk-import feature.
- Password-protected/encrypted Excel workbooks, old .xls, Google Sheets
  direct sync and PDF scans are not supported in this release.
- Do not rely on Excel formulas or macros; export values rather than
  unverified calculated formulas.
- For financial expense imports: unique expense ID, ISO date, positive
  amount with period decimal separator, 3-character currency and category.
  Optional vendor and notes. If fields are unclear, the owner chooses
  the mapping; the system does not invent them.

### UX workflow

1. Sign into the staging business and choose **Data Uploads** in the menu.
2. Choose **Expense records** or **Other business data**.
3. Choose **CSV or Excel**, pick a file on mobile/desktop.
4. If .xlsx has multiple sheets, select the one to use.
5. Review headers, a sample and any validation errors. For expenses,
   correct columns and click **Check my data** until every row is valid.
6. Click **Add these expenses** or **Save this data**, then confirm.
   Cancel causes zero database writes.
7. Review saved expense totals/history or general dataset's missing-cell
   counts. Refresh, navigate away/back and sign in again; data persists.
8. Reupload the same records: expenses skip already-saved external IDs;
   general dataset saves only one copy of identical table contents.
9. General data can be deleted with explicit second confirmation.
   Delete audit metadata is retained; financial sales are not altered.

### Data security

- Both workflows require an authenticated **business owner**.
- Expense backend is unchanged from Feature 045 and continues to use
  atomic validated RPC imports and owner-only expense analytics.
- Generic uploads have new `business_uploaded_datasets` and
  `business_upload_audit` tables, owner-scoped SELECT RLS and **no
  direct authenticated INSERT/UPDATE/DELETE privileges**.
- Generic write/read/delete RPCs enforce ownership on the server and
  accept bounded data shapes. Duplicate content is not stored twice.
- General datasets are **not approved financial transactions** and never
  feed canonical revenue or profit figures.
- Uploaded financial rows are never auto-approved and no integration
  is needed. No provider passwords, database credentials or API keys
  should be present in uploads.
- Secrets, business data and generated sample data must remain in Staging
  during testing; production/original Supabase is untouched.

## Automated verification

- `test/business_file_reader_test.dart`: real two-sheet XLSX, sheet
  selection and expense normalization; CSV parity; corrupt files and limits.
- `test/general_data_page_test.dart`: cancel/confirm/save/history/delete
  and malformed Excel rejection without a backend write.
- Existing expense CSV, expense insights and financial safeguard widget tests.
- Staging rollback-only SQL:
  `superbase/tests/047_generic_upload_rollback.sql`: owner-only import,
  idempotency, missing-cell profile, invalid-row rollback, formula rejection,
  deletion and immutable upload/delete audit, cross-tenant read/write denial.
- GitHub CI runs `flutter analyze --no-fatal-infos` and `flutter test`;
  do not sign off until the latest run on the exact feature SHA passes.

## Full manual acceptance routine

1. Update your local branch:
   ```powershell
   git fetch origin
   git switch --track origin/feature/047-file-upload-center
   flutter pub get
   flutter analyze --no-fatal-infos
   flutter test
   ```
   If the branch already exists locally, use `git switch feature/047-file-upload-center`
   and `git pull --ff-only origin feature/047-file-upload-center`.
2. Run **BusinessPilot Staging**, sign in as the business owner, open
   **Data Uploads**. Confirm **Expense records** and **Other business data**
   are visible, and provider connection switches are not the primary view.
3. In **Expense records**, upload
   `docs/samples/feature045-expenses.csv`.
   Correct mapping if needed. Verify three expense rows, then **Cancel**
   at confirmation. Totals must not change.
4. Confirm the expense CSV import. On a clean staging expense dataset:
   **AED 195.50** (125.50 Materials + 70 Transport), and
   **INR 250.00** (Office), shown **separately**.
5. Reupload the same CSV. Expect **0 new, 3 skipped**, no double count.
   Change an existing expense ID's amount in a copy. Expect rejection,
   unchanged totals. An invalid date or negative amount must block import.
6. Upload the separate provided two-sheet Excel fixture
   `businesspilot_sample_expenses.xlsx` and choose its first sheet.
   Check mapping and financial preview. Confirm on disposable staging data;
   its IDs begin `DEMO-XL-`. Then import the second sheet, checking it
   contributes INR only.
7. Switch to **Other business data** and upload a CSV of nonfinancial
   project/customer/appointment records. Check the preview and
   missing-value counts. **Cancel**; verify nothing saved.
8. Confirm the same generic dataset. It appears under Saved Data Files
   with column/row counts. Refresh and reopen the page to confirm
   persistence. Reupload the same file to verify deduplication.
9. Delete that uploaded generic dataset. **Keep file** must cancel.
   **Delete file** removes it from the list; repeat refresh and check
   that expense/sales financial totals are unchanged.
10. Test an invalid .xlsx, a 101-row CSV, and an old .xls workbook.
    Ensure friendly errors and no backend saves.
11. Test 360px/430px mobile widths plus Windows/desktop view: headings,
    upload buttons, sheet chooser, mapping inputs and confirmations must
    be readable with no overflow. Log out/in, check the same business data.
12. If available, use an independent staging owner account to verify
    the first business's generic data and expenses are not visible.
    Never use actual customer data or production for acceptance.

### Release gate

This is **Feature 047 — File Data Uploads**. Treat it as accepted only
after all CI checks, database regression checks and manual routines pass.
Do not merge Feature 047 ahead of its parent Feature 045. Next core
features can extend supported datasets and advanced analytics **without**
building a new POS integration until a customer requires it.
