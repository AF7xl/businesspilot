# Milestone 2 — Universal Data Cleaning and Analysis Engine

**Status:** In progress; first conservative classifier and profile preview committed. Not production-ready or accepted.

## Non-negotiable behavior

BusinessPilot accepts heterogeneous business datasets, not merely sales/expenses. A single workbook can include unrelated sheets. Each sheet is classified independently. Unknown and conflicting data remains **unknown**, never coerced to a sales or expense ledger. Header-based guesses are suggestions, not verified financial meaning. Original bytes/values must be kept retrievable and source provenance preserved. Data analysis is limited to facts supported by the actual uploaded fields, owner-confirmed semantics and trusted calculation rules.

## Dataset families

- Sales/receipts and sales line-items (realized, refunded, voided, pending distinguished)
- Expenses/bills/vendor purchases (gross/net/tax, credits, approved/draft)
- Estimates/quotations/proposals (pipeline, acceptance rate, **never booked as revenue**)
- Invoices/accounts receivable (issued/paid/overdue, not automatically sales or cash)
- Payments/cash/bank settlements (separate from invoicing and sales to prevent double-counting)
- Returns/refunds/credit notes
- Inventory, stock movements, product catalog and reorder levels
- Supplier purchase orders, purchase bills, procurement
- Customers/leads, projects/jobs, staff/attendance and other operational tables
- Unknown/custom datasets; meaningful non-financial counts and completeness only

## Required processing contract

1. **Intake:** CSV/XLSX and ultimately cloud files/POS APIs; file size and decompression limits; safe formula handling; file/sheet origin, timestamps, hashes, organization ownership.
2. **Identify:** deterministic header signals + document/sheet metadata; independent confidence; conflicting categories go to unknown. Never make financial classifications merely from generic Date/Amount/Status headings.
3. **Mapping:** user explicitly chooses record type and maps actual columns to semantic fields. Store versioned mappings per source, currency, timezone, locale, day/month order, accounting sign convention and status rules. Show per-field examples before approval.
4. **Normalization:** non-destructive normalized output plus raw value and correction reason. Parse dates, decimal/thousand separators, tax, discounts and amounts with confirmed locale. Reject ambiguous or invalid conversions, don't quietly assume an exchange rate.
5. **Validation:** per-row error catalog, nulls, wrong types, impossible totals, invalid currency, duplicate external IDs and exact duplicates. Separate warnings from hard errors; preview accepted/rejected/quarantined counts; show corrections before saving.
6. **Persistence:** org-scoped staging/quarantine, owner-approved atomic import, immutable original and mapping snapshots, durable error history, idempotent hashes and source-specific uniqueness, isolated jobs and replay-safe retries. Supabase RLS/ACL and function EXECUTE grants must be verified in staging with cross-org tests.
7. **Reconciliation:** relate invoice/payment/sale/refund/credit note records without adding them together; explicit match decisions, evidence and audit; no duplicate accounting across CSV and POS.
8. **Analysis eligibility:** unlock only evidence-backed KPI groups. Counts, missingness, and safe distributions can work for unknown tables; financial metrics require confirmed mappings, valid currency/status and reconciliation. Date trends require verified date semantics and timezone; profitability requires cost basis and compatible sales.
9. **UI:** one upload entry, data-type suggestion + confirmation, interactive mapping/cleaning preview, actionable error corrections, quality score *with clearly documented denominator*, import history and freshness, analytics pages only when data supports them.
10. **Automated operations:** future Drive/OneDrive scheduled ingestion with permission minimization, retries, credential rotation, change detection, audit, alerts; not a prerequisite for a safe manual pilot.

## First implementation, branch feature/049-universal-data-profiling

- `lib/features/uploads/universal_data_assessment.dart`: conservative local table classifier, recognized column roles, completeness, strict unambiguous numeric flagging, exact duplicate-row review, analysis eligibility/blocks.
- `lib/features/uploads/general_data_page.dart`: displays detected category, confidence caution, safe analysis, blocked financial analyses and review issues before storing.
- `test/universal_data_assessment_test.dart`: ambiguity, quotations, expenses, duplicates, and non-financial categories.
- Existing generic upload saver, Supabase security, financial canonical tables and production database remain unchanged. **The initial implementation is a local preview, not yet durable normalized analytics.**

## Release gates still open

