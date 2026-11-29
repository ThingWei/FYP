# Train the item CNN on CPU

For visible descriptions without another training run, the optional local
description component is now prepared and enabled for the next AI-service
restart. See [Visible item descriptions](VISIBLE_ITEM_DESCRIPTIONS_RESULT.md).
It is separate from the trained CNN; the training commands below remain useful
for improving the project's own appearance classifier.

## Train colour, shape and visible parts now

The direct-training dataset is prepared: **929 training, 184 validation and
47 previously reviewed diagnostic test photos**. No further user annotation is
required to start this run. Twelve training photos near the reused diagnostic
test were excluded. The separate 120-photo fresh test pack is untouched and
optional for later evaluation; it is not required for this command.

Run this entire block in PowerShell:

```powershell
cd C:\Users\weith\FYP\services\ai
.\.venv\Scripts\python.exe -u -m app.training.train_item_attributes `
  --manifest .data/datasets/downloaded-items-v1/cpu-appearance-direct-v1/manifest.jsonl `
  --output .data/candidates/item-appearance-cpu-v2 `
  --initialize-from .data/candidates/item-object-cpu-v1 `
  --freeze-object-head --cache-frozen-features `
  --epochs 8 --batch-size 16 --seed 42 --device cpu --cpu-threads 4 `
  --acknowledge-source-permission
```

This trains the three appearance heads and preserves existing item-type
predictions. The diagnostic test was used in the earlier appearance experiment,
so results are not a fresh independent benchmark. Unclear labels remain masked.
Only labels meeting the recorded sample-count and performance gates are marked
supported. Training saves a separate candidate; it does not change the running
app or guarantee that every colour/part can be identified. Keep the terminal
open until **Candidate exported** appears. If the output folder already exists,
use a new output name instead of deleting or overwriting it.

## Original item-type run and background

The original item-type model is already trained and active. Characteristic
training uses a **separate** dataset and candidate; see
[the characteristic training report](ITEM_CHARACTERISTICS_CPU_TRAINING_RESULT.md).
The commands below describe the original object-only run. Existing output
directories cannot be reused or overwritten.

If Photo checks does not describe colour or shape, the configured
`item-object-cpu-v1` model supports **item type only**. Training a separate
candidate does not switch the app to it. The appearance panel now shows Colour,
Shape and Visible parts explicitly, with a short description when actual
predictions exist. Unknown details remain **Not identified**.
See [appearance display and model status](ITEM_APPEARANCE_DISPLAY_RESULT.md).

**Ready for your internal FYP item-type experiment.** Your source-use confirmation
was recorded on 28 November 2026. The reviewed manifest passes the training loader
and a CPU input/gradient smoke check. No CUDA setup or manual JSONL writing is needed.

## Start training

Run in PowerShell:

```powershell
cd C:\Users\weith\FYP\services\ai

.\.venv\Scripts\python.exe -u -m app.training.train_item_attributes `
  --manifest .data/datasets/downloaded-items-v1/cpu-object-reviewed-v1/manifest.jsonl `
  --output .data/candidates/item-object-cpu-v1 `
  --epochs 8 --batch-size 16 --seed 42 --device cpu --cpu-threads 4 `
  --acknowledge-source-permission
```

Leave the terminal open. Startup, manifest checking and model loading now print
their stages. Training/validation print batch counts, elapsed time and a rough
remaining-time estimate based on batches already processed. The first and last
batch always print; intermediate progress prints every ten batches or after ten
seconds between completed batches. Each epoch also prints its result summary.
Cached EfficientNet-B0 initialization is used; no model download is
required on this laptop. Full-run time has not been measured. Use
`train_item_attributes.py` for this CNN; `train_tabular_models.py` is for pricing
and recommendation.

If an older run is already active, press **Ctrl+C once** before restarting with
the updated script. `KeyboardInterrupt` means the run received an interruption,
usually Ctrl+C; it is not a dataset rejection. Interrupted runs now show a short
message. No partial run is treated as a finished model, and there is no automatic
resume. If export had already created a candidate folder, use a new output name.

PowerShell's `>>` is the normal continuation prompt for a multiline command.
For simpler pasting, this is the same command on one line (run from `services/ai`):

```powershell
.\.venv\Scripts\python.exe -u -m app.training.train_item_attributes --manifest .data/datasets/downloaded-items-v1/cpu-object-reviewed-v1/manifest.jsonl --output .data/candidates/item-object-cpu-v1 --epochs 8 --batch-size 16 --seed 42 --device cpu --cpu-threads 4 --acknowledge-source-permission
```

CPU image processing uses one OpenCV thread while PyTorch uses four by default,
avoiding competing large thread pools. The shared GrabCut/crop algorithm is
unchanged. `--log-every 1` prints every batch if desired. These settings apply to
the training process, not the running API/AI services.

The output is a new candidate; the app's deployed models are not replaced.
If that output directory already exists, choose a fresh name.

## Prepared dataset

The project copies are under `services/ai/.data/datasets/downloaded-items-v1/`.
All 92,636 copied files passed checksum verification (about 1.61 GB). Originals
remain in Downloads. These private files are ignored by Git; copy them separately
when using another laptop.

