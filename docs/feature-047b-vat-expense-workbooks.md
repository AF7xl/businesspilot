# Feature 047 — VAT expense workbook compatibility (NEWVAT-like files)

## Customer outcome

An owner uploads a VAT expense Excel report **as it is**, without creating an expense-ID or currency column or replacing simple Excel calculated VAT cells. BusinessPilot recognizes exact headings
`DATE, EXPENSE, WHERE, INV AMT, VAT, TOT AMOUNT`, including extra unused columns, and offers a guided expense import.

This is **not** a general tax-return calculator and does not establish VAT recoverability.

## How it works

1. Select **Data Uploads > Expense records > Choose a file**. Select the original VAT `.xlsx`.
2. Confirm the worksheet if more than one exists.
3. The importer identifies all six VAT columns. Dates support Excel serial numbers, `DD/MM/YYYY`, and `YYYY-MM-DD`, normalized to ISO. If a typo has a plausible unambiguous missing separator, it is **suggested and never automatically applied**; the owner must click to confirm it.
4. Select the currency explicitly (AED, INR, USD, SAR, EUR, GBP). BusinessPilot **never assumes the currency from location**.
5. Choose whether the expense used in spending reports is **including VAT** (gross) or **before VAT** (net). The three VAT components are preserved in either case.
6. Saved numeric formula values in Excel can be read **without executing formulas**. This requires the workbook to contain actual cached results. Any missing/non-numeric formula results are rejected.
7. Validate every row: dates, category, vendor length, net/gross positive, VAT nonnegative, and `net + VAT ≈ gross` within 0.02 units. Any invalid row blocks the entire file.
8. Preview record count and the separate net, VAT and gross totals. Final confirmation shows which accounting amount will be included.
9. On confirmation, the existing owner-only transaction-safe expense import is invoked inside a VAT-specific SQL RPC; a separate owner-only table preserves net/VAT/gross and accounting basis. Duplicate imports do not add the same expense twice.
10. The original financial spending summary remains separate by currency; VAT detail has its own read-only server summary and is not interpreted as a recoverable tax amount.

**Idempotency limitations:** When source records contain no invoice/receipt ID, generated IDs use worksheet, date, category, location/vendor and the occurrence number for repeated descriptions, excluding amounts. Exact repeated files are idempotent, and changed amounts conflict rather than adding new expenses. Reordering unrelated rows is tolerated, but **reordering multiple otherwise identical descriptions may change their identity**, so modified exports must be checked before import. This cannot replace a genuine stable invoice/transaction ID.

## The attached NEWVAT.xlsx (inspected in the current chat)

- `Sheet1` with 67 expense rows and two unused extra columns.
- 134 Excel formula cells, all with saved numeric cached results in the original file.
- Excel serial dates and `DD/MM/YYYY` text dates. **Row 42 has `10/102026`, which needs explicit user confirmation of the suggested `10/10/2026`.**
- File size ~15 KB, within the 1 MB and 100-row feature limits.
- Before VAT total approximately **19,012.81**; VAT approximately **950.64**; including VAT approximately **19,963.45** (rounded to two decimals for display). These are sample-file reconciliation figures, not yet booked in BusinessPilot.
- Source currency is not explicitly specified; user must choose and confirm it.
- Do not upload a copy containing private customer details to the GitHub test repository. Use synthetic fixtures only.

## Tests

- `test/vat_import_test.dart` — header identification, Excel serial dates, DD/MM/YYYY, chosen basis, stable import IDs, invalid totals and currency requirement.
- `test/vat_expense_page_test.dart` — currency selection, preview, cancel and confirmation.
- `superbase/tests/047b_vat_import_rollback.sql` — atomic secure import, idempotent replay, net/VAT/gross preservation, wrong-owner denial and rollback-only synthetic data.
- Existing Feature 047 Excel/CSV parser, general data uploads and financial tests remain enabled.
- Latest Flutter analyze/test must pass on the **exact final commit** before manual sign-off.

## Manual acceptance

1. Update `feature/047-file-upload-center`, run `flutter pub get`, `flutter analyze --no-fatal-infos`, `flutter test`, and launch **Staging**.
2. Select Data Uploads > Expense records. Upload the **original NEWVAT.xlsx**.
3. Expect a VAT Expense Report, 67 rows, no demand for a receipt ID or prefilled currency, and no raw formula-string errors. If cached data is absent, a clear recalculation/save explanation is appropriate. After selecting currency, verify **row 42** is flagged, choose the suggested **10/10/2026** only if it matches the source, and confirm that all 67 rows then validate.
4. Select the actual workbook currency and review both expense amount basis choices. Do not assume VAT reclaimability.
5. Verify the 67-row preview and the three independent amounts against the source: approximately 19,012.81 before VAT, 950.64 VAT, 19,963.45 total.
6. Tap Import then Cancel: no financial write. Confirm only using **synthetic or explicitly approved staging data**, not real customer/private records.
7. Verify first import writes 67 rows, and repeat identical import adds 0. Confirm gross/net accounting choice is recorded; existing unrelated sales are unchanged.
8. Alter a VAT amount without correcting the total: entire upload must be rejected. Change the same source identity's amount while maintaining math: database must reject conflicting source ID rather than double-count.
9. Refresh and reopen. Check expense totals and import history remain accurate, and the original Supabase project remains untouched.
10. Test on mobile widths. Alert, currency chooser, basis, figures and confirmation must be readable.

## Release gate

Do not merge Feature 047 until the Flutter CI, staging database tests and manual Staging VAT workbook test pass. This improves the scope of the **file-first core platform** and does not authorize work on more third-party POS integrations.
