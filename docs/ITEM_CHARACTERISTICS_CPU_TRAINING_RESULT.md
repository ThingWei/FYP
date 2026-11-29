# Item characteristics: CPU training

This report covers the earlier v1 diagnostic candidate. For the expanded
reviewed-data preparation and the pending 120-photo human review, see
[the v2 report and next steps](ITEM_CHARACTERISTICS_REVIEW_V2_RESULT.md).

This work adds a small experimental colour, shape and visible-part training set.
The current app model remains the separately trained item-type model. Training a
candidate does not deploy it or establish authenticity, ownership or condition.

## Reviewed data

User permission to use the downloaded sources for internal FYP research was
already recorded. The subsequent request extends training to characteristics.
The original source-review and attribution files are retained; the added review
records that scope without inventing new publisher permissions.

The new private dataset is
`services/ai/.data/datasets/downloaded-items-v1/cpu-characteristics-reviewed-v1/`.
It contains **2,640 object examples from 2,501 source files**: 1,823 training,
379 validation and 438 test examples. Original source groups and splits remain
unchanged. Two newly found source/label failures were excluded: a suitcase
labelled as a T-shirt and a toy-style computer outside the reviewed laptop scope.
The original object dataset is preserved.

Codex visually inspected 188 actual preprocessed CNN crops. Of these, 186 receive
explicit annotations; the two exclusions receive reasons. This is one automated
assistant's visual review, **not independent expert ground truth**. Remaining
unreviewed characteristics stay unknown, rather than becoming negative labels.
The annotated subset has 94 training, 45 validation and 47 test photos.

- Colour means prominent target material/housing colour. People, background,
  digital screen content and minor logos are excluded. Ambiguous shades remain
  unknown. Colour is masked if foreground extraction is not established.
- Shape describes the visible main-body outline. Partial or fragmented outlines
  remain unknown. Multiple reviewed geometries may coexist.
- Parts describe clearly visible physical features. Hidden/rear/interior parts
  are not treated as absent. A collar means a folded garment collar, and a
  keyboard means a physical key array.

Eight colours, four shapes and six parts have reviewed positive **and negative**
examples in each split. That is a coverage check, not an accuracy guarantee:

| Head | Labels with all-split coverage |
|---|---|
| Colour | Black, white, grey, red, green, blue, purple, pink |
| Shape | Rectangular, circular, elongated, irregular |
| Part | Screen, buttons, keyboard, sleeves, collar, earcups |

Other vocabulary entries remain unsupported. In particular, the few rear-camera,
touchpad, brown/orange and oval examples do not establish all-split coverage.
No characteristic coverage is claimed across all 22 subcategories or 83 types.

Review records, crop fingerprints, uncertainty notes, numbered sheets and source
file fingerprints are private under
`services/ai/.data/characteristics-review-v1/`. The reusable preparation command
checks explicit permission, manifest/image/crop fingerprints, vocabulary, split
preservation and unknown-value masking before exporting a new dataset. It never
imports publisher colour values as truth or infers parts from the object class.

## Training and reproduction

Run from `services/ai` using a **new** output name:

```powershell
.\.venv\Scripts\python.exe -u -m app.training.train_item_attributes `
  --manifest .data/datasets/downloaded-items-v1/cpu-characteristics-reviewed-v1/manifest.jsonl `
  --output .data/candidates/item-characteristics-cpu-v1 `
  --epochs 8 --batch-size 16 --seed 42 --device cpu --cpu-threads 4 `
  --initialize-from .data/candidates/item-object-cpu-v1 `
  --cache-frozen-features --acknowledge-source-permission