- [ ] Milestone 1 premium UX accepted (its documented acceptance checklist remains open).
- [ ] Data family coverage expanded and confirmed via real anonymized sample files from different businesses.
- [ ] Explicit mapping UI, saved source/mapping versions and correction workflow.
- [ ] Locale normalization with error visibility, no silent transformations.
- [ ] Safe staging/review pipeline and atomic persistence for approved normalized records.
- [ ] Tenant isolation, unauthorized RPC, duplicate replay, concurrent retry and rollback tests pass in staging.
- [ ] Cross-source reconciliation and financial analytics verified against independent golden fixtures.
- [ ] Dataset-specific interactive dashboards and disabled/unsupported KPI explanations.
- [ ] Full Flutter analyze/test CI green, responsive UI and customer acceptance.
- [ ] Only then consider a production migration and customer pilot.

**Scope decision:** Do not deploy a generic function that automatically turns arbitrary spreadsheets into financial postings. Unknown is a legitimate and safe output.

## VAT importer investigation — 2026-12-07

- User screenshot showed **20 VAT validation messages** and no import button. Existing `prepareVatExpenses` deliberately blocks every row when any error occurs; it validates DATE, EXPENSE, WHERE, INV AMT, VAT and TOT AMOUNT and checks arithmetic consistency. Error collection is capped at 20, so 20 displayed items do **not** prove only 20 underlying invalid rows.
- The new universal classifier currently lives in `GeneralDataPage`; existing expense/VAT posting was *not* replaced. This is not evidence of a production regression.
- UX improvement committed: expand VAT error details by default (`expense_insights_page.dart`). This is presentation only; does not bypass financial validation.
- **Pending:** actual row-level error messages or anonymized workbook, Flutter analyze/test, VAT workbook staging test, diagnosis/fix if valid financial records are incorrectly rejected. Do not post partial or unverified figures.

## Next safe slice — user-confirmed mapping and reversible cleanup preview (2026-12-07)

**GitHub branch:** `feature/049-universal-data-profiling`, draft PR #6. The prior VAT screenshot root cause remains unknown until row errors/anonymized source are reviewed; no VAT validation was bypassed.

- `lib/features/uploads/universal_data_mapping.dart`: human-selected column roles and dot/comma decimal conventions, strict grouped numeric preview, row/column errors, non-destructive source preservation. Does not change source files or post financial data.
- `lib/features/uploads/general_data_page.dart`: user picks record category and checks column roles; sees proposed cleanup count, invalid-row details, first-five-row changed values. Controls are preview-only and are **not persisted** with generic datasets. The Save button explicitly saves **original, uncleaned** data through the previously authorized generic storage function.
- `test/universal_data_mapping_test.dart`: tests reversible changes, decimal conventions, invalid grouping, date preservation, and conflicting mapping rejection.
- CI workflow extended to run Flutter checks for this feature branch. See GitHub Actions; **do not mark verified until result is green**.
- Supabase migrations, live credentials, production rows, and existing VAT financial validation have not been changed.

### Still required before actual cleaning/import

- Persist owner-confirmed mappings and source versions with protected RLS and auditable schema migrations, independently tested in staging.
- Date format/timezone and status semantics, money precision/rounding, negative/credit amount rules, and source-specific identity checks.
- Row-level quarantine and corrections, atomic normalized import, idempotency, cross-source reconciliation and complete integration/UI tests.
- Complete Milestone 1 open acceptance tasks and independent review before milestone closure.

## Verification update — 2026-12-07

- User reported local test commands **PASS** following correction of legacy Save button assertions in `test/general_data_page_test.dart`.
- Independently verified GitHub Actions run [47819458577](https://github.com/AF7xl/businesspilot/actions/runs/47819458577) **success** on commit `a96ce675cbca2b5a652f87a8d2e1fe7236eb36a5` (Flutter static analysis and widget/unit tests).
- The first mapping and cleaning **preview** is now verified at automated-test level, not at staging/end-to-end level. The cleanup preview does not persist confirmed mappings or cleaned financial rows.
- Remaining blockers: earlier Milestone 1 manual acceptance, VAT workbook row-level diagnosis, backend mapping persistence/RLS, safe normalized ingestion and cross-source financial reconciliation.
- Next safe step: implement versioned, explicitly confirmed mappings and staging-only persistence with tenant isolation and idempotency tests; no production data modification without review.
