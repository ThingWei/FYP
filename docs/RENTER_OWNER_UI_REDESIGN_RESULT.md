# Renter and Owner interface redesign

Implemented 23 November 2026. The blue-and-white identity, Inter font, existing navigation and business workflows are retained.

## Structural changes

- **Agreements:** replaced stacked framed cards with a continuous, constrained-width document on white. Participant and arrangement facts use a compact two-column mobile / three-column desktop grid instead of a separate container for every field. Appointments place dates and times beside their icons. Charges have a prominent total. Saved terms are expandable; pre-booking terms remain expanded. Acceptance history, supporting-record explanations and expandable blockchain proof remain in the same document flow. Historical missing information and legal disclaimers are retained.
- **Booking requests and renter bookings:** status and amount share the heading; the product, dates and participant form a compact identity row. Repeated full-width Details buttons become secondary text navigation. Payment, countdown, archive/restore and other eligibility rules remain intact. Status shortcuts reuse the existing server-backed filtering and reset pagination through the existing controller; detailed filters and sorting remain available.
- **Owner rental/service orders:** replaced centered, vertically stacked headings with an icon-led management row, status and dates beside the product, and a labelled details arrow. The next required action stays prominent. Removed the repeated supporting-record summary from every order; Agreement still opens the complete record. Service and physical-item actions retain their existing distinctions.
- **Marketplace pages and forms:** introduced a shared, flat `MarketplaceSection` for the live renter/Owner surfaces, replacing repeated framed cards with divided content regions. Existing warning colours and content are preserved. Listing detail cells use section dividers. Product discovery tiles have an image-first, borderless Material treatment; galleries and controls retain their functionality.
- **Payments and communication:** transaction history uses a ledger-style divider/rail rather than individual framed cards. Notifications use an activity-feed treatment; conversation names distinguish unread activity. Existing previews, attachments, read indicators, navigation and pagination remain available.

This is a presentation redesign. No API, schema, payment calculation, model artifact, permission, authentication, rental transition or catalogue-evidence policy changed. No production dependencies or database migrations were added. No administrator-screen source files were modified. Shared appointments and communication components remain shared where the existing application exposes them.

## Skill guidance

Used the installed `ui-ux-pro-max` skill and its local Flutter guidance. Verified recommendations used: constraint-based `LayoutBuilder` layouts, lazy collection builders, accessible interaction feedback, and minimal content hierarchy. The broad design-system result suggested a promotional landing page and a purple palette; those did not fit the requested app or existing branding and were rejected. A narrower style query returned Minimalism & Swiss Style; its content hierarchy and reduced decoration were adapted to Material and RentHub's existing rounded controls. The targeted disclosure query did not return a verified relevant database match after retry; disclosure follows the skill's explicit Quick Reference forms guidance instead.

## Files

Changed live components: `live_agreement.dart`, `live_appointments.dart`, `live_booking_charges.dart`, `live_booking_filters.dart`, `live_booking_summary.dart`, `live_listing_collection.dart`, `live_listing_gallery.dart`, `live_owner_shell.dart`, `live_renter_shell.dart`, and `live_shared_pages.dart`.

Added `marketplace_section.dart`. Added `test/marketplace_redesign_test.dart`; updated the historical-agreement test to open the deliberately collapsed terms before checking its missing-terms explanation.

## Visual verification

Rendered 32 mocked states: agreements, Owner orders, booking summaries, listing management, discovery, item details, Messages and case inboxes at **360 / 390 / 1024 / 1440** logical pixels, with **1.5× text**. No render exceptions remained. Inspected mobile and desktop PNGs. Found and corrected invisible Material ink feedback under the initial flat-section implementation. Compared the saved earlier agreement render against the new document layout: the participant block is considerably shorter and financial information is reached sooner.

Illustrative mocked-data screenshots, not captures of a live account:

| Earlier agreement | Redesigned agreement |
|---|---|
| ![Earlier agreement](ui-redesign/agreement-before.png) | ![Redesigned agreement](ui-redesign/agreement-after.png) |

[Owner orders preview](ui-redesign/owner-orders-after.png)

Additional renders and the private renderer are under `apps/renthub_flutter/.data/redesign-previews/` and `.data/redesign-preview_test.dart`. These are local QA artifacts. Unavailable states in fixture screenshots reflect mocked responses; they do not establish a live service failure.

## Automated verification

- Flutter static analysis: **no issues**.
- Existing full Flutter regression run: **1,024 passed, 3 skipped**; five new responsive/disclosure tests also passed. Final combined run recorded below.
- Main web, administrator web compatibility build and Android debug build: **passed**.
- Focused isolated API compatibility checks: **12 passed**. Backend source was unchanged, so no new full backend evaluation is claimed.
- Model/report fingerprints: unchanged. `git diff --check`: passed.
- Final combined Flutter run: **1,029 passed, 3 skipped**, including the five new responsive/disclosure cases.

Private logs: `.data/testing/ux-enhancement-20261120-223546/`, `redesign-handoff` for the combined tests, `redesign-checked` for builds, and `apps/renthub_flutter/.data/redesign-analysis-final.log` for final clean analysis.

## Manual acceptance and limits

On the presentation phone, check discovery → listing → checkout → agreement; expand terms and blockchain proof; return with selected values preserved. As Owner, filter requests, open details, submit handover and inspect the next action. Check Messages, notification navigation and listing editing. Existing automated lifecycle tests are separate from this visual walkthrough.

No physical-device, screen-reader, keyboard traversal, landscape, offline-network or measured-performance walkthrough was completed during this task. These remain manual acceptance checks. Screenshots use fixtures and do not demonstrate real payment, market accuracy or live rental completion. Desktop forms remain constrained; the design does not introduce new business capabilities.

## Commit message

```text
feat(ui): redesign renter and Owner marketplace layouts

- turn rental agreements into compact document layouts with grouped facts
- reorganize booking and order records around status, item and next action
- add booking-status shortcuts using existing server filters
- replace repeated framed cards with shared divided marketplace sections
- refine discovery tiles, payment ledgers and communication feeds
- preserve terms, blockchain proof and all rental/payment workflows
- add responsive interaction tests and before/after visual documentation
```