Use **`cpu-object-reviewed-v1/manifest.jsonl`**. The earlier `cpu-object-v1`
preparation remains pending and is preserved unchanged.

The reviewed preparation has **2,642 examples from 2,503 image files**:

| Split | Examples |
|---|---:|
| Training | 1,824 |
| Validation | 380 |
| Test | 438 |

Each type is capped at 300 examples, with seed 42. Duplicate instances,
conflicting identical-crop labels and crops shorter than 32 pixels were excluded.
Related source images and matching loader hashes stay in one split.

Decisions and attribution are preserved in `review-decisions-20261128/` and copied
into the reviewed dataset. The acknowledgement records your confirmation of
source terms; internal use alone is not treated as a licence exemption.

## Scope and review limits

- Item type only: colour, shape and component annotations remain masked.
- Technical review covered all label translations, automated crop/hash checks
  and 55 visual examples. It did not manually verify every photograph.
- Smartwatch was withheld because several ordinary-style watch examples do not
  establish smart functionality. Two unclear/incorrect sample crops were excluded.
- Controllers have no held-out test example and will not be listed as supported.
  Jackets and other small cohorts cannot establish reliable coverage.
- Publisher-label noise may remain. Public source-group tests are diagnostic;
  physical-item independence and real rental-photo performance are unverified.
  These labels cannot establish authenticity.

See the private `preparation.json`, `source-review.json` and `ATTRIBUTION.md`
for the exact decisions and remaining limitations.

## After training

Review candidate metadata, coverage, history and predictions. For a separate
diagnostic report:

```powershell
.\.venv\Scripts\python.exe -m app.training.evaluate_item_attributes `
  --manifest .data/datasets/downloaded-items-v1/cpu-object-reviewed-v1/manifest.jsonl `
  --model .data/candidates/item-object-cpu-v1 `
  --output .data/item-object-cpu-v1-evaluation.json
```

The report uses `testEvaluation`; `independentTest` stays null for this public
source-group experiment. Deployment is a separate step.

## Connect a finished candidate to the app

Training creates a candidate and deliberately does not change the running app.
The local 28 November candidate completed eight epochs and passed weight-hash,
loader and inference checks. The private `services/ai/.env` now selects it:

```text
ITEM_ATTRIBUTE_MODEL_DIR=.data/candidates/item-object-cpu-v1
```

Stop the **original** RentHub launcher with Ctrl+C and rerun your usual command.
Starting another launcher may reuse the old AI process. Reopening the app or
Flutter hot reload does not reload the AI environment. In AI `/health`,
`item_verification_status.attributeCnn.status` should be `ready`, with version
`attribute-cnn-5338c7d63bb0`. Then run **Photo checks** again on the listing;
previously saved results are not retroactively rewritten.

This candidate has 12 supported item types and no supported colour/shape/part
attributes. Smartwatches were withheld and controllers lack a held-out test
example. Sparse types still have limited evidence. The separate photo-risk
model's real-photo warning remains appropriate; training item type does not
validate that model.

Saved public-source diagnostic accuracy was 91.8% across 438 test examples;
macro-F1 over represented test classes was 0.8612. These are public source-group
results, not real RentHub-photo accuracy or authenticity evidence. A real-photo
evaluation remains not evaluated. Keep the complete candidate folder intact
when moving to another laptop, and configure that laptop's AI environment too.

Activation evidence is private under
`.data/testing/item-cnn-activation-20261128/`. No weights were rewritten and no
provider inference was requested during activation checks. The existing service
is not stopped automatically: its original launcher owns shutdown/restart.

After the user restarted the original launcher, the running `/health` response
confirmed `ready` with the exact expected candidate version. The live local
`/verify/item` endpoint returned three ready CNN results on permitted public
headphone photos. No listing records were changed and no Gemini endpoint was
called. A fresh frozen-candidate diagnostic evaluation reproduced the saved
test confusion matrix; candidate file checksums remained unchanged.

## Preparation checks

The loader accepted all 2,642 examples. A 13-image CPU batch passed finite-loss
and gradient checks with zero optimizer steps and no saved model weights.
This verifies readiness, not training accuracy. The optional GPU installation
was cancelled; its unused environment was removed. The app environment and
deployed models are unchanged.

Private verification evidence: `.data/testing/cpu-manifest-review-20261128/`.

Progress/CPU execution verification: `.data/testing/item-training-progress-20261128/`.
A separate six-image, one-epoch full-EfficientNet execution smoke completed
training, validation, evaluation and export with real progress messages. Its tiny
result is execution evidence only, not a useful trained model or accuracy benchmark.
It is stored under the private testing directory and is never deployed.

Regression result for the progress fix: **702 AI tests passed**, with four
existing dependency/sparse-fixture warnings. The full-EfficientNet smoke
candidate also loaded through the normal loader, matched its TorchScript
outputs, and passed the standalone evaluator. All 13 deployed model files kept
their original checksums; the main `item-object-cpu-v1` run was not started by
this verification.

Suggested commit message for the progress fix:

```text
fix(ai): show item CNN training progress and bound CPU thread usage

- print startup, batch, validation and export stages with measured phase estimates
- limit competing OpenCV and PyTorch thread pools in the training process
- handle interrupted CLI runs with clear restart guidance
- cover progress, interrupt handling and export with isolated execution tests
```
