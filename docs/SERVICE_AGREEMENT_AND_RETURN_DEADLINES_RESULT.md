# Service agreements, return deadlines and claim recovery

Implemented 25 November 2026. This update covers the live app and API. Existing
uncommitted work is preserved. No shared booking, coverage, payment, claim or
model artifact was rewritten during implementation.

## Changed behaviour

| Area | Result |
|---|---|
| Service complaints | Renters can report service quality, non-delivery and scope differences. Service Owners see cancellation, communication and other reasons. The API derives the actual participant role, so a forged role cannot unlock renter-only reasons. Historical cases remain readable. |
| Service dates | A two-hour service beginning 25 Nov at 11 pm ends 26 Nov at 1 am. Selection preview, saved booking summaries, checkout, details and agreement use the same local calendar dates. Separate Starts/Ends lines replace the ambiguous schedule sentence. |
| Physical return deadline | The saved return day and valid `HH:mm` time form a Malaysian appointment. `OVERDUE_GRACE_HOURS` applies afterward. Missing/invalid legacy times keep the end-of-day deadline. Daily charges, reserved days and early-return refund rules are unchanged. |
| Claim errors | Missing waiver coverage and an existing claim have distinct explanations. Case reads include saved coverage and the rental's existing claim. A stale claim form rechecks before requesting a quote upload. Concurrent submissions create one claim. |

For the reported **Deadpool Marvel Comic** booking, a bounded read-only check
found no claim and no selected damage waiver. The old generic conflict wording
was misleading. Coverage was not added retrospectively; damage/deposit decisions
remain in the existing dispute process and its saved case history.

## Service blockchain proof

`ServiceAgreementProof.sol` is a separate non-financial registry. Only the backend
account can record a non-zero proof key and digest. The contract accepts no funds,
does not add service escrow, and does not create renter/Owner wallet signatures.
Repeated matching writes produce no second proof event; a conflicting digest is
rejected. The physical rental contract is unchanged.

New service approvals durably queue proof through the lifecycle journal. An
existing eligible service agreement is queued only when a participant or
administrator explicitly selects **Record proof**, using authenticated
`POST /api/v1/bookings/:id/agreement/proof`. Ordinary viewing does not backfill
historical proofs. Eligibility requires saved renter acceptance, genuine recorded
Owner approval, matching versioned terms and a linked service rental. Missing
approval or acceptance is never invented.

A private `ServiceAgreementProof` record freezes a salted snapshot containing the
booking/product/participant references, saved service dates and venue text/mode,
accepted terms hash/version, acceptance/approval times and selected charges.
Only a random key and SHA-256 digest go on-chain. The snapshot and salt are not
returned to clients or written to chain. This commits the listed saved fields;
it does not certify that a service occurred, its quality or a legal identity.

The worker uses the existing listing mutex and an additional registry mutex.
It saves recoverable deployment nonce/address information before submission and
transaction references after submission. A retry first reads the existing proof
and matching receipt/event, recovering a lost response without duplicating the
commitment. Failures remain queued/retryable with bounded backoff, independently
of service payment, start, delivery and completion.

The agreement screen keeps proof collapsed and shows pending, recorded, changed
or unavailable states honestly. It offers an explicit Record/Refresh action and
bounded read-only polling for pending work. A failed refresh retains the loaded
agreement. Account changes revoke old views and delayed responses cannot restore
them. A changed saved agreement or an unavailable/reset chain does not display
old references as verified proof.

The launcher compiles both agreement artifacts when either is missing, and checks
`service-agreement-proof-v1` and `return-appointment-deadline-v1` before reusing an
API. Restart the original launcher/API after updating; reopening Flutter alone
does not update an already-running backend.

## Deadline and reminder operation

One shared deadline policy supplies rental JSON metadata, admin stages, Owner
attention counts/lists, new-booking/payment restrictions, overdue status changes
and reminder eligibility. The Mongo query applies the same appointment, fallback
and grace boundaries before counting/pagination. Version-two handovers without
renter acknowledgement are excluded because the rental has not started.

A dedicated **30-second worker** checks return deadlines while the API and
`LIFECYCLE_JOBS_ENABLED=true` scheduler are running. Read-time metadata can show
overdue before the stored status has been updated. The worker changes eligible
active physical rentals to overdue and queues the existing renter/Owner reminder
stages. Services retain their separate completion workflow.

Email still uses configured SMTP/Resend and the account's email-notification
preference. Existing unique event keys, worker leases, bounded retries and
uncertain-delivery handling remain. Initial/follow-up messages already sent,
sending or uncertain under the old end-of-day deadline are not blindly resent
after this policy change. Catch-up sends only the latest applicable stage.
Return submission, closed transactions and disputes retain their existing
reminder stop rules. No fee, automatic claim, refund or settlement is added.

The API must remain running with database and email-provider access. A 30-second
check is not an exact delivery guarantee. Disabled delivery, opt-out and provider
failure remain visible delivery states. No new real test email was sent for this
update; the earlier user-confirmed inbox test is separate evidence.

