# BusinessPilot Experience Refresh — Design & Acceptance

## Design direction

**Goal:** A calm, premium, immediately understandable analytics application for non-technical business owners. Minimal steps, readable numbers, no walls of testing jargon.

**Visual identity:** warm off-white backgrounds, deep forest-green/ink navigation and call-to-action elements, understated champagne-gold accents, white surfaces, gentle borders and shadows, 14–20 px rounded corners. Clean typography and consistent button heights.

**Product language:** 
- **Add data** — instead of developer or API terminology
- **Spending** — instead of expense analytics jargon
- **Sales after refunds** — instead of approved net sales
- **Count this sale / Leave it out** — instead of approve/exclude
- **Needs a quick check / Your recent decisions** — instead of reconciliation and audit trail
- **What stands out** — clear observations with evidence, not AI promises
- Actions and hints should usually fit in 1–2 short sentences.

### Updated interfaces

1. **Sign in / create an account:** warmer branded illustration-free hero, cleaner typography, short instructions, consistent forms/buttons; authentication logic preserved.
2. **Business setup:** plain-language industry, currency, country and local-time labels; onboarding workflow unchanged.
3. **App shell:** compact sidebar, softer canvas, consistent buttons, simplified navigation labels and section titles.
4. **Overview:** business-first intro, clearer sales descriptions, gold/forest accent, alerts explained in everyday language.
5. **Add data:** upload expenses immediately. Keep existing POS integrations, CSV preview diagnostics and source tests in **Advanced connections and tools**.
6. **Sales:** default to readable sales overview; original diagnostic/reconciliation controls in **Advanced sales checks**. Transaction review security and financial logic unchanged.
7. **Spending:** complete, progressive three-step experience: select CSV → check columns/rows → add verified expenses and see insights. Clear category/month summaries, import history and numbers in distinct currencies.
8. **Sales review and history:** choose whether a sale counts in reports; review-record text, statuses and reasons remain visible in simple language. Original owner/duplicate/audit safety preserved.
9. **Products/settings:** global visual theme and aligned spacing/forms; technical features remain where functionality is implemented.
10. **Mobile:** responsive cards, readable buttons, horizontal flow where needed, no mandatory horizontal page scrolling.

### Non-negotiable safeguards

No database migrations or RPC changes in the design pass. Preserve approved financial totals, tenant isolation, duplicate protection, final confirmation, immutable audit history and file import idempotency.

## Automated checks

Run these on feature branch `feature/045-expense-import-insights`:
```powershell
git fetch origin
git switch feature/045-expense-import-insights
git pull --ff-only
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Check GitHub Actions on PR #3. The new widget test `test/businesspilot_design_test.dart` verifies theme and expense flow at mobile widths 360px/430px and desktop 1280px.

## Complete visual and usability acceptance checklist

Use **BusinessPilot Staging only**. Avoid real customer data. Confirm each item and note any confusing copy.

**A. Sign in and first steps**
1. Open the app on mobile and desktop. Brand, text and controls should look coordinated; text should not overlap.
2. Toggle between Sign in and Create account, without submitting an unwanted real account. Validate missing/bad email and short password errors; show/hide password, and Cancel/back behavior.
3. If onboarding is available in a test account, read all labels for business type, currency, country and local time. They should make sense without explaining technical jargon.
4. Sign into your existing staging test business. Existing data, business details and navigation must still work.

**B. Navigation and main dashboard**
5. On desktop, the menu should be short and easy to scan. On mobile, open/close the drawer, choose each screen and confirm the drawer closes.
6. On Overview, inspect the headline, sales totals and data-added prompt. Dashboard should not expose API-test buttons by default.
7. On Add data, **Add expenses** should navigate to Spending. Expand **Advanced connections and tools** to confirm the existing POS/CSV developer tools are still available.
8. On Sales, the first thing shown should be readable totals—not technical test buttons. Expand **Advanced sales checks** to confirm developer tools are still reachable.
9. Inspect Needs a quick check and Your recent decisions. Confirm existing transaction data/statuses have not changed.

**C. Expense journey (safe synthetic file)**
10. Go to Spending → Choose a file → pick `docs/samples/feature045-expenses.csv`. Confirm the file name and column fields fit on screen.
11. Check the columns: ID, date, amount, currency and what it was for. Press **Check my data**. See a friendly success message and a simple sample list.
12. Press **Add these expenses**. Confirm the dialog is short and clear. Press Cancel; totals must be unchanged.
13. Confirm import. For a clean Staging account expect AED 195.50 and INR 250.00 **separately**, categories and import history; never combine currencies.
14. Check What stands out. It should use simple terms and explain the source data. Confirm no unsupported claim of net profit or guaranteed savings.
15. Try the same file twice: 0 new/3 skipped. Try a conflicting amount on the same receipt ID: rejected without changing totals.
16. Try a negative amount or invalid date: validation stops the file before import, with an understandable row explanation.

**D. Layout and quality**
17. Test at 360px mobile width, 430px and full desktop. No overflow, cut-off text, impossible-to-press buttons or giant dialogs. Pay attention to 7 mapping fields and longer category names.
18. Verify colors have enough contrast in sunlight / on a typical phone screen; text and important actions are immediately distinguishable.
19. Tap buttons only once; loading states should be visible and duplicate taps blocked while saving. Refresh, navigate away/back and log in again: persisted records remain correct.
20. Ask yourself without technical knowledge: **What did I spend? What matters? What should I check next?** Those answers should be apparent without digging through diagnostics.

## Acceptance

This design pass is ready for customer review only after Flutter analysis and tests are green. **Do not merge PR #3** until the user approves both feature functionality and usability. Report screenshots and exact labels if anything still feels crowded or unclear; finish all fixes inside the same PR before beginning another feature.
