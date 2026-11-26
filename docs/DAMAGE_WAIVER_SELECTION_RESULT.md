# Damage-waiver selection

Updated 26 November 2026.

## Why the renter could not choose it

The booking form already checked `damageWaiverAvailable` before showing its
waiver switch. The live Owner form provided no way to enable it and always wrote
`damageWaiverAvailable: false` and `damageWaiverFee: 0`, including on edits. Most
listings therefore hid the renter's choice. Explaining this only as a renter
skipping checkout was incomplete.

## Corrected flow

1. **Owner → Listings → Manage listing → Edit:** under pricing, turn on
   **Offer damage waiver** and choose **Damage-waiver fee (RM)**. Save/submit
   through the existing listing workflow. New and reopened drafts preserve the
   setting and fee; unrelated edits no longer disable them.
2. **Renter → item booking form → Payment:** select **Add damage waiver
   (optional)** before **Continue to checkout**. It starts unchecked and displays
   its once-per-booking fee. Selecting/removing it immediately updates the estimate.
3. Normal checkout saves the choice and authoritative listing fee. Claim
   eligibility subsequently uses that saved booking, not later listing edits.

The control uses the existing Material checkbox, theme and fee picker. The fee
is validated against the existing API limit. Unavailable physical items say
**Damage waiver is not offered for this item** rather than hiding all context.
Service listings/bookings have no physical waiver controls. Claims still require
administrator review and keep the existing pending-funding rules.

If an Owner stops offering waiver while a renter has an old form open, a selected
waiver is rejected as `409 DAMAGE_WAIVER_UNAVAILABLE` before creating a booking.
The API no longer silently removes the requested coverage. Flutter retains the
form and gives instructions to reopen/review the listing. Existing idempotent
booking recovery still happens before this check.

## Existing records

No live listing, booking, fee, payment or claim was changed during this work.
Existing listings remain unavailable until their Owner deliberately enables the
option and follows moderation. Past/unpaid saved bookings retain their original
selection; opening checkout does not add coverage. This update introduces no
retroactive coverage, global fee, migration, insurer or automatic payout.

## Verification

Private isolated logs: `.data/testing/waiver-selection-20261126-161336/`.

Focused tests verify Owner enablement/fee selection, draft reopening and unrelated
edits, explicit disabling, service isolation, unchecked renter defaults and
toggle totals at 360/390 widths with enlarged text. Full form walkthrough tests
submit both selected and unselected choices through the real controller request
shape. API checks verify fee calculation, once-per-booking charging, unchanged
saved coverage after listing edits, stale opt-ins and no payment side effects.

The first full Flutter run found two pre-existing chat-copy assertions still
expecting “Say hello or ask about the booking.” The current listing-enquiry screen
already says “Say hello or ask about the listing or booking.” Only the assertion
was updated; no chat application code changed. Initial fixture mistakes and
subsequent results remain in the logs, rather than being overwritten as passes.

Final results:

| Check | Result |
|---|---|
| Focused Flutter tests | 70 passed |
| Focused API tests | 115 passed |
| Full Flutter suite | 1,160 passed, 3 skipped, no failures |
| Full API suite | 910 passed, 3 skipped, no failures |
| Flutter analysis | No issues |
| Main web / admin web / Android debug builds | All succeeded |
| Offline checklist checks | 4 passed |
| Deployed model checksums | Unchanged |
| `git diff --check` | Clean |

The API suite used temporary MongoDB and disabled external side effects. No live
record was created, submitted, approved or paid. Automated layout checks do not
replace a hands-on Android walkthrough. Existing suite skips remain skips.

## Manual check after updating

Stop and restart the launcher, and reopen the rebuilt app. Enable waiver on a
dedicated physical listing, complete its normal moderation, then use a different
verified renter account. Check the new checkbox under Payment, the updated total
and saved charge. Repeat without selecting waiver on a separate booking. Existing
bookings should not gain coverage. Device testing remains a manual follow-up.

Suggested commit:

```text
fix: restore Owner damage-waiver settings and renter opt-in

- preserve waiver availability and fees through listing edits and drafts
- show an unchecked optional waiver checkbox beside the booking total
- explain unavailable waiver and reject stale opt-ins without silent removal
- verify selection, fees, service isolation and unchanged historical coverage
```
