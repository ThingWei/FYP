# Missed pickup expiry

Update, 25 November 2026: submitted handovers now also support an explicit **Item not handed over** Owner confirmation after the pickup day, which expires the booking and releases the eligible unused hold. They still do not expire automatically. See [the current action, safeguards and results](INLINE_NOTIFICATION_AND_CONFIRMED_EXPIRY_RESULT.md).

23 November 2026

Physical rentals with no submitted handover now expire when the **pickup calendar day ends**, rather than waiting until the return day. For pickup on 22 November 2026, expiry becomes due at 00:00 on 23 November in Malaysia. The pickup time itself is not an automatic cancellation deadline.

Existing participant booking/rental reads and scheduled lifecycle checks apply the rule to existing records. Both linked records become expired using the existing lifecycle lock and journal. The existing payment hold-release and notification policy remains in place; repeated checks cannot release the same hold twice. No penalty or fault finding is added. Payment inconsistencies retain the existing administrator-review safeguard.

Submitted handovers retain their previous behavior: pending receipt is not cancelled merely because pickup day passed; the existing end-date review cutoff still applies. Active rentals, returns, disputes and services are not no-show expiries.

Direct late handover submissions are rejected under the lifecycle lock, even if the booking screen is stale or the return date is still in the future. Owner order controls and the handover form block this late action. No handover capture is triggered by expiry.

Changed: `uncollectedExpiry.js`, `rental.service.js`, the Owner order action/form, and focused API/Flutter fixtures. No migration, environment change, model retraining or manual shared-database write was performed.

## Verification

Focused API tests cover pickup-midnight boundaries, future return dates, idempotent hold release, concurrent checks, interrupted recovery, direct late submission, and preservation of submitted handovers. Final verification: **69 focused API tests passed**, **1,029 Flutter tests passed with 3 skipped**, clean Flutter analysis, and successful main/admin web and Android debug builds. The additional isolated compatibility suite passed all 12 tests. `git diff --check` passed. Physical-device walkthrough and live booking status were not observed; reload and refresh as described below. Logs are in the private `.data/testing/ux-enhancement-20261120-223546/` folder with the `missed-pickup` prefix/suffix.

## Operation

Restart/reload the API to load the change, update the app, then refresh the booking or orders page. The server checks expiry on those reads, so this does not depend solely on scheduled tasks. A submitted handover or inconsistent payment record may correctly require review instead of automatic expiry.

## Commit message

```text
fix: expire unsubmitted physical handovers after pickup day

- use pickup-day midnight for no-handover expiry
- preserve end-date review for submitted handovers awaiting receipt
- block stale late handover actions in the API and Owner interface
- retain existing idempotent hold release and lifecycle recovery
- test deadline boundaries, late submissions and receipt compatibility
```
