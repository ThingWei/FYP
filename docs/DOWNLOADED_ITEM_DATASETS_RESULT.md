# Downloaded item datasets: preparation and review

This work inspects the three locally downloaded datasets and prepares review
inputs for the existing item-attribute CNN. It does not train or deploy a model.
Original downloads and deployed artifacts remain unchanged.

## Actual local findings — 27 November 2026

| Download | Image files | Proposed CNN examples |
|---|---:|---:|
| Kaggle electronics | 100 | 117 object crops from 80 images |
| Roboflow Electronics Devices v5 | 3,547 | 3,750 object crops from 3,026 images |
| Fashion Product Images Small | 88,882 across two mirror directories | 17,755 products, importing each product ID once |

Total: **21,622 proposed examples across 14 catalogue types**, not 21,622
independent physical items. Proposed mappings touch nine of the 22
subcategories; all 22, including zero-count gaps, appear in the private report.
The proposals have not been approved as training/evaluation evidence.

### Reviewed CPU preparation — 28 November 2026

The original audit and pending preparation above remain preserved. After the
user confirmed source licence/attribution requirements for internal FYP use,
the acknowledgement, dataset credits and scoped technical review were recorded
privately in `datasets/downloaded-items-v1/review-decisions-20261128/`.
This confirmation is not inferred from internal use alone or presented as an
independent legal/individual-image rights certification.

All mappings and schema/crop checks were reviewed, plus 55 stratified visual
examples. Not every photograph was manually reviewed. The smartwatch class was
withheld because ordinary-style watches in the sample do not establish smart
functionality. Two unclear/incorrect sample crops were also withheld.

The new `cpu-object-reviewed-v1/manifest.jsonl` is **ready for the recorded
public-dataset item-type experiment**: 2,642 examples from 2,503 image files,
split into 1,824 training / 380 validation / 438 test examples. It passes the
actual training loader, including its source-group, decoded-image and perceptual
hash leakage checks. Attribute heads remain masked. Controllers have no test
examples and cannot be advertised as supported; tiny cohorts do not prove
reliable coverage.

Training metadata and the separate evaluator now retain the diagnostic scope.
The report includes `testEvaluation`; `independentTest` stays null for these
public source-group manifests. Physical-item independence and real rental-photo
evaluation are explicitly unverified/not evaluated. Source reviews and attribution
are copied into new candidates rather than discarded during export.

A 13-image CPU input/gradient smoke check passed with zero optimizer steps and
no saved model weights. **698 AI tests passed** (four existing dependency/sparse
fixture warnings). All 13 deployed model files retained their checksums. No full
dataset training run or deployment was started. See the
[working CPU command](ITEM_CNN_CPU_TRAINING.md).

- The fashion download has 44,441 image names repeated in two directories; across all its files there are 43,661 unique decoded images. Duplicate product images still require grouping even after removing directory mirrors.
- Fashion images are mostly **60 × 80 pixels**. All 17,755 proposed fashion examples have a shorter dimension below 64 pixels. They may support coarse object/colour experiments but cannot supply reliable fine-part detail.
- **220 candidate groups cross Roboflow's publisher splits.** These are source-filename/perceptual review signals, not 220 confirmed duplicate groups. Its 3,547 images have distinct decoded hashes; different exports/views can nevertheless be related. Two cross-dataset perceptual groups also require inspection and may be false positives.
- **19 electronics XML files** disagree with the actual image dimensions and are excluded. Their boxes are not automatically rescaled or rotated.
- **22 malformed fashion CSV rows** and five metadata entries without images are excluded. Unquoted commas are not silently repaired into potentially shifted labels.
- Controllers have only **14 proposed crops** and formal jackets only **eight**. Such small cohorts cannot establish reliable coverage.
- Shape/component annotations are absent. Proposed colour entries are positive dominant-colour metadata only; reviewed negative colour labels are absent too.

