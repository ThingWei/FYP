# Photo checks, Gemini opt-in and YOLO dataset reuse

27 November 2026. This implements the selected rule: Gemini requires uncertain
or unavailable local checks **and an explicit administrator Use Gemini choice**.
No private environment settings, live records or deployed weights were changed.

## Updated experience

- Owner details has one **Photo checks** button. It runs local checks and opens
  their results. The separate Run local assessment action/section is removed.
- Admin details uses the same Photo checks presentation, including older saved
  checks. Scores, crops, detector regions and actual Grad-CAM remain under each
  photo's **Model evidence**, instead of another assessment panel.
- Gemini findings, availability messages, fallback-reason lists and polling stay
  hidden/inactive until selected. Good local results do not offer Use Gemini.
  Selecting it displays/request the eligible fallback; it does not approve the
  listing or override local warnings.
- Existing confidently incompatible local results still go to admin review
  without seeking a different cloud answer. Photo checks remain assistance,
  not proof of authenticity.
- The UI follows ui-ux-pro-max guidance for progressive disclosure, adaptive
  layout, labelled controls and native Material interactions. No package added.

## Enforcement and recovery

The admin photo-review POST records `requestedBy` and `requestedAt` against the
bound image/input/model snapshot. Submission, GET requests, legacy Owner consent
flags and scheduler sweeps cannot create this choice. Recovery resumes only a
previously selected, unchanged snapshot. Old queued jobs without selection stop
before downloading/forwarding photos. Historical results are preserved, while
their UI remains hidden until selection.

The private FastAPI endpoint additionally requires `fallback_requested=true`
and processing authorization, then checks local fallback eligibility. Workers
retain existing freshness checks, upload ownership, quotas, leases, deduplication
and timeouts. Changed snapshots need a new choice.

Incomplete cached local results are now retried before an explicit fallback
request. Listing collections omit full encoded evidence/history; protected
details retain them. The launcher requires `item-gemini-opt-in-v1` so an older API
with automatic behavior cannot be silently reused. Restart API/AI and rebuild
the app after updating.

## Is the YOLO dataset suitable for the CNN?

**Partly: it supplies object-classification crops after review. It does not
contain colour, shape, visible-component, condition, photo-risk or authenticity
labels. Those heads cannot be trained from its current annotations.**

Audited the existing `open_images_items_v1/data.yaml` used by
`training_runs/renthub_items/args.yaml`. The original files were read only.

| Audit result | Count |
| --- | ---: |
| Original object classes | 16 |
| Training images | 1,363 |
| Validation images | 219 |
| Test images | 221 |
| Total images | 1,803 |
| Labelled object boxes / potential crops | 3,690 |
| Direct object-to-catalogue mappings | 13 |
| Direct types with examples in all three splits | 12 |
| Invalid image/box files found | 0 |
| Exact cross-split image duplicates found | 0 |
| Identical difference-hash cross-split candidates found | 0 |

Remaining gaps:

- **Hammer has no test images.** Drill, hammer, screwdriver and wrench have
  sparse validation/test coverage. Availability counts are not model accuracy.
- Generic chair/table/tent labels need contextual mapping review. A generic
  tent is not silently called a camping or event tent.
- Existing preparation acknowledges source-use permission, while per-image
  licence verification, photographer attribution and physical-item independence
  remain unverified. Those source markers are preserved, not upgraded.
- Zero hash duplicates does not establish distinct physical items. Group related
  views/crops before calling an evaluation independent. Reusing YOLO training
  images for CNN does not make their agreement independent proof.
- Empty attribute labels stay unknown/masked. An object name does not establish
  colour, shape, ports, damage or genuineness. Preserve existing holdouts instead
  of moving their images into training.

The attribute CNN remains **not trained**. No candidate/deployed weights were
created by this task; the audit does not justify full 83-type accuracy.

## Audit tool and review pack

From `services/ai`, choose a new output directory:

```powershell
.\.venv\Scripts\python.exe -m app.training.audit_yolo_for_cnn --dataset .data/datasets/open_images_items_v1/data.yaml --output .data/attribute-yolo-review-NEW
```

The tool rejects overwrite and output inside the original dataset. Current
private output: `services/ai/.data/attribute-yolo-review-20261127/`.

- `suitability.json`: split/class counts, small crops, missing coverage,
  invalid/duplicate checks, source-review markers and fingerprint.
- `object-crop-review.jsonl`: original image references and YOLO boxes, proposed
  direct mappings, unresolved contextual mappings, empty optional attributes and
  pending licence/grouping/attribution fields.
- `README.txt`: review instructions. This pack is **not a training manifest** and
  is marked `trainingReady: false`; no physical-item IDs or reviews were invented.

After review, use the existing `prepare_item_attributes` / `train_item_attributes`
manifest workflow for an isolated object candidate. Add reviewed colour, shape
and part labels before training those heads. Evaluate independent item groups
and select deployment explicitly. `train_tabular_models.py` handles pricing and
recommendations, not this image model.

## Verification

| Check | Result |
| --- | --- |
| Full API suite | 946 passed; 3 existing skips |
| Full AI suite | 688 passed |
| Full Flutter suite | 1,194 passed; 3 existing skips |
| Flutter analysis | No issues found |
| Renter/Owner web, admin web and Android debug builds | Passed |
| Five launcher regression/integration suites and API-startup fixture | Passed |
| Deployed artifact checksums | Unchanged |

Tests use isolated databases and controlled provider fixtures. No real Gemini
call or training was performed. Coverage includes explicit selection, local-sufficient hiding,
no pre-selection activity, old queued jobs, recovery/snapshot changes, failed
local-cache recovery, access controls, detail-only evidence, large-text layouts,
source preservation, duplicates, missing test classes, generic mapping abstention
and unknown attributes.

An unrelated claim-validation test fixture was aligned with the already-committed
coverage/deposit precheck and current field label; claim application logic was
unchanged. Existing plugin/deprecation warnings are reported in private logs.

Private logs: `.data/testing/photo-optin-full-20261127-202950/` and focused runs
under `.data/testing/item-optin-*/`. Launcher logs are under
`.data/testing/20261127-203803-07a4e3e3/`. Rendered component fixtures were inspected
at 360/390/1440 widths with Inter and Material icons; these are not real-model
accuracy results. Private previews: `apps/renthub_flutter/build/ui-checks/photo-checks-*.png`.
Manual device/provider observations remain separate from automated passes.

Manual follow-up: restart services; open an uncertain listing without selection
and confirm no Gemini panel/request; choose Use Gemini as admin and observe the
configured provider. A sufficient local result must have no Gemini action.
Actual recognition accuracy requires reviewed real-photo evaluation.

## Commit message

```text
feat: make Gemini an explicit fallback and unify item photo checks

- require a reviewer choice and local fallback eligibility before Gemini
- hide unrequested results and prevent automatic submission/recovery calls
- combine CNN and YOLO evidence in Photo checks with optional model details
- retry failed local evidence and keep encoded images out of record lists
- audit existing YOLO data and prepare object-crop review records for CNN reuse
- preserve unknown attributes, source reviews, holdouts and deployed models
- add API, AI, Flutter and launcher regression coverage
```
