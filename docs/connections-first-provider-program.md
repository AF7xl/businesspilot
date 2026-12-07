# BusinessPilot — Connections-first integration program

## Non-negotiable product statement

A software name appearing in the catalog is not proof that its API is integrated.
**Connected**, **sync running**, **sync successful**, **current data**, **reviewed data** and **analytics ready** are distinct states. Never display real-time or complete data unless verified.

BusinessPilot targets owners of a single shop, multiple branches and unrelated companies, including retail, services, contracting and online stores. Accounts connect to a **business**, not a user-global database. Branch/store/location identifiers remain source-scoped. Cross-business aggregation is separately authorized and currency-aware.

## Current customer-facing capability (Dec 7 2026)

| Source | Customer path | Evidence and release gate |
|---|---|---|
| Loyverse POS | OAuth connection UI, backend start/callback staged | Staging authorization endpoints deployed; end-to-end login, credential configuration, token refresh, account reconnection and reliable receipt sync not yet signed off |
| Expenses CSV | Manual upload with column mapping, validation and confirmation | Owner-only atomic expense import, duplicate checks, AED/INR-separated insights and rollback SQL tests passed; user acceptance pending |
| Sales CSV | Existing experimental source import | Review existing import and reconciliation tests before promoting into primary UI |
| TallyPrime, Excel, Google Sheets | Export compatible expense data to CSV | No live source synchronization; exported record semantics must be reviewed |
| Zoho Books, QuickBooks Online, Xero, Shopify, WooCommerce, Square, Odoo | Directory, honest 'not available yet' status, integration request | No live connector, no OAuth, no active data sync. API documentation alone is not a BusinessPilot integration |
| Unlisted billing app | Customer gives visible app name, or uses CSV | Owner request captured securely; do not request API/backend secrets from customer |

## Implementation order — complete each provider before marking it available

**Foundation gate across ALL adapters:**
1. Explicit business/source/store scope, owner auth, and read-only permissions where possible.
2. Auth start/callback with CSRF state, token refresh/revocation, reauthorization, secret rotation in encrypted backend storage, never in Flutter.
3. Health check with truthful status and sync freshness; failed sync never silently displays success.
4. Initial historical import and incremental sync with cursor/pagination, rate limits, retries and crash recovery.
5. Normalized rows with original source IDs, refund/cancel semantics, timezones, currency, taxes, discounts, payment allocation and audit lineage.
6. Idempotent replay, late updates, reconciliation against provider counts/totals, duplicate-source conflict review and transaction atomicity.
7. Cross-tenant/branch isolation, rollback/disconnect, and staged sandbox integration tests with actual representative provider fixtures.
8. User manual acceptance routine on mobile and desktop before it becomes a green **Connect** button.

**Recommended provider batches (order subject to observed customer demand and vendor approvals):**
- **Batch A: Reliable import formats** — finish supported CSV sales/expenses/invoices plus Excel workbook input, column-mapping templates, error export and source freshness. This is the widest fallback for unsupported systems, including UAE local billing apps.
- **Batch B: Loyverse POS** — finish complete OAuth + receipt/item/store sync + monitoring, and reconcile against genuine staging fixtures.
- **Batch C: Accounting** — Zoho Books, QuickBooks Online, Xero. Invoice, payment, expense, bill and credit/refund semantics; distinguish billed revenue vs money received. OAuth and organization selection per vendor.
- **Batch D: Commerce** — Shopify, WooCommerce. Orders, refunds, taxes, shipping, gateway fees, multiple locations and currencies; do not confuse gross order value with collected income.
- **Batch E: POS** — Square plus demand-driven regional retail vendors. Explicit stores, exchanges, returns, tips/discounts, payment settlements and stock considerations.
- **Batch F: Local/ERP** — TallyPrime export/import before optional local-connector agent; Odoo per edition/version/API rights; self-hosted systems require separate network, trust and security assessments.
- **Batch G: Spreadsheets in cloud** — Google Sheets and OneDrive Excel with individually authorized scopes, data selection, scheduled sync and revoked-consent handling.

Never build an arbitrary internet URL/API-key connector that blindly receives credentials or fetches server-side arbitrary hosts. Require a reviewed provider adapter or secure upload. No direct database access to customer POS.

## Owner experience (consistent across providers)

**Data Connections → Search for software →** if verified: **Connect [Provider]** and approve in provider's official page; if not verified: **Request this connection** and/or **Upload expense CSV**. Owners do not need to know their SQL database, API, hosting or backend.

The request form is not a credential or OAuth capture form. Stored requests are owner-scoped, rate-limited and deduplicated.

## Verified reference documentation
- Loyverse: https://developer.loyverse.com/docs/
- Zoho Books: https://www.zoho.com/books/api/v3/oauth/
- QuickBooks Online: https://developer.intuit.com/app/developer/qbo/docs/develop/authentication-and-authorization/oauth-2.0
- Xero: https://developer.xero.com/documentation/guides/oauth2/overview
- Shopify: https://shopify.dev/docs/apps/build/authentication-authorization
- WooCommerce: https://developer.woocommerce.com/docs/apis/rest-api/
- Square: https://developer.squareup.com/docs/oauth-api/overview
- Odoo 19: https://www.odoo.com/documentation/19.0/developer/reference/external_api.html
- TallyPrime: https://help.tallysolutions.com/how-to-export-import-entire-data-masters-transactions-to-a-new-company/
- Google Sheets: https://developers.google.com/workspace/sheets/api/reference/rest/v4/spreadsheets/get

## Current testing checklist: provider discovery and request

1. On `feature/045-expense-import-insights`, run `flutter analyze --no-fatal-infos` and `flutter test`.
2. In Staging sign in as an authorized business owner. Open **Data Connections**.
3. Check that **Connect Loyverse** is separate from the provider directory. It must not falsely report connected.
4. Search **Zoho**, **QuickBooks**, **Shopify**, **Square** and **TallyPrime**. See honest availability labels; no fake provider login buttons.
5. For QuickBooks, select **Request this connection**. Expect a saved request message, not an API connection. Click again: disabled locally; duplicate backend requests are also guarded.
6. Search for an unknown provider. Enter its visible name, click **Request my software** and confirm the accepted message; empty names are blocked.
7. Select **Excel or files** and **Upload expense file**. Confirm it navigates to Expense Analysis; the expense CSV test still passes.
8. Test narrow mobile layout, dismiss keyboard, expand technical Advanced tools (hidden by default).
9. Check the same business under a different owner only if you have a safe staging test account: request history must remain tenant-isolated.
10. Verify no financial data changed because software-directory requests are metadata, not transactions.

**Acceptance constraint:** This finishes the discover/request experience, NOT every provider's live integration. Do not merge as a complete all-provider connector release until separate fully tested adapter milestones are delivered.
