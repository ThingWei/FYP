# Price-source list simplification

Implemented 25 November 2026.

## Result

- Price sources now appear immediately as full-width rows in one bordered list, with subtle dividers and a single heading/Refresh action.
- Desktop rows align source/category, status, last successful update, price count and actions. Narrow screens and enlarged text use stacked rows without fixed text heights or horizontal overflow.
- Removed the nested expansion panel and individual source cards that previously sized themselves to their text and appeared centred at different widths.
- Preserved confirmations, source eligibility, disabled actions, five-second status polling, per-source progress/failures and numbered pagination with 10/20/50 options.
- Removed the entire admin CSV import section, including help, preparation instructions, file selection, template downloads, previews and import confirmation. Removed its unused Flutter methods, state and file-picker imports.
- Saved-price browsing, search, sorting, filters, details and deactivation remain. Deactivation failures now have an explicit error dialog and retained page feedback, rather than depending on the removed import section.

Applied the installed UI/UX Pro Max **Data-Dense Dashboard** reference and Flutter `LayoutBuilder`/linear-layout guidance. Existing RentHub theme, status badges and pagination are reused. No new dependency was introduced.

## Data preservation

No source settings, enabled states, stored prices, model artifacts or database records were changed. Backend import/template/preview endpoints and development tooling remain available; only the admin Flutter feature was removed. The file-picker dependency remains for other upload features.

## Files

- Implementation: `live_price_sources.dart`, `live_pricing_references.dart`.
- Tests: new `pricing_reference_management_test.dart`; updated source, catalogue and inline-help tests.
- Removed `pricing_reference_file_io_test.dart`, whose file-picker/import helpers no longer exist. Backend pricing-reference import tests remain and were executed.

## Verification

| Check | Result |
|---|---|
| Focused pricing/admin/help tests | 41 passed |
| Full Flutter suite | 1,079 passed, 3 skipped |
| Isolated admin-record/pricing API tests | 31 passed |
| Flutter analysis | No issues |
| Admin web build | Passed |
| Responsive renders | 8 passed: 360/390/1024/1440 widths, 1.0/1.5 text scale |
| Deployed artifact fingerprints | Unchanged |

Regression checks include 11-source width consistency, later pages after changing the page size, confirmations/cancellation, disabled setup states, provider failure/progress, no automatic write retries, saved-price deactivation failures, read timeouts and absence of CSV controls. Rendering uses labelled test fixtures; no live source update or enable/disable operation was performed.

Private suite logs: `.data/testing/simple-price-sources-20261125-190615/`. Final copy/render/build logs: `apps/renthub_flutter/.data/simple-price-sources-final*`. Standard JavaScript web output builds; existing WebAssembly/font warnings remain outside this change.

## Visual review

[Earlier centred cards](admin-record-lists/sources-after.png) / [Desktop list](price-source-list/desktop.png) / [Mobile with larger text](price-source-list/mobile-large-text.png)

Inspected the renders and checked that source rows fill the same width, desktop buttons align, long categories wrap, and mobile controls stay readable. A live signed-in browser walkthrough was not performed for this change.

## Commit message

```text
refactor(admin): simplify price sources and remove CSV import UI

- replace centred source cards with responsive full-width list rows
- keep source status, update details and actions consistently aligned
- remove admin CSV upload, template, preview and import controls
- preserve saved-price management and surface deactivation failures
- retain backend import tools, source permissions and existing records
- update regressions and document responsive verification
```
