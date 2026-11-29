# Item descriptions: reviewed-data preparation and training safeguards

29 November 2026

**Updated user choice:** direct training without more human annotation is now
prepared. See [the ready-to-run command](ITEM_CNN_CPU_TRAINING.md). That separate
dataset has 929 training, 184 validation and 47 reused, previously agent-reviewed
diagnostic test photos. Twelve training images near that test were excluded.
The original review pack below stays intact for optional fresh evaluation.
Neither human test answers nor independent accuracy claims were fabricated.

The expanded review tooling is implemented. **Final v2 training and evaluation
are waiting for the user's 120-photo review.** The active item-type model,
deployed model files and private AI configuration were preserved.

## What is ready

- Offline, self-contained review pages showing the original photo beside the
  actual CNN crop. Labels distinguish visible, absent, hidden and unknown.
  Unselected details stay unknown; unclear photos can be skipped explicitly.
- Separate agent and human pages. The human test page contains no publisher or
  model label suggestions. Save/resume and JSON export work across laptops.
  No server, external script, provider call or upload is involved.
- An importer validates complete review IDs, decisions, vocabulary, original
  and crop fingerprints, source permissions and unchanged pack selection.
  It creates a new dataset directory and never overwrites an existing one.
- CPU training can freeze the EfficientNet encoder **and** object head, while
  updating only colour, shape and visible-part heads. Frozen features are cached
  after deterministic preprocessing; the existing item-type function is checked
  for exact preservation. Eight epochs, batch 16, seed 42 remain the defaults.
- Expanded manifests cannot train or evaluate until both completed reviews are
  imported. Exports retain review evidence, manifests, initialization ancestry,
  configuration, validation/test predictions and per-label eligibility reasons.
- Each photo now has one server-selected possible-item headline. Confident
  disagreement or an unsuitable view shows **Item type needs review**. Raw
  detector candidates remain in supporting model evidence rather than appearing
  together as a mixed item description.

The active `item-object-cpu-v1` remains item-type-only. These changes do not
invent colour/shape predictions or enable an untrained appearance candidate.

## Prepared data and honest shortfalls

Existing downloaded electronics, clothing and sports-ball photos were reused
under the recorded internal-FYP source review. No new source was downloaded.
Attribution and source declarations were copied into the review pack. This does
not expand publisher permissions or establish individual image rights beyond
the recorded review.

| Cohort | Prepared target | Retained after review | Status |
|---|---:|---:|---|
| Training | 1,000 | 941 | Agent visual review complete; 59 skipped |
| Validation | 200 | 184 | Agent visual review complete; 16 skipped |
| Test | 120 | Not yet known | User review pending |

The agent inspected all 1,200 training/validation crops and recorded individual
decisions in 19 numbered worksheets. Wrong objects, ambiguous multi-item crops,
severe foreground fragments and unclear targets were skipped. This is one
assistant's visual annotation, not independent expert ground truth. Missing
attributes remain unknown; hidden parts are not negative examples. Colours are
withheld when foreground extraction failed.

Selection uses conservative source groups, decoded-image identities and dHash
checks with distance 4. Validation/test groups exclude photos used in either
previous object or characteristic experiment, including their earlier evaluation
photos. Training excludes previous evaluation groups and the new held-out set.
Copies preserve source bytes. These checks do not prove physical-item identity
or real marketplace independence.

The retained training set contains all 12 supported object types, but is mostly
clothing. Fresh validation currently represents seven types. Balls, mice,
keyboards, rainwear and formal jackets lack fresh validation examples in this
pack. Appearance results cannot justify complete category coverage; performance
on real RentHub photos remains **Not evaluated**.

## What the user needs to do

Open:

`services/ai/.data/characteristics-review-v2/human/index.html`

Or extract `RentHub-120-photo-review-v2.zip` beside that folder on another
laptop, then open its `index.html` in Chrome or Edge. Keep its `images` folder.
The ZIP is about 5.7 MiB and excludes agent answers and source-label hints.

1. Enter your name or initials.
2. Choose the item type and mark only features you can judge. Skip unclear crops.
3. Use **Save progress** when pausing. Use **Resume saved review** to restore a file.
4. After all 120 decisions, choose **Export review**, then provide the JSON path.

