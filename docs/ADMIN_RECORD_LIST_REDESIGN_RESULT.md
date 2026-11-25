# Admin record-list redesign

Implemented 24 November 2026 using the installed UI/UX Pro Max skill. This follow-up replaces the record-list layout from the earlier [admin portal revamp](ADMIN_PANEL_REVAMP_RESULT.md). Existing uncommitted work is preserved.

## Coverage

All 17 registered record collections now share the same management layout:

| Area | Collections |
|---|---|
| Accounts | Users, verification records |
| Marketplace | Listings, bookings, rentals and services |
| Payments and cases | Transactions, disputes, damage-waiver claims |
| Moderation | Safety reports, message reports, reviews |
| Reporting | Activity history, generated reports, report schedules |
| Rewards | Referrals, points history |
| Pricing | Rental-price references |

The dedicated saved-price page also uses the shared record body and toolbar. Source controls and CSV previews use grouped record cards. Inline detail histories, case evidence/activity pages, the admin support inbox and admin notifications use the numbered pagination treatment. Older, unused prototype screens were not redesigned.

## Layout and interaction

- One bordered management surface contains search, filters, results, a fixed desktop column header, scrolling records and pagination.
- Desktop rows use proportional columns and natural text height. Mobile and constrained large-text layouts use labelled cards, with the status and **View details** near the identity.
- Listing identities include their existing protected thumbnail, title and available category. User identities use initials, name and email. Booking/case references appear only when supplied by the record; unavailable context is not invented.
- Rental amounts, participants and dates occupy separate columns rather than a stretched database-style table. User roles no longer repeat the email column.
- Record names and the outlined **View details** action open the existing details or case workspace. Existing moderation actions, confirmations and permissions are retained there.
- The toolbar groups search/clear, applicable status/document filters, labelled sorting, reset, result count and refresh feedback. Changes reset the page; pagination preserves search, filters and sorting.
- Pagination shows the actual record range, total, selected page and 10/20/50 row selector. A bounded set of numbered destinations replaces dots. Previous/next are labelled for accessibility and disabled at boundaries. Single-page results have no navigation buttons.
- Status badges share icon, wording and colour treatment. Positive badge text uses a darker green; warning text remains readable rather than relying on yellow text.
- First-load failure, empty collections, no matching results and refresh failures have distinct feedback. Successful rows remain visible during refresh failure. Existing request-generation/account guards remain in place.
- The CSV section keeps its controls mounted during keyboard navigation. Entire files are still validated before preview/import; changing preview pages never relaxes validation or saves anything.

No renter or Owner layout is changed. Shared inbox, notification and pagination additions are opt-in for the admin entry points; existing marketplace defaults remain unchanged.

## Shared components and files

New `apps/renthub_flutter/lib/features/live/admin_record_list_design.dart` contains:

- `AdminManagementToolbar` and `AdminFilterControl`
- `AdminRecordList`, configurable columns and record rows
- `AdminRecordPagination`
- `AdminRecordFeedback`

`admin_record_widgets.dart` binds those components to existing record state, identities, badges, actions and detail navigation. `AdminPagination` remains a compatibility wrapper; the disconnected old count/size toolbar was removed.

Other implementation files:

- `live_pricing_references.dart`, `live_price_sources.dart`
- `admin_case_workspace.dart`, `admin_messages_page.dart`
- `live_case_inbox.dart`, `live_shared_pages.dart`, `user_record_pagination.dart`
- `live_admin_app.dart` (admin notification entry point)

Tests: new `admin_record_list_design_test.dart`; updated `admin_usability_test.dart`, `catalog_reference_ui_test.dart` and `price_sources_ui_test.dart`. Updated expectations target the new controls while retaining assertions about permissions, confirmations, disabled actions, failures and explicit imports.

## Data access and compatibility

This record-list follow-up adds no API endpoints, schema migration, dependencies, credentials or live record changes. Earlier uncommitted backend workflow fixes remain covered by the previous report.

The dedicated pricing page now reads the existing `/admin/records/pricing-references` envelope for server-side search, status, ordering and pagination. It converts that response into its existing `{items, total}` client shape. Source updates, protected details, import preview, confirmed import and deactivation continue through their existing endpoints.

