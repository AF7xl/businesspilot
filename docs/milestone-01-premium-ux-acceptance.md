# Milestone 1 — Premium UX & Customer Workspace Foundation

## Release scope

**This milestone changes presentation, navigation, and customer-facing copy, not business calculations.**

### Customer-facing navigation
Only:
1. **Business Overview** — reads existing verified read-only expense insights, shows recorded expense count, per-currency spending and upload activity; never invents sales, profit or a combined multi-currency total.
2. **Data Workspace** — one visual entry point for existing CSV and Excel uploads. Two focus cards: **Expense Records** (including VAT) and **Other Business Data**. Existing validation, duplicate prevention, confirmation and import functions are preserved.
3. **Settings** — business profile and secure sign-out.

Unfinished Sales Analytics, Products, AI Analyst and Reports, POS/API connection switches, raw debug panels and generic synchronization buttons are not included in the owner navigation. Their legacy code remains preserved in `LegacyHomePage`; it is not exposed in the customer workspace. **Hidden does not mean implemented.**

### Design system

- Forest/teal `#245B57`, dark ink `#172C30`, warm ivory `#F7F7F2`, restrained brass `#AC8956`.
- Responsive page width and spacious layouts, quiet shadows, 13–26px rounding, simple professional page titles and understandable instructions.
- Premium gradient intro banners, responsive navigation drawer, active-state navigation, file-type cards, subtle panel transitions.
- Compact review stage indicators, collapsible detailed validation errors, visible confirmation actions and real empty/error states.
- Existing authentication and onboarding inherit the shared styling and have simplified customer copy.

### Screen acceptance criteria

- [ ] Sign-in and account creation are readable and operable on mobile and desktop; validation and sign-out remain usable.
- [ ] Business onboarding remains functional and only collects the information the backend supports.
- [ ] Owner navigation shows only Business Overview, Data Workspace, Settings; no POS/AI fake-live controls, no developer jargon.
- [ ] Desktop sidebar works; phone navigation drawer opens, moves to any page and closes; keyboard and safe-area behavior works.
- [ ] Overview only displays server-verified figures; loading/error/empty states never claim zero or live financial performance where unavailable.
- [ ] Upload choices switch between the existing expense and other-dataset flows, with the correct business ID; all original import confirmation/dedup safeguards remain.
- [ ] Validation detail is expandable; important correction and import actions remain visible.
- [ ] Existing general dataset preview/save/delete dialog is accessible and the source of financial truth is untouched.
- [ ] Review 360px, 430px, 768px, 1280px, 1920px layouts; no clipped text, excessive technical buttons or navigation overflow.
- [ ] Color contrast, keyboard focus, accessible button targets, zoom/text scaling, touch interaction and loading/cancellation are checked.
- [ ] Existing feature integration tests and Supabase RLS/tenant isolation continue to pass.
- [ ] No production database changes and no new schema/migrations.

### Automated tests
- `test/premium_workspace_test.dart`: multi-width owner UI, minimal navigation, correct business, verified figures, refresh/error state, no fake features, sign out.
- All existing CSV, Excel, VAT, expense and general-upload tests remain.
- GitHub Actions: `flutter analyze --no-fatal-infos`, `flutter test`.

### Manual Staging procedure

```powershell
git fetch origin
git switch --track origin/feature/048-premium-ux-foundation
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```
If the branch already exists locally, use `git switch feature/048-premium-ux-foundation` then `git pull --ff-only origin feature/048-premium-ux-foundation`.

Use the **existing Staging** environment. Check login, onboarding (with a disposable staging user if needed), responsive owner navigation, Data Workspace switching, VAT `NEWVAT.xlsx` presentation, expense upload/cancel, general upload/cancel, invalid-file review, settings and sign-out. Do not confirm financial imports with actual customer data without explicit approval.

## Important boundaries

This milestone deliberately **does not build the Universal Data Cleaning Engine**, Google Drive/OneDrive sync, new analytics, the AI assistant, or payment/subscription features. Existing financial correctness/security rules are unchanged. The legacy developer workspace is preserved for engineering, but it should not be considered a supported customer product.

The feature should remain in a **draft pull request** until automated CI and real-device visual/manual acceptance are complete. After Milestone 1 is accepted, and only then, start Milestone 2 (Universal Data Cleaning).
