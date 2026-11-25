# Rental walkthrough, admin evidence and notification previews

Implemented 25 November 2026. Existing uncommitted price-source changes were preserved.

Later follow-up: [inline notification controls and Owner-confirmed expiry](INLINE_NOTIFICATION_AND_CONFIRMED_EXPIRY_RESULT.md). The checklist now includes the additional D04 non-collection scenario; the test counts below describe this earlier execution.

## What changed

- Admin booking rows/details now use the linked rental stage, through the same presentation resolver used by user booking summaries. Payment deadlines are included so unpaid requests do not appear to be awaiting approval. Raw stored statuses and existing status filters are unchanged; Owner approval is separately labelled in details.
- Admin booking details retrieve a safe linked rental projection. Lists use one indexed, page-bounded rental lookup, without downloading photos, evidence or complete histories. Detail responses include condition, notes, evidence references, receipt and inspection dates. No new endpoint or migration is required.
- Both booking and rental details show **Handover photos & condition** and **Return photos & condition** separately. Each has its own gallery and black full-screen enlargement. Protected upload loading is reused. Services show delivery/completion dates instead. Missing linked rentals, missing submissions and historical receipt information are stated explicitly.
- Live notification titles show one line; bodies show two lines with an ellipsis. **See more / See less** appears only when the actual text layout overflows. Expansion is local, retains the page and does not mark read or navigate. Tapping the notification itself still uses the existing navigation/read dispatcher. Expansion state is scoped to account generation and notification ID.
- The [offline rental checklist](testing/RENTHUB_RENTAL_CHECKLIST.html) has nine main-flow checks and twenty-one alternative checks, including the later D04 Owner confirmation. It includes payment expiry, missed handover, acknowledgement review, extensions, overdue reminders/restrictions, disputes, deductions/claims, services, email and developer-assisted recovery. All start **Not run**. It supports browser autosave, JSON save/load and print/PDF, with a storage-denial fallback. Existing P0 sheets/results are unchanged; this is not a replacement for the full platform register.
- A server-only email diagnostic reuses the existing mail client. There is no public send-email endpoint. It verifies SMTP before an explicitly requested labelled delivery test, writes redacted results to a new report file and refuses to reuse that report to resend. Recipient files remain private.

## Handover status explanation

| Situation | Visible stage / existing outcome |
|---|---|
| Owner approved, pickup not missed, no submitted handover | Scheduled |
| No handover submitted when the pickup calendar day ends | Existing expiry worker expires the uncollected booking and releases eligible unused authorisation |
| Owner submitted handover; renter has not confirmed, within booked days | Awaiting renter confirmation |
| Receipt confirmation has a durable processing intent | Confirming item receipt, unless the existing review cutoff applies |
| Submitted handover is still unacknowledged after the booked end day, or review was flagged | Handover needs review |
| Renter acknowledged successfully | In progress |
| Renter submitted return evidence | Return awaiting inspection |
| Owner completed inspection | Completed |

An unacknowledged submitted handover is not automatically expired or refunded: physical possession may already have changed. This work aligns the presentation; it does not change that policy, deadlines, captures, refunds, reservations or historical records. Original dates and amounts remain unchanged.

## Email verification

The actual configured mode was SMTP. On 25 November 2026:

1. Configuration validation passed.
2. SMTP connection/authentication verification passed.
3. Exactly one labelled **RentHub delivery test** was accepted by the provider.
4. The user confirmed **Received in inbox**.

The recipient is deliberately excluded from this document and the HTML checklist. Private redacted transport results are in `.data/testing/rental-readiness-20261125-200024/email-delivery-api.json`. A preliminary invocation from the wrong working directory loaded no mail settings and sent nothing; the successful invocation ran from `services/api`.

This verifies transport and this one inbox delivery. Overdue recipient/stage/preference/retry/deduplication behavior is covered by isolated tests; a live initial/24-hour overdue campaign was not created. Current rental email delivery covers overdue reminders; password resets have their separate path. Other booking/rental event notifications remain in-app/push, not newly added emails. The API and lifecycle jobs must remain running for scheduled reminders.

### Operator commands

Run from `services/api`, so the existing private `.env` is loaded:

