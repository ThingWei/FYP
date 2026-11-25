# Inline notifications and Owner-confirmed expiry

25 November 2026

## Behaviour

Notification bodies now end with **… See more** in the same paragraph, rather than a separate button row. The collapsed body remains at most two lines. Text measurement reserves room for the accessible inline button, respects text scaling/direction and truncates at Unicode character boundaries, preferring whole words. Expansion reveals the full title/body with inline **See less**. It does not navigate, mark read or request data; tapping the notification still uses the existing dispatcher.

Physical rentals now have an additional Owner action after the pickup calendar day ends:

1. Open the booking details and its **Handover** section.
2. Select **Item not handed over**.
3. Confirm only if the item is still with the Owner. The confirmation explains the unused payment hold/deposit release.

The booking and rental become **Expired**, and their unused authorisation is released once. Neither a capture, cash refund nor Owner payout is created. The original handover photos/notes, booked dates and charges remain saved. A separate server-generated Owner declaration and time are visible in participant/admin details. Expired handovers no longer offer receipt confirmation or display the pending review stage.

This does **not** automatically expire submitted handovers. If the Owner does not confirm non-collection, the existing renter-acknowledgement window and end-date review process remain. A rental with no submitted handover still expires automatically after the pickup day. Services and early-return charging/refund rules are unchanged.

## API and safeguards

Additive authenticated Owner route:

```text
POST /api/v1/rentals/:id/handover/not-completed
{"handoverId":"current UUID", "confirmedNotHandedOver":true}
```

The boolean must be the JSON value `true`; string values and missing confirmation are rejected. The current handover identifier prevents acting on a stale form. The server recovers pending lifecycle operations and reads fresh ownership, booking/rental status, pickup date, dispute and payment records inside the existing listing lock.

Only scheduled physical rentals with approved bookings, submitted version-2 handovers and pending receipt qualify. Processing/acknowledged receipt, returned/active/completed/disputed records, existing cases (including dismissed cases), captured/distributed funds, unexpected extension holds and invalid authorisations are blocked. Existing cases remain available through their case workflow; they cannot be bypassed by this action.

Optional `nonCollectionConfirmation` records `confirmedBy`, `confirmedAt` and `handoverId`. No schema migration or bulk update is needed. Existing endpoints, status values and old-client payloads remain compatible. Admin list summaries remain lightweight; the declaration is included in safe detail projections.

Automatic and Owner-confirmed expiry reuse the same lifecycle key, payment preparation, blockchain-cancellation adapter and deduplicated participant notifications. Once the durable journal exists, interrupted writes recover rather than planning another release/cancellation. The blockchain contract was not changed. Existing adapter failure handling remains; the local-chain path was not manually exercised in this run.

The Flutter action refreshes before confirmation, checks the account and handover again, and disables duplicate taps. An uncertain response is reconciled by reading status. If still uncertain, **Check latest status** appears before another confirmation; successful saved expiry is shown immediately even if a later list refresh fails. Photos remain accessible.

## Verification

- Full Flutter suite: **1,105 passed, 3 skipped**.
- Final themed UI checks, including keyboard activation: **14 passed**. This includes the additional keyboard case added after the full run.
- Flutter analysis: **No issues found** after correcting the async-context guard and test formatting warnings.
- Main web, admin web and Android debug builds: **passed**.
- Offline checklist controller: **4 passed**; the checklist now contains 30 cases, with **D04** covering Owner-confirmed expiry. Existing JSON result files load with the new case starting Not run.
- Full isolated API suite: **887 passed, 3 skipped, 0 failed** (890 total), including all **11** new Owner-confirmed expiry cases.
- No live booking/payment records, email settings, secrets or deployed models were changed. Earlier uncommitted work was preserved.

Coverage includes exact Malaysian pickup-midnight boundaries, foreign accounts, explicit confirmation, stale IDs, separate service/terminal states, wrong/missing payment evidence, prior cases, concurrent scheduler/Owner retries, interrupted journal replay and races with renter acknowledgement/dispute creation. UI checks cover 360/390/1024/1440 widths, 1.5 text scale on the handover flow and 1.0/1.5/2.0 on inline expansion. Widget-rendered inline previews were inspected using the existing Inter font.

Private run logs: `.data/testing/rental-readiness-20261125-215142/`. Final API results use the `inline-expiry-verified` suffix; Flutter/build results use `inline-expiry-final`. Widget previews: `apps/renthub_flutter/build/ui-checks/inline-notification-*.png`.

API tests use temporary databases and disable external effects. Actual Android/admin navigation, live push receipt and local-chain cancellation remain manual checks. Existing Wasm/Cupertino web warnings and Kotlin plugin migration warnings do not prevent the requested builds. No test result is copied into the user's manual P0 sheets.

## Handoff

Restart the API and rebuild/reopen RentHub. Use [check D04 in the offline checklist](testing/RENTHUB_RENTAL_CHECKLIST.html#D04) on a separate unfinished booking. Submitted handovers without Owner confirmation still remain pending/reviewable by design.

```text
fix: inline notification expansion and add Owner-confirmed expiry

- place see-more controls directly after truncated notification text
- add guarded Owner confirmation when an item was not handed over
- expire linked records and release the unused authorisation once
- preserve handover evidence and record the Owner declaration
- reconcile stale and interrupted actions across user/admin views
- cover lifecycle races, accessibility and checklist scenarios
```