No test answers have been filled on the user's behalf. Skipping an image is a
valid decision, and will reduce the final cohort instead of fabricating a label.

## Import and train after review

From `services/ai`, replace the human-review path with the actual exported file:

```powershell
.\.venv\Scripts\python.exe -m app.training.characteristic_review_pack import `
  --pack .data/characteristics-review-v2 `
  --agent-review .data/characteristics-review-v2/agent-review.json `
  --human-review "C:\path\to\your-exported-review.json" `
  --output .data/datasets/downloaded-items-v1/cpu-characteristics-reviewed-v2
```

The importer must succeed before starting the final run. Output paths must be
new. If a failed run created an output directory, choose a fresh suffix and use
that same new manifest path in the training command.

```powershell
.\.venv\Scripts\python.exe -u -m app.training.train_item_attributes `
  --manifest .data/datasets/downloaded-items-v1/cpu-characteristics-reviewed-v2/manifest.jsonl `
  --output .data/candidates/item-characteristics-cpu-v2 `
  --initialize-from .data/candidates/item-object-cpu-v1 `
  --freeze-object-head --cache-frozen-features `
  --epochs 8 --batch-size 16 --seed 42 --device cpu --cpu-threads 4 `
  --acknowledge-source-permission
```

Initialization uses the existing local candidate. No download is required.
Training does not change `.env` or deploy the output. Review the candidate's
`deployment-review.json` before considering a separate activation decision.

Each appearance label needs all of the following at the existing 0.70 threshold:

- At least 50 positive and 50 negative reviewed training examples.
- At least 10 positive and 10 negative examples in **each** evaluation cohort.
- Precision of at least 0.85 and recall of at least 0.60 in **both** validation
  and test.

Failing labels stay unsupported with explicit reasons. These gates identify
public-dataset candidates for deployment review; they are not evidence of
authenticity, ownership, condition or real-listing accuracy. Thresholds were not
lowered to increase coverage.

## Verification

Private execution evidence is under `.data/testing/item-characteristics-v2/`.

- Isolated full API suite: **951 passed, 3 skipped**, no failures.
- Full AI suite: **740 passed**, with four existing dependency or sparse-fixture
  warnings. Added tests cover tampered selection/permissions/images/crops,
  existing-output preservation, incomplete reviews, hidden/unknown masking,
  foreground failures, metric gates, lineage and frozen training/export.
- Full Flutter suite: **1,209 passed, 3 skipped**; analysis: no issues found.
- Main and admin web builds and Android debug build passed. Existing web
  Cupertino-icon font and Android Kotlin plugin notices remain.
- Generated-photo browser checks passed: local image loading, blind human page,
  keyboard navigation, save/resume, wrong-stage rejection and completed export.
  Layouts were checked at 360/390/1024/1440 pixels and 200% text size; the mobile
  appearance selectors wrap so their selected state remains readable.
- A six-photo, one-epoch full-EfficientNet execution check passed training,
  cached evaluation, normal loading and TorchScript export. Encoder/object
  tensors and object logits stayed exactly equal to the parent; appearance
  heads changed; insufficient labels remained unsupported. The standalone
  evaluator also ran. This is execution evidence only, not the final v2 model
  or a meaningful accuracy result; it used old reviewed photos, not the 120 new
  human test images.
- All 1,320 prepared source copies retained their original hashes. Actual
  source groups were unique, fresh holdouts and cross-split near-duplicate
  checks passed. All **25 protected files** retained their checksums: 13 deployed
  model files, 11 active-candidate files and the private AI configuration.

Device walkthroughs and real-photo evaluation were not performed as part of
this preparation.

## Commit message

```text
feat(ai): prepare reviewed appearance data and preserve item-type predictions

- add portable offline annotation pages with a separate blind human test review
- validate source permissions, crop fingerprints, review completeness and leakage
- freeze the encoder and object head for isolated CPU appearance training
- gate appearance support on per-label counts, precision and recall
- retain initialization ancestry, review evidence and candidate-only exports
- show one possible-item headline and neutral wording for model disagreement
- document pending human review, dataset shortfalls and verification results
```