```powershell
# Verifies configuration and SMTP without sending:
node scripts/check-email-delivery.mjs --verify

# Only after the intended recipient has authorised a labelled test:
# Prepare a private JSON file containing {"email":"recipient@example.com"}.
# Choose a NEW private report path each authorised attempt.
node scripts/check-email-delivery.mjs --verify --send `
  --recipient-file .data/email-recipient.private.json `
  --report .data/email-check-UNIQUE.json
```

Never commit recipient/configuration files or copy provider credentials into logs. `provider_accepted` is distinct from inbox confirmation. An uncertain delivery is not automatically retried. The send workflow currently requires verified SMTP; Resend has no SMTP connection check and is reported as not checked by that diagnostic. No mail configuration or credentials were changed.

## Verification

| Check | Observed result |
|---|---|
| Focused API: admin records, uncollected expiry, overdue protection, mail client and booking lifecycle | 115 passed |
| Full isolated API suite | 876 passed, 3 skipped, 0 failed (879 total) |
| Full Flutter suite, including the initial nine new tests | 1,088 passed, 3 skipped |
| Additional final gallery/receipt/notification tests | 13 passed, including four additional gallery cases |
| Flutter analysis | No issues |
| Main web build | Passed |
| Admin web build | Passed |
| Android debug APK | Passed |
| Offline HTML controller tests | 4 passed |
| Deployed AI model/metrics checksum inventory | Unchanged |

API tests use temporary databases, mock authentication, disabled external effects and isolated environment files. They do not write to the shared marketplace. The actual email diagnostic is the explicitly authorised exception, run separately from tests.

Coverage includes authorization, page totals, missing linked rentals, service isolation, safe projections, separate evidence, legacy acknowledgements, Malaysia end-day boundaries, terminal-stage labels, overdue/expiry behavior, reminder preferences/retries and the existing lifecycle cases. Notifications were checked at 360/390/1024/1440 logical widths with 1.5 text scale. Admin galleries were checked at those widths, including correct photo selection and full-screen gallery isolation. Widget previews using the existing Inter font were inspected; fixture photo bytes are placeholders, not real identity/condition evidence.

Private logs: `.data/testing/rental-readiness-20261125-200024/`. Widget previews: `apps/renthub_flutter/build/ui-checks/admin-rental-evidence-*.png`.

### Remaining manual checks and limitations

- Perform the rental walkthrough on the actual Android/admin builds and record its real results. A build or widget pass does not establish the live rental walkthrough passed.
- Browser access was unavailable and native Chrome preview was not approved. The HTML controller was tested offline with a minimal DOM harness, including autosave/reload, import validation, export, storage denial and print expansion/restoration. A real-browser visual/accessibility and PDF check remains manual. Open the HTML directly in Chrome/Edge; keep a results-file backup because local-file storage behavior varies by browser.
- Existing web-build warnings remain for Wasm-incompatible dependencies and missing Cupertino icon font references; the requested standard web builds succeeded. Android emitted the existing Firebase/shared-preferences Kotlin migration warning; the APK built successfully.
- Live push delivery, reminder timing after actual downtime and two-laptop scheduler behavior were not manually exercised here. Existing isolated tests cover their applicable server logic.

Restart the API and rebuild/reopen the app/admin to load these changes. No listing/booking was seeded, relabelled, completed, refunded or deleted by this work.

## Commit message

```text
fix: align rental stages and expose admin condition evidence

- share booking-stage labels across user and admin summaries
- add bounded linked-rental summaries and safe detail projections
- separate handover and return evidence with full-screen galleries
- collapse notification previews with independent see-more controls
- add an offline rental checklist with saved results and print support
- add SMTP verification and explicit labelled delivery diagnostics
- cover privacy, lifecycle boundaries, galleries and checklist recovery

Validation: API 876 passed / 3 skipped; Flutter 1088 passed / 3 skipped;
13 final UI checks; 4 checklist checks; clean analysis; web/admin/APK builds.
SMTP test accepted and inbox receipt confirmed. Deployed models unchanged.
```

The earlier source-list simplification remains in the working tree and is documented separately in `PRICE_SOURCE_LIST_SIMPLIFICATION_RESULT.md`.
