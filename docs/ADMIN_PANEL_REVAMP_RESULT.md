# Admin portal revamp

Implemented 24 November 2026. RentHub's blue-and-white identity, Inter typography, ten navigation destinations and existing moderation/financial rules are retained.

The subsequent [record-list redesign](ADMIN_RECORD_LIST_REDESIGN_RESULT.md) replaces the table, toolbar and pagination presentation described here and contains the latest screenshots and regression results.

## Coverage and structure

| Area | Implemented result |
|---|---|
| Navigation | Grouped sidebar, active destinations, workspace breadcrumb, Messages, notifications and administrator profile access. Responsive drawer on narrow screens. |
| Dashboard | Attention queue before statistics, responsive KPI grid, direct management links and existing booking/payout charts. Added database-derived active-listing, new-dispute and active-dispute counts. Missing data remains unavailable. |
| Users and verification | Shared management heading, search/status controls, server sorting, accurate pagination and existing accessible detail/verification dialogs. Confirmation and reason requirements retained. |
| Listings | Thumbnail/name identity in desktop tables and mobile rows, contextual summaries, existing moderation, AI photo review and protected document access. |
| Bookings and transactions | Participant/rental context, readable dates/statuses, stable newest-first history and optional oldest-first ordering. Agreement/refund access remains unchanged. |
| Disputes and claims | Desktop overview with a separate workflow column; mobile investigation/decision tabs; current-stage-aware actions, private note saving, existing evidence, held-balance and claim decisions. Saved participant roles are shown where available; missing legacy roles are not invented. |
| Messaging | Desktop list/conversation split view and mobile conversation navigation. Search, unread counts, attachments, sender roles, timestamps and case links use the existing messaging store and protected loaders. Selection/search reset across accounts. |
| Notifications | Existing activity-feed and unread infrastructure retained. Canonical review updates, safe historical projections and existing authorized case links are used; no parallel notification system was introduced. |
| Other admin collections | Shared headings, filtering, sorting, pagination and detail components apply to reports, reviews, audit logs and the other registered record types. Existing platform settings, price-source controls and scheduled-task workflows remain available. |

The renter and Owner screen layouts were not redesigned. Shared case inbox additions are opt-in for the admin view; shared controller query additions preserve existing defaults. Participant-facing backend changes are privacy fixes, not a new rental workflow.

## Workflow and privacy fixes

**Root cause:** selecting the current review status previously saved the dispute again, appended another audit row and notified participants with the administrator's note. The dropdown also continued offering that current stage. The public case feed concatenated private audit notes into system messages.

- Identical review retries now return without another audit event or notification. Selecting the current stage with different text returns `409 DISPUTE_ALREADY_IN_STATUS`; it is not a note-edit operation.
- The UI omits the persisted stage from review actions and refreshes fresh case/balance data before confirmation. Existing busy guards, confirmations, draft preservation and stale-case checks remain in place.
- **Save internal note** records an investigation note without changing status or publishing a public update. Matching retries are idempotent. The private audit history remains available to authorized administrators.
- Review and private-note writes check fresh active administrator membership, including after a stale role claim. Participant and revoked-role attempts are rejected.
- Review notes are excluded from normal dispute JSON. Admin case/detail projections explicitly retain authorized access. Decision notes remain shared and are labelled separately.
- Public system updates use neutral wording. Historical public event projection collapses consecutive repeated-stage audit writes while preserving real stage changes, human messages and the complete private audit store. No audit rows were deleted.
- Older review notification bodies receive a safe read-time projection; stored history is not rewritten. New review notifications use neutral text.

Evidence instructions should be sent in the case conversation. The action form explains that review notes stay private. Resolution, remaining-held-fund allocation, refund and damage-waiver funding policies are unchanged.

## Interfaces and storage

- `PATCH /api/v1/disputes/:id/internal-note` accepts `{ "note": "..." }`; administrator-only, validated length, existing case lock/audit mechanism, closed-case restrictions. It does not send a public notification or change money/status.
- `GET /api/v1/admin/records/:type?sort=newest|oldest` sorts on the server before pagination, with stable ID tie-breaking and validated values.
- `GET /api/v1/messages/cases?search=...` performs bounded, literal, authorized inbox search before counting/pagination. It searches case reference, product and participant names.
- Dashboard summary adds `activeListings`, `openDisputes` and `activeDisputes`. New disputes include open/awaiting-response cases. Case detail adds available `reviewStatuses` metadata.
- Listing summaries add approved photo/category fields; case summaries add saved participant context. No arbitrary collection access or new account privilege is introduced.

No database migration, bulk cleanup, environment/credential change, production dependency, payment relabelling or model replacement was performed. Historical milestone projection uses MongoDB window aggregation and requires MongoDB 5.0 or later; it was exercised by isolated integration tests.

## Design references

Used the installed `ui-ux-pro-max` skill, its **Data-Dense Dashboard** reference and Flutter constraint-based layout guidance. The broad generator's promotional/glass recommendation did not fit the brief and was rejected. Its suggested replacement font and extra accent palette were not adopted.

Public documentation informed patterns; no signed-in competitor interfaces were inspected:

- Record search and management filters: [Stripe Dashboard search](https://docs.stripe.com/dashboard/search), [Shopify product-list filtering](https://help.shopify.com/en/manual/products/searching-filtering).
- Case stages and properties: [Linear issue properties](https://linear.app/docs/issue-properties-home).
- List/conversation workspace and inbox search: [Intercom Inbox explained](https://www.intercom.com/help/en/articles/6258745-the-inbox-explained), [Intercom Inbox search and filter](https://www.intercom.com/help/en/articles/6516006-help-desk-search-and-filter/).
- Reservation information and existing Flutter controls: [Airbnb reservation details](https://www.airbnb.com/help/article/4116), [Material Design for Flutter](https://docs.flutter.dev/ui/design/material). The direct Material foundation page was unavailable, so the local skill and Flutter documentation supplied implementation guidance.

## Modified components

Frontend: `live_admin_app.dart`, `admin_record_widgets.dart`, `admin_record_models.dart`, `admin_case_workspace.dart`; new `admin_design.dart` and `admin_messages_page.dart`. Shared `live_case_inbox.dart` and `live_renthub_controller.dart` add opt-in search/selection and account guards. The existing chat, notification and protected-photo components are reused.

Backend: admin record/case services; case inbox routes/service; notification serialization; dispute service/controller/routes/validation/model and public case-event projection.

Tests: new `admin_revamp_test.dart`; expanded `dispute_chat.test.js`; existing case-workspace tests now target the explicit shared-decision label while retaining settlement and stale-balance assertions.

## Verification

| Check | Result |
|---|---|
| Full API regression | **873 passed, 3 skipped** |
| Final focused API security/workflow suites | **84 passed** |
| Full Flutter regression | **1,035 passed, 3 skipped** |
| Final case/inbox interaction checks | **13 passed** |
| Flutter analysis | **No issues** |
| Main web, admin web, Android debug | **Passed** |
| Responsive rendered states | **40 passed** at 360/390/1024/1440 pixels, 1.5x text |
| Diff whitespace / model-report fingerprints | **Passed / unchanged** |

API suites used temporary databases, test authentication and disabled external delivery integrations. Full API execution used Node's `--test-force-exit` option for the previously documented lingering test-process handle. No shared marketplace records or real messages were created by the tests.

The JavaScript web build succeeded. Flutter also reported an existing `socket_io_common` WebAssembly compatibility warning and a Cupertino font-asset warning; WebAssembly output was not validated by this task.

Private logs: `.data/testing/ux-enhancement-20261120-223546/`, with `admin-revamp-handoff`, `admin-revamp-security` and `admin-revamp-verified` names. Final copy checks and admin build are under `apps/renthub_flutter/.data/admin-revamp-final-*`. Renderer: `.data/admin-revamp-preview_test.dart`; images: `.data/admin-revamp-previews/` under the Flutter app.

## Visual evidence

These are mocked-data widget renders, not screenshots of real marketplace activity. Compared the earlier dashboard against the redesigned shell/grid/attention queue, then inspected desktop and mobile tables, investigation, decisions, messaging and notifications. Refined toolbar placement, mobile attention priority, and long private/shared form labels after inspection. Material interactions and large-text layouts were checked without disabling system text scaling.

| Earlier dashboard | Redesigned dashboard |
|---|---|
| ![Earlier dashboard](admin-ui-revamp/dashboard-before.png) | ![Redesigned dashboard](admin-ui-revamp/dashboard-after.png) |

[Case workspace](admin-ui-revamp/case-after.png) · [Support inbox](admin-ui-revamp/messages-after.png) · [User table](admin-ui-revamp/users-after.png) · [Mobile decisions](admin-ui-revamp/actions-mobile.png)

## Manual handoff and limitations

1. Restart the API and reopen the admin build. Check the attention counts against records; use each management link.
2. Search/filter/sort a later page of Users, Listings, Bookings and Disputes; open details, perform a permitted action and confirm the filters persist.
3. Start a review once, retry the identical request, and verify one public milestone/notification set. Save an internal note; verify its private activity entry and absence from participant messages/notifications.
4. Request evidence, send the actual instructions in Messages, and switch conversations in the split inbox. Check unread badges and case links with a second account.
5. Verify claims/refunds against the existing remaining-held balance and funding rules. Confirm an ordinary or revoked-role account cannot perform admin actions.

No live multi-account browser walkthrough, screen-reader/keyboard audit, push/email delivery check, landscape check or measured production-performance test was completed here. Wide tables intentionally remain horizontally scrollable when needed, including with enlarged text. User-entered names may require font fallback; no new font family was installed. Settings and notification content reuse supported existing workflows; unrestricted admin-to-any-user messaging was not added. Live external integrations and model accuracy were not reevaluated by this UI task.

## Commit message

```text
feat(admin): revamp management dashboard, case workflows and support inbox

- group admin navigation and prioritize database-backed attention queues
- improve sortable record tables, listing thumbnails and detail context
- add responsive investigation and split-view case messaging layouts
- prevent duplicate review transitions and misleading current-stage actions
- separate private investigation notes from shared case decisions and updates
- protect historical review notifications and preserve original audit history
- enforce fresh admin roles and add privacy, concurrency and UI regressions
- document design references, visual evidence and verification results
```
