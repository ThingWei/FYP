# Local photos for the RentHub presentation

Updated: 30 November 2026.

## Start your normal project with local photos

Your private `services/api/.env` now contains `STORAGE_PROVIDER=local`. Other settings were preserved. Stop the original launcher with Ctrl+C and restart it; reopening the app does not reload backend configuration.

From `apps/renthub_flutter`:

```powershell
.\run-renthub.ps1 -Device YOUR_DEVICE_ID -Presentation -StorageProvider local
```

Open the administrator portal with the usual launcher command, adding the same storage selection:

```powershell
.\run-renthub.ps1 -Admin -Presentation -StorageProvider local
```

Keep the laptop awake and the API running. Android uses its existing authenticated API connection and USB port forwarding for photos. No extra image port, Windows path or cloud key goes into Flutter.

New uploads are saved in the API's persistent `UPLOAD_DIRECTORY` (default: `services/api/.data/uploads`). This directory is ignored by Git. Back it up with the database references; do not run a cleanup against it before the presentation.

**Existing cloud photos show placeholders in local mode.** Their references and Supabase files have not been changed or removed. Upload local photos for records you need to demonstrate. Selecting local mode cannot recover a cloud image that has not been copied onto the laptop.

## Catalogue under your usual account

The 52 prepared listings were also added to **THING WEI CH'NG main** in the configured Atlas database, as explicitly requested. The account's existing 47 listings were preserved, initially giving 99 listings. A final read found **101 listings** on that account, including two additional records outside this publication. A further **15 listings** were added to **Longbottom Trachea**, preserving its existing 40 listings for **55 in total**. The requested ten-booking set is described below. Existing payments, reviews and identity approvals were not relabelled.

The new listings use ordinary titles and descriptions. Their initial illustrations have been replaced with **68 licensed reference photographs across the main account's 52 listings**, plus **30 photographs across Longbottom's 15 listings**. Attribution, licence and original file-page links appear in each listing's photo credits. All 98 files were read and hash-checked through the existing protected AI byte reader, with local provider and uploader ownership verified. The main catalogue covers all 22 physical subcategories and two services. There were no Supabase file requests.

Where an exact-model photograph was unavailable, you approved using a matching item type and a generic listing name. Those 33 main-account records have incompatible old brand/model/catalogue identities, editions, variants, age values and saved estimates cleared. Their prices, deposits and location pins were preserved. They had no linked live bookings when updated. Source metadata and unverified price provenance remain intact: reference photographs do not establish ownership, physical condition or independently verified rental prices. Previous image files and upload records were retained.

Seven main-account listings have three photographs: Samsung S24, Canon 5D, Canon 5D Mark III, Canon R6 Mark II, Canon R5, Logitech mouse and DualSense controller. These are reference views, not a reviewed real-listing benchmark. The remaining listings may have only one or two views; missing views were not fabricated. Actual saved local assessments were exercised on the mouse and Canon 5D in approximately 12 and 11 seconds. Both returned warnings requiring review. No authenticity pass, Gemini result or accuracy claim was invented.

**Use your normal API and account for this catalogue.** The phone build used for the earlier storage walkthrough points at 3101, a separate database. Run the normal Android launcher command above, without `-ApiPort 3101`, and sign into your usual account. The new account images are in the normal persistent upload directory. Another laptop needs those files as well as the shared Atlas records.

Private publication receipts and backups are under `services/api/.data/evidence/account-catalogue-2026-11-30T10-23-26-772Z/`; the verification summary is `services/api/.data/local-storage-demo/owner-publication-verification.json`. The earlier isolated database remains available separately.

Photo sources, downloaded files, before-change backups and publication receipts are under `services/api/.data/evidence/open-photo-catalogue-2026-11-30/`. `account-photo-verification.json` records the final 67-listing/98-photo check. All this operational data stays private and outside Git.

## Ten bookings between the two accounts

The selected visible set contains **4 awaiting approval, 4 scheduled and 2 completed**, with each account renting five items from the other. This was checked directly against saved booking, rental and payment records.

| Status | Items | Dates |
|---|---|---|
| Awaiting approval | DualSense, PlayStation 5 Pro, Karcher vacuum, Wilson tennis racket | 4–5 December 2026 |
| Scheduled | Canon 5D, Logitech mouse, Samsung S24, Canon R5 | 2–3 December 2026 |
| Completed history | Baju Melayu, evening dress | 30 November 2026 |

Scheduled and awaiting-approval requests use the existing booking and simulated-payment services. The four scheduled rentals have confirmed local-chain agreement records; their payment authorizations remain held, without capture. The two completed records were deliberately prepared as generated history using the existing showcase builder. Their simulated capture, Owner settlement and deposit release reconcile. They have **no fabricated handover photos, renter receipt, reviews, signatures or blockchain receipts**. Missing historical evidence remains missing.

Six initially scheduled bookings were replaced to obtain your selected mix. Normal cancellation released their authorizations; the six generated setup records were then archived for both participants. They remain retained in administrator history, with their original payments and source markers. No booking or ledger was deleted.