Main lists continue using bounded `/admin/records/:type` requests. Filtering/counting/order remain server-side. Only complete small arrays, such as CSV preview rows and configured source lists, paginate locally. If a legacy inbox response has no total, admin displays previous/next and a page label without inventing a total.

## Design guidance applied

Consulted `.agents/skills/ui-ux-pro-max/SKILL.md`, the searchable **Data-Dense Dashboard** style, Flutter responsive-layout guidance and UX guidance for mobile tables and no-results states. Applied constraint-based layouts, consistent controls, row highlighting, semantic status labels, large-text support and progressive disclosure through existing details.

The patterns also follow the public documentation consulted during the preceding revamp: [Shopify product-list filtering](https://help.shopify.com/en/manual/products/searching-filtering), [Stripe dashboard search](https://docs.stripe.com/dashboard/search) and [Linear issue properties](https://linear.app/docs/issue-properties-home). No signed-in competitor UI was inspected, and no external branding was copied. RentHub's existing blue-and-white theme, Material icons and typography remain in use.

## Verification

| Check | Result |
|---|---|
| Full Flutter regression | **1,077 passed, 3 skipped** |
| Focused admin list/case/CSV regression before final source-card styling | **121 passed** |
| Admin-record and pricing-reference API contracts | **31 passed** |
| Existing related API regression | **12 passed** |
| Flutter analysis | **No issues** |
| Main web / admin web / Android debug builds | **Passed** |
| Responsive widget renders | **96 passed**, 360/390/1024/1440 widths, 1.5x text |
| Deployed model/report fingerprints | **Unchanged** |

API checks used temporary databases and isolated configuration. No shared accounts, bookings, prices or notifications were created by these checks. The full Flutter run includes the existing renter and Owner regressions. Existing three skips remain skips, not claimed passes.

Private logs are in `.data/testing/ux-enhancement-20261120-223546/` with `admin-record-lists`, `admin-record-lists-final` and `api-record-lists` names. Final render log and harness: `apps/renthub_flutter/.data/admin-record-list-preview.log` and `admin-record-list-preview_test.dart`.

JavaScript web builds succeeded. The build retains existing WebAssembly compatibility and Cupertino font warnings; WebAssembly output was not validated by this task.

## Visual review

Rendered every registered collection, dedicated saved prices, source controls, CSV preview, support inbox and notifications, plus Users/Listings inside the full admin shell. Inspected the desktop and mobile output. Refined mobile action placement, large-text dropdown width and sparse saved-price height after visual inspection.

These images use bounded mock fixtures, not real account records. Missing names/photos in fixtures exercise the fallback UI.

| Earlier listing layout | Redesigned listing layout |
|---|---|
| ![Earlier listings](admin-record-lists/listings-before.png) | ![Redesigned listings](admin-record-lists/listings-after.png) |

[Full admin layout](admin-record-lists/shell-listings.png) / [Mobile listings](admin-record-lists/listings-mobile.png) / [Users](admin-record-lists/users-after.png) / [Saved prices](admin-record-lists/prices-after.png) / [Source controls](admin-record-lists/sources-after.png)

## Remaining manual checks

Reopen the admin application after rebuilding. On the presentation laptop, search a real record, change status/sort, visit a later page, change page size and open its details. Confirm the existing moderation action still requires confirmation and preserves the chosen filters.

No live signed-in browser/device walkthrough, production latency benchmark, screen-reader audit or exhaustive keyboard audit was performed. Automated checks cover CSV keyboard navigation and pagination controls. Very long names wrap/truncate in summaries and remain available in details. Small screens intentionally use scrolling record cards. No model accuracy or financial policy was changed or evaluated by this presentation task.

## Suggested commit message for the current admin changes

```text
feat(admin): modernize record management and case workflows

- unify admin lists with responsive identity rows and management toolbars
- replace dot pagination with ranges, numbered pages and page-size controls
- improve saved-price, source and CSV review layouts
- group navigation and prioritize database-backed attention queues
- add a responsive case workspace and split-view support inbox
- prevent duplicate review transitions and separate private admin notes
- preserve permissions, financial rules and marketplace layouts
- add list, privacy, accessibility and responsive regressions
- document visual comparisons, verification and remaining manual checks
```
