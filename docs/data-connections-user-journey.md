# BusinessPilot — Data Connections (customer-first)

## What owners see
**Data Connections** is a simple screen. Owners choose **Connect Loyverse** or **Upload expense file**. They are never asked to identify an API, server, database or backend.

### Loyverse: one action
1. Sign in and open **Data Connections**.
2. The connection card reads safe status metadata from the existing owner-scoped Supabase RPC. It shows **Connected**, **Not connected**, **Waiting**, **Disconnected**, or a clear problem state. It does not read tokens in Flutter.
3. If not connected, tap **Connect Loyverse** once. The app calls the authenticated `loyverse-start` Edge Function and validates the returned OAuth URL against the fixed HTTPS Loyverse host/path before opening an external browser.
4. Sign in at **Loyverse** and authorize the requested **read-only** items, receipts and stores access. Do **not** enter Loyverse passwords in BusinessPilot.
5. The Loyverse OAuth callback checks the hashed 10-minute, one-time state; exchanges the short-lived authorization code on the server; checks scopes; and calls the existing atomic database finalizer. Secrets are stored in Supabase Vault.
6. Return to BusinessPilot and tap **Refresh**. The status should become **Connected** only if the real database connection exists. **Connected is not equal to synced**. The card shows the last recorded update, or explicitly says no sync has happened.

### Important staging prerequisites
The following are required before a real Loyverse account can be authorized:
- Developer creates a Loyverse OAuth app (not an owner-facing step), with the appropriate read-only scopes.
- Developer registers this **exact staging callback URL** in Loyverse:
  `https://jebtzfbywaemiwargyxb.supabase.co/functions/v1/loyverse-callback`
- Developer securely adds `LOYVERSE_CLIENT_ID` and `LOYVERSE_CLIENT_SECRET` to **BusinessPilot-staging** Supabase Edge Function secrets (not GitHub, Flutter or this chat). No actual values belong in documentation.
- Deploy `loyverse-start` and `loyverse-callback` to staging. **Both deployed ACTIVE on 2026-12-07.**
- Existing owner-authorization, nonce state and finalization tables/RPCs remain unchanged.
- A separate sales synchronization process needs to be configured and tested. OAuth linking by itself does **not** promise automatic/live sales updates.

**Current verification boundary:** Both edge functions are deployed but live owner-authenticated OAuth has NOT been verified end-to-end. Staging has no connected Loyverse record. Do not describe the integration as ready for real users until its secrets are securely configured and the end-to-end test passes. A missing-server-configuration error is handled gracefully in the UI.

### Other POS, accounting and billing software
An owner may use something other than Loyverse or may not know its name. BusinessPilot must never ask the owner whether the product uses MySQL, API, local server or cloud backend.

**Customer path:**
- Choose **A billing or POS app** if the name is known. Enter its visible app name if available. This is informational only and is not a working integration.
- Choose **Excel or files** to start with a CSV expense export.
- Choose **I am not sure**: inspect the billing screen/logo or receipt header, or ask the installer. Continue with a file in the meantime.

**Integration architecture for expansion:**
1. A source catalog lists verified providers and their supported data types.
2. A provider adapter encapsulates OAuth/API credentials, pagination, rate limits, date/time conventions, store mapping and status.
3. A file adapter handles exports when the product has no supported API. A mapping preview verifies the field meaning, rather than trusting column order.
4. A common source-independent normalized model and data-source lineage prevent double counting and support the same analytics across retailers and services.
5. Unsupported integrations are never presented as if they are connected; owners are guided to an export or told clearly that the provider is not supported yet.
6. Source status has separate **connection**, **last successful sync**, **data freshness** and **review completeness**; no misleading "live" label from merely being authorized.
7. Multi-business permissions and multi-branch mapping are separate from provider account IDs. Never combine businesses or currencies without explicit validated rules.

## Automated tests
- `test/data_connections_panel_test.dart` checks one-button Loyverse start, external URL host validation, connected-state no duplicate connection, fail-closed unknown status, unknown-software file path, and narrow-screen rendering.
- GitHub Actions runs `flutter analyze --no-fatal-infos` and `flutter test`.
- Edge Function compilation/deployment is checked by staging. Deployment alone does not prove OAuth completion or provider permissions.

## Full manual acceptance routine

Run on `feature/045-expense-import-insights` with **Staging** configuration.
```powershell
git pull --ff-only origin feature/045-expense-import-insights
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

1. Open Data Connections on desktop and a phone. Page heading should be **Data Connections**. There should be **one** Connect Loyverse action, not multiple test buttons.
2. Verify `Not connected` or actual backend-reported state and **Refresh**. It must never display Connected without a saved record.
3. Before Loyverse secrets are configured, tap Connect Loyverse: see the truthful service-unavailable guidance; no fake success.
4. After staging secrets and registered callback are configured, use an **authorized disposable staging Loyverse account**. Tap Connect once, allow in the official Loyverse browser page, return and Refresh.
5. Expected only after successful callback: status **Connected**, with last update shown as **Not synced yet** until a real sync completes. Canceling authorization must leave status unchanged.
6. Repeated Connect must not create a second connection. Existing connected account should never show the Connect button.
7. On an unfamiliar app, choose **I am not sure**. Guidance should use simple words, not API/backend terms. Test **A billing or POS app** and **Excel or files** choices.
8. Tap **Upload expense file**. It must open Expense Analysis. Use the saved Feature 045 CSV sample to verify correct AED/INR separate reporting. No provider connection is required.
9. Expand **Advanced tools** only if needed; all existing developer diagnostics must remain available without appearing by default.
10. On mobile at 360px/430px, ensure no clipping, stuck spinner or oversized popup. Log out/in and verify read-only connection status remains consistent.
11. Check security: do not inspect, print or share client secrets, OAuth codes, tokens, Vault values or personal customer transactions. No production account used.

**Release gate:** The UI and read-only status tests can be accepted independently. The **live Loyverse integration remains blocked** until secrets are configured and an approved staging OAuth round trip is successfully tested, followed by separate synchronization verification. Keep this pull request in draft until accepted.