**Awaiting approval still expires after the configured 60 minutes.** No deadline or scheduled transition was bypassed. Immediately before presenting, preview the four requests from `services/api`:

```powershell
node .data/local-storage-demo/refresh-pending-requests.mjs
```

If it reports `refreshNeeded` above zero, deliberately recreate the expired requests:

```powershell
node .data/local-storage-demo/refresh-pending-requests.mjs --apply
node .data/local-storage-demo/verify-mixed-bookings.mjs
```

This helper targets only the four receipt-listed generated requests. It uses normal expiry, authorization release, participant archiving, booking creation and payment authorization. Valid pending requests are left alone. It stops if a request was approved/cancelled by a participant, an account becomes unavailable, or the prepared dates are no longer in the future. It does not extend expiry or run in the background. The no-change preview and current mixed set passed; recreating expired requests must be checked when actually needed. Keep the private scripts and receipts together if moving laptops.

`mixed-booking-set/result.json` contains the current references; `mixed-booking-set/verification.json` records the checked status/payment mix. Generated histories remain excluded from clean AI evidence. No loyalty rewards, reviews or participant evidence were fabricated to decorate these records.

## Separate prepared storage demonstration

This is optional. It uses its own persistent local database and accounts, without opening Atlas. It is the environment used for the Android walkthrough. It is not a replacement for the normal blockchain/payment rehearsal.

From `services/api`, keep this terminal open:

```powershell
node src/scripts/startLocalStorageDemo.js --start
```

It runs only on laptop loopback port **3101**. Data, files, private credentials and the manifest are under `services/api/.data/local-storage-demo/`. The initial four listings were backed up and replaced with **52 active listings: 50 physical items covering all 22 subcategories, plus photography and mathematics tutoring services**. They belong to Storage Demo Owner. Images are existing local product/category illustrations; charges, condition and age are presentation examples. None becomes clean pricing, authenticity or genuine transaction evidence.

The replacement was checked through the live API: all 52 authenticated images loaded, pages contained 20/20/12 records, all six category filters worked, service-only fields were correct, and the old listings were absent. The backup is `services/api/.data/local-storage-demo/backups/2026-11-30T09-51-00-223Z/listings.ejson`. Previous files and upload records were retained. A catalogue marker prevents the initial three listings from being recreated on restart.

To preview or deliberately repeat this local catalogue replacement while the separate server is running, from `services/api`:

```powershell
node src/scripts/refreshLocalPresentationListings.js
node src/scripts/refreshLocalPresentationListings.js --apply
```

The script accepts no connection override, verifies the actual MongoDB process's data directory, refuses non-presentation Owners or linked rental/history records, validates every listing and file before replacement, and saves an exact backup. It cannot target Atlas. Do not repeat it after creating bookings; that guard intentionally stops removal of linked listings.

Open `private-profile.json` locally to obtain `ownerEmail`, `renterEmail`, `adminEmail` and `password`. Do not share or commit this file. Your normal account is not in this separate database. Accounts have no invented identity approval or earned trust.

The existing reviewed public-photo pack under `services/ai/.data/characteristics-review-v2` is needed only for a fresh initial three-listing preparation. The expanded catalogue uses existing files under `services/api/.data/demo-market-images-v1` and `demo-category-images-v1`. Later starts reuse saved uploads and records; no dataset download is required. Dependencies must already be installed, including the development MongoDB helper and its cached executable. Do not delete the separate `mongo` or `files` folders. Ctrl+C stops this helper without deleting them. A second start refuses an occupied port instead of stopping any existing process.

In a second terminal, from `apps/renthub_flutter`:

```powershell
.\run-renthub.ps1 -Device YOUR_DEVICE_ID -ApiPort 3101 -StorageProvider local -SkipAtlasAccess -SkipBlockchain -Presentation
```

The already-running helper is reused. Its email, push delivery, scheduled transitions, price collection and blockchain are disabled to keep the storage walkthrough isolated. Local AI checks can use the existing AI service. Gemini is not called by this preparation helper.

**Current phone:** signed into the separate Storage Demo Owner account and configured for API port 3101. Restarting your normal launcher rebuilds the phone app for its selected API. Sign into your normal account again when returning to Atlas-backed RentHub; do not expect the separate account to exist there.

## Administrator walkthrough to complete

You chose to perform the browser walkthrough yourself. It is not recorded as passed.

The built isolated admin portal is currently served at **http://127.0.0.1:4173/**. Use `adminEmail` and `password` from the private profile. If its file server has been stopped, start it from the project root:

```powershell
.\services\ai\.venv\Scripts\python.exe -m http.server 4173 --bind 127.0.0.1 --directory .data/testing/local-storage-admin-web
```

1. Sign in, open Listings, and open a camera, laptop or clothing record. Confirm thumbnails and full-screen images load.
2. Open **Photo checks**. Run the local check and confirm a saved result appears. Uncertainty remains a review result, not proof of authenticity.
3. In your normal project, open a prepared dispute where the admin evidence-upload control is available. Upload a harmless item photo, reopen the case, and check it loads. Use a prepared verification record to check protected document viewing; never include identity documents in a shared screenshot.
4. Check a missing old cloud photo gives a placeholder without a broken screen. Repeat after refresh.
5. Record Pass, Fail or Blocked for each observed step. Browser upload/retrieval has API/CORS coverage, but the actual Flutter Web interaction remains this manual check.