## Damage-waiver recovery

26 November follow-up: the missing Owner setting and renter opt-in have been
restored. See [damage-waiver selection](DAMAGE_WAIVER_SELECTION_RESULT.md).

`GET /api/v1/disputes/:id` returns additive `damageWaiverCovered` metadata and the
existing claim by its unique rental identity. Flutter hydrates both together,
including when navigating directly into a case instead of loading the first page
of claim history. Cached immutable lists and repeated reads are handled safely.

Uncovered bookings show **Damage waiver was not selected for this booking**.
Existing claims show their saved status. A stale form retains its text, reads the
latest case before choosing/uploading evidence, and stops if coverage is absent
or a claim is already saved. Conflicting writes are followed by a read, never an
automatic repeated POST. Claim creation rechecks fresh ownership, coverage and
uniqueness inside the lifecycle mutex. Coverage amounts and funding rules remain.

## Verification

Private logs are under `.data/testing/service-readiness-20261125-232322/`.
All API tests used temporary MongoDB and disabled external effects. The adapter
integration test started its own ephemeral local chain, never the live port 8545.

| Check | Observed result |
|---|---|
| Full API suite | **898 passed, 3 skipped**, zero failures (`api-claims-final.log`) |
| Full Flutter suite | **1,122 passed, 3 skipped**, zero failures (`flutter-tests-claims-final.log`) |
| Flutter analysis | No issues (`analysis-claims-final.log`) |
| Solidity contracts | 5 tests passed, including registry authorization, duplicate/conflicting commitments and rejection of funds |
| Isolated service-proof adapter | Executed against Ganache; receipt/event verification, lost-response recovery, duplicate prevention and chain rollback passed |
| Focused service/claim UI | 16 tests passed, including stale claim preflight and enlarged-text layouts |
| Launcher | Syntax and compatibility/readiness regression script passed; obsolete capability sets rejected |
| Offline checklist | 4 controller/storage/export/print tests passed; all manual results remain Not run |
| Builds | Main web, admin web and Android debug APK succeeded |
| Artifacts | Deployed AI/model artifact checksums unchanged; `git diff --check` clean |

The API skips are the two opt-in live catalogue-provider checks and the opt-in
real XGBoost integration. The full-suite skips are retained as skips, not passes.
Ganache reported an unavailable native uWS binary for the installed Node version
and used its JavaScript fallback; the isolated blockchain test still executed
and passed. No remaining automated failure was observed in the final runs.
Earlier failed runs/fixtures and their corrections remain in the private logs.

Coverage includes role-forging rejection; overnight and midnight service dates;
return/grace boundaries; invalid-time fallback; Owner counts and pagination;
same-day overdue status, restrictions and reminders; reminder compatibility;
service proof permissions, frozen snapshots and retries; real isolated-EVM
receipt/event verification, duplicate/lost-response recovery and chain rollback;
claim coverage, foreign access, concurrent writes and case hydration; stale forms,
account changes and 360/390/1024/1440 layouts with enlarged text.

## Short manual follow-up

1. Restart the normal launcher and open the rebuilt app. For service proof, keep
   `BLOCKCHAIN_MODE=ganache`, chain ID 1337 and lifecycle jobs enabled. The normal
   launcher prepares the added compiled artifact; no new key is required.
2. Make a future service booking that crosses midnight. Check its calculated
   Starts/Ends dates through preview, checkout, details and agreement. Approve it,
   allow the worker to run, then expand Blockchain proof. Older eligible service
   agreements require the explicit Record proof action.
3. For a separately staged, acknowledged physical rental, agree a near-future
   return time. Leave it unreturned through the saved time plus configured grace,
   then refresh both participants after the next check. Confirm overdue status,
   contact/return actions, Owner counts and actual inbox receipt. Do not change a
   live booking's dates or the phone clock to accelerate testing.
4. Check an uncovered case and a covered case separately. The uncovered one must
   not invite a new claim upload. A previously saved claim must show its status.
   Submit a new claim only for a genuinely eligible staged booking.

The [offline rental checklist](testing/RENTHUB_RENTAL_CHECKLIST.html) has updated
E02 and S01 expectations. Existing manual results remain untouched. Automated
width tests/builds do not constitute an Android inbox or two-account walkthrough.

## Limits and commit message

Use one selected API/blockchain host for a consistent presentation. Two independent
local chains are not synchronised by Atlas. Resetting a local chain can make old
proof unavailable; the application does not fabricate replacement history. The
registry manifest is local private runtime data under the API data directory.
No bulk proof backfill, model retraining, payment-provider change or coverage
migration is included.

```text
fix: align service agreements, return deadlines and damage-waiver claims

- restrict service dispute reasons to the actual participant role
- show consistent local start and end dates for overnight services
- add recoverable non-financial service agreement hash proofs
- use saved return appointments for overdue status, counts and reminders
- explain missing damage-waiver coverage and restore existing claim details
- prevent duplicate claim writes and preserve stale-form recovery
- update launcher readiness, rental checklist and regression coverage
```