Private run directory:
`services/ai/.data/downloaded-attributes-review-20261127-232125/`.
The directory is ignored by Git and contains local source paths. Keep the
private inventory/review files out of shared public reports.

## Sources and outputs

- [Kaggle electronics](https://www.kaggle.com/datasets/dataclusterlabs/electronics-mouse-keyboard-image-dataset): VOC XML object labels and boxes.
- [Roboflow Electronics Devices v5](https://universe.roboflow.com/project-nag8n/electronics-devices-dl7zs/dataset/5): COCO object labels and boxes; bundled README declares CC BY 4.0.
- [Fashion Product Images Small](https://www.kaggle.com/datasets/paramaggarwal/fashion-product-images-small): article-type and dominant-colour metadata. The local archive has duplicate image directories.

Public availability and a publisher's licence declaration are recorded separately
from completed permission/attribution review. No review is inferred from a
download or a hash.

The new `app.training.audit_downloaded_item_datasets` command produces a private,
non-overwriting output directory with:

- `suitability.json`: actual source counts, mappings, gaps across all 22 subcategories, invalid data and split-overlap review groups.
- `review-before-training.jsonl`: one proposed target per applicable source object/product, retaining publisher splits and source colour text. Fashion mirror copies do not become extra training examples.
- `source-inventory.json`: image checksums, decoded-image checksums, dimensions and annotation checksums for reproducibility and source-preservation checks.
- `labels.json` and `README.md`: existing vocabulary and review instructions.

The pack has no approved physical-item IDs or training splits. Permission,
attribution, grouping and label-review flags remain false. The training loader
rejects it. No images are copied into a trainable dataset automatically.

## What can be learned

These sources can support a partial object-recognition experiment after review.
Fashion metadata supplies proposed positive dominant-colour labels, without
establishing that other colours are absent in the photograph. It must not be
treated as complete multi-label colour supervision.

No shape/component labels or authenticity labels are present. Do not infer
components from an object class, label unmentioned attributes as absent, or
claim real rental-photo accuracy from public-data tests. Unreviewed source
splits do not prove physical-item independence. Small images/crops also require
quality review; resizing cannot recover missing detail.

## Review checklist

1. For each source, record the licence/terms, permitted FYP use, required attribution and the reviewer's decision.
2. Review the proposed object/colour mappings against images; retain original source labels. Ambiguous or unsupported products remain excluded.
3. Review exact copies, common source IDs and perceptual matches, then group all views/copies of one physical item in one split. Check other near duplicates and related products manually too.
4. Assign independent training/validation/test groups. Collect new rental-item photos separately for real-world evaluation.
5. Add assessable positive/negative colour, shape and component annotations where needed. Leave unknown and obscured values masked.
6. Prepare a fresh manifest in a separate private directory. Train an isolated candidate only after the reviews, then evaluate before any explicit deployment.

## Validation

Focused source-audit and existing local-CNN regression tests: **22 passed**.
Checks cover source preservation, mirror deduplication, changed Roboflow export
names, cross-dataset copies, multi-object/label conflicts, invalid boxes and
image sizes, path traversal, malformed CSV rows, missing images, all-22 coverage,
unknown-attribute masking, training rejection and non-overwriting output.

After the real audit, **92,634 source image/annotation files** were rehashed:
none changed. All **13 files under the deployed model directory** matched their
preparation-start checksums. Verification evidence is stored privately in
`.data/testing/downloaded-attributes-20261127-232125/preservation.json`.

No Flutter/API screens, live records, private environment configuration, external
provider requests or fitted weights were changed by this preparation.

## Commit message

```text
feat(ai): prepare auditable review packs for downloaded item datasets

- inspect Kaggle VOC, Roboflow COCO and fashion metadata without changing sources
- propose conservative catalogue and colour mappings with all-category gap reports
- detect mirrored images and related groups across publisher splits and datasets
- preserve unknown attributes and require source, label and grouping review
- add source-preservation, leakage, malformed-input and output-isolation tests
- document dataset limitations and the separate candidate-training workflow
```