## What changed

- `STORAGE_PROVIDER` selects the writer. Precedence is launcher argument, private `STORAGE_PROVIDER`, legacy `STORAGE_MODE`, then local. Legacy Firebase settings are retained for compatibility.
- Each upload keeps its existing `storageProvider` and stable `upload://` reference. Reads and deletion use that stored provider rather than interpreting every file as the currently selected provider.
- Local image endpoints require the existing application authentication, including legacy `/uploads/public/...` paths. Private documents retain uploader, administrator and applicable participant authorization. They are never mounted as an open static directory. Local responses use `private, no-store`.
- Local mode rejects remote storage reads/deletions before any provider request. Flutter blocks direct legacy Supabase image URLs as well and reuses placeholders. Existing cloud integration remains intact.
- CNN/YOLO/description, OCR and Gemini's existing fallback path obtain owned bytes through the same provider-aware reader. Gemini still requires the existing administrator choice/configuration; local storage does not change its forwarding rules.
- Profile photos now use the shared authenticated image component. The launcher checks a storage capability and selected provider when reusing or starting an API. A mismatched running service requires restarting its original terminal; no unrelated process is stopped.
- The explicit shared-Supabase setup utility also updates `STORAGE_PROVIDER=supabase`, preventing an old local override from defeating a deliberate switch back.

No production dependency, database migration, model deployment or Supabase file deletion was performed. The private storage selector changed in the normal configuration. Later, explicitly requested catalogue additions, photo replacements and generated booking preparation were applied to the two accounts as documented above; unrelated records were preserved.

## Verification

Private evidence/logs are under `.data/testing/local-storage-*`; automated platform packs remain separate from manual results.

| Check | Result |
|---|---|
| Full isolated API suite | 960 passed, 3 skipped; 963 total; deployed artifacts unchanged |
| Local upload regression | All ten supported purposes, auth/private access, provider switch, paused-cloud zero-request checks, missing files, traversal, AI/OCR byte reader and retained Supabase adapter passed |
| Environment / launcher | Provider precedence, compatibility and child settings tested; all seven existing PowerShell suites passed |
| Flutter full suite | 1,216 passed, 3 skipped; analysis clean |
| Builds | Main Web, administrator Web and Android debug APK passed |
| Android device | USB forwarding to 3101; dedicated account sign-in; three saved listings display local images; normal picker upload; save/reopen draft; full-screen preview; app/server restart retains records and photos |
| Real local AI | Three local photos assessed by the running CNN, YOLO and description models; saved warning returned in about 21 seconds |
| Account catalogue | 67 new listings across two accounts; 98 local photograph reads and hashes verified; all 22 physical subcategories covered |
| Booking set | 4 pending/authorized, 4 approved/scheduled/authorized with confirmed local-chain records, 2 completed/settled generated histories; six replaced holds voided and records preserved |
| Private documents / OCR | Local non-identity photo uploads and owner/admin reads succeeded; other account 403 and anonymous 401; admin-origin CORS passed. Non-identity photos were not accepted as MyKad. No real identity-document approval was tested |
| Gemini | Existing fallback transport/permission tests passed; no real Google request made during this storage walkthrough |
| Admin browser | User opted to test manually; not yet observed |

Web builds retain existing Wasm compatibility/Cupertino icon-font warnings. These are separate from local storage. No APK release signing or Windows desktop build is claimed.

## Switch back / another laptop

Change the private selector to `STORAGE_PROVIDER=supabase`, restart the original launcher, and restart/reopen the app. Existing Supabase credentials and bucket settings must still be valid. New uploads go to Supabase again; old local uploads remain readable **only where their local files are present**. No automatic migration occurs.

Atlas shares records, not laptop disks. A second laptop needs a private copy of the matching upload directory or access to restored cloud storage. Keep private documents out of Git, and copy them securely only when needed. Do not copy the isolated database over your normal database.

If the launcher reports older/different storage settings, stop the terminal that originally owns that API and rerun. If a photo says it is unavailable on this laptop, check its local backup; do not change its saved provider to guess a location.

## Commit message

```text
feat(storage): add protected local photo mode for RentHub presentations

- select local or Supabase storage without rewriting existing upload references
- serve local photos through authenticated API routes and preserve private evidence access
- pause cloud reads in local mode and recover gracefully with photo placeholders
- route AI, OCR and Gemini fallback byte reads by each asset's stored provider
- integrate storage selection and compatibility checks with the launcher
- add persistent isolated presentation records, local photos and private test accounts
- prepare two-account catalogues with attributed local reference photos and a mixed booking walkthrough
- preserve generated-data provenance, payment ledgers and existing records
- cover provider switching, authorization, client behavior and launcher regressions
- document Android verification, manual admin checks, backups and Supabase recovery
```