```

The frozen EfficientNet-B0 backbone starts from the validated item-type artifact.
Head label order must match. Prior training-item/hash overlap with the new
validation or test cohorts is rejected. All heads are trained jointly; no network
downloads or CUDA installation are required.

Frozen-feature caching computes the same deterministic image features once per
cohort, with the original foreground/crop transform. It preserves targets and
masks and cannot be combined with backbone fine-tuning. Test features are not
computed until the best checkpoint has been selected using validation loss.

Exports retain full CNN weights/TorchScript for normal inference and Grad-CAM,
metadata, configuration, source attribution, the row-level dataset manifest,
characteristic review, coverage, history and validation/test predictions.
Datasets and candidates are ignored by Git. Copy the complete private candidate
folder separately when moving it to another laptop; the source dataset and
attribution are needed to reproduce the experiment.

All public-source results are diagnostic. Low-resolution photos, approximate
foreground removal, small characteristic cohorts, sparse classes, source
correlations and unverified physical-item independence limit the conclusions.
Evaluation uses dataset crops (or whole images when no box exists), not a
validation of the full detector-to-CNN pipeline on new RentHub photos.
Real RentHub-photo performance remains **not evaluated**. No threshold is lowered
and no listing, source setting, payment or deployed artifact is changed.

## Execution results

The CPU run completed eight epochs with seed 42. Epoch **7** was retained by
validation loss. Candidate version: **`attribute-cnn-19236572bce2`**.
Complete artifact directory:
`services/ai/.data/candidates/item-characteristics-cpu-v1/`.

At the unchanged 0.70 attribute threshold:

| Head | Test photos with reviewed labels | Diagnostic result |
|---|---:|---|
| Item type | 438 | Accuracy 92.24%; macro-F1 0.9004 |
| Colour | 36 | Macro-F1 0.1668 across eight covered colours |
| Shape | 43 | Macro-F1 0.9135 across four covered shapes |
| Visible part | 44 | Macro-F1 0.7046 across six covered parts |

Attribute means above use only labels with positive/negative coverage in all
splits. Unknown values are excluded, so per-label sample counts differ. The
complete reports retain precision, recall, positive/negative counts and confusion
matrices. These scores are not percentages of authenticity or estimates of
real-world accuracy.

Colour is weak: grey, red, blue, purple and pink had zero test recall at this
threshold; black/white/green recall was also limited. Earcups had zero recall.
Some apparently strong results have very small samples: circular shape has only
two positive test examples; buttons have five positive and three negative
examples. The original object candidate scored 91.78% accuracy on the same
438-example object cohort. The difference is descriptive, not proof of a
general improvement.

**Do not deploy this candidate as a reliable characteristic model yet.** Keep the
current item-type artifact active. Add substantially more reviewed, balanced
characteristic examples, including real item photos with varied backgrounds and
angles. Reserve a new untouched evaluation set before making independent
improvement claims informed by these diagnostic failures. Do not compensate for
missing evidence by merely lowering confidence thresholds.

The full AI regression suite passed **715 tests**, with four existing dependency
or sparse-pricing-fixture warnings. Tests cover explicit annotation/permission
gates, image/crop changes, vocabulary, duplicate review records, unknown masking,
positive/negative support, frozen-feature output/gradient equivalence and
warm-start leakage rejection. No application UI or API behaviour was changed by
this training task, so Flutter/API builds were not needed for these changes.

The exported full model and TorchScript matched eager/cached predictions on three
predetermined reviewed held-out photos. Real inference produced Grad-CAM and
characteristic outputs. A separate frozen-artifact evaluation reproduced the
saved object confusion matrix and all per-attribute test metrics. The candidate's
`deployment-review.json` records its experimental, not-recommended status.
All **25 protected files** retained their checksums:
13 deployed model files, 11 files in the active object candidate and the private
AI configuration. Original manifest bytes, copied image bytes, split assignments
and all non-attribute source fields were also preserved. Unreviewed examples
received no characteristic labels.

Private logs, verification summaries, frozen evaluation and checksum evidence:
`.data/testing/item-characteristics-training-20261128/`.

```text
feat(ai): train an isolated CPU item-characteristic candidate

- apply explicit crop-reviewed attributes with source and split integrity gates
- require positive and negative attribute coverage across all three cohorts
- add safe candidate warm starts and equivalent frozen-feature CPU caching
- retain annotation lineage, dataset manifests and per-attribute confusion matrices
- document diagnostic results, weak colour recognition and unchanged active models
- verify annotation gates, cache equivalence and warm-start leakage protection
```
