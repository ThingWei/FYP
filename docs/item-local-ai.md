# RentHub local-first item assessment

OpenCV quality checks → custom YOLO (plus explicitly attributed local supplements) → existing photo-risk CNN → attribute CNN → local routing policy → optional Gemini → administrator decision.

## Current readiness

The deployed custom YOLO has 16 labels. It and the existing EfficientNet photo-risk model are preserved. The latter's embedded evaluation is **synthetic-only**, not independent proof of performance on real rental photos. The new attribute network is implemented but **not trained**: this checkout has no reviewed attribute dataset and its Python environment has no CUDA GPU. No attribute weights, predictions, heatmaps or accuracy figures have been fabricated.

The attribute model targets the existing 83 unique catalogue types. Begin with genuine representative types and expand as data becomes available. The loader and UI expose only types with training, validation and test evidence as supported. This does not certify their real-world accuracy.

## Configure and run

Existing API/AI startup instructions still apply. Restart both services and rebuild the Flutter application after these changes. No new runtime production packages were added.

Optional AI-service environment settings (do not put credentials in tracked files):

```text
ITEM_ATTRIBUTE_MODEL_DIR=models/item_attributes
ITEM_YOLO_ROUTING_THRESHOLD=0.65
ITEM_CNN_OBJECT_THRESHOLD=0.70
ITEM_CNN_ATTRIBUTE_THRESHOLD=0.70
```

The existing photo-risk threshold remains 0.65 with its original risk interpretation. These routing cutoffs are not accuracy measurements. Invalid threshold values use the documented defaults. Tune on validation data, freeze configuration, then evaluate on independent test items.

Owner listing details → **Run local assessment** explicitly runs local inference and stores feedback before submission. Viewing photo checks starts no cloud inference. Owners can edit their draft and replace photos using the existing workflow. Submission queues Gemini only when the saved local policy requires it. Administrator listing details show local evidence before supplementary Gemini results; existing approval controls remain the final decision.

## Dataset preparation and annotation

Run from `services/ai` using its Python environment:

```powershell
.\.venv\Scripts\python.exe -m app.training.prepare_item_attributes --output .data/attribute-preparation
```

The output contains the versioned 83-type/attribute vocabulary and a JSON annotation template. Use a fresh output directory for each run. Put reviewed images below the directory containing `manifest.jsonl`; one JSON object per line:

```json
{"path":"images/camera-01-front.jpg","item_id":"camera-01","split":"train","source":"local_reviewed","license":"owner_permission","license_reviewed":true,"object":"camera","box":[0.1,0.1,0.9,0.9],"colour":{"black":"visible"},"shape":{"irregular":"visible"},"element":{"lens":"visible","ports":"obscured"}}
```

- Label what the image actually shows. The object label must be a catalogue key from `labels.json`. Do not derive labels from listing selections or Gemini output.
- Boxes are normalized `[left, top, right, bottom]`. Annotate the whole target item. Include multi-object scenes, different viewpoints, lighting and contrasting backgrounds; evaluate detector-produced crops as well as annotated crops.
- Colour, shape and element heads are **multi-label**. Several colours or shapes can coexist. Shape describes visible geometry, including rectangular, circular, cylindrical and irregular forms.
- Attribute states are `visible`, `absent`, `unknown`, `obscured`. Annotate `absent` only when assessable. Unannotated, unknown and obscured attributes are masked out of loss and evaluation. Current inference exposes confident visible predictions and abstains otherwise; it does not claim to distinguish missing components from occlusion.
- Keep every view, derivative and source-image crop of one physical item in one split. Use global physical-item IDs, not filenames. Public images often lack reliable physical-item IDs: conservatively group matching source images and manually review other suspected duplicates.
- Use `train`, `validation`, `test`. Test photographs must be independent physical items. Reserve local photos for independent evaluation; public-only tests are explicitly labelled as such. Exact decoded-image and identical perceptual hashes crossing splits are rejected. Also manually inspect near duplicates and related public-source images; hash checks alone cannot prove independence.
- Annotate optional parts only when visible/assessable. No rule inserts smartphone ports, bicycle wheels or other attributes into inference output.

### Public data and licensing

[VAW official documentation](https://github.com/adobe-research/vaw_dataset) supplies object instances, boxes and explicitly positive/negative attributes. The [Adobe research licence](https://github.com/adobe-research/vaw_dataset/blob/main/LICENSE.md) restricts its materials to **noncommercial research**; this is suitable only within applicable FYP research permissions, not unrestricted commercial deployment. Visual Genome source-image terms and attribution must also be reviewed for the specific images. The importer intentionally leaves `license_reviewed=false` and splits unassigned until reviewed; public availability does not establish permission or label compatibility.

The importer accepts existing VAW annotations, existing images and a human-reviewed object-name → catalogue-key mapping. It downloads nothing:

```powershell
.\.venv\Scripts\python.exe -m app.training.prepare_item_attributes --output .data/vaw-review --vaw PATH_TO_VAW.json --images PATH_TO_VG_IMAGES --mapping PATH_TO_REVIEWED_MAPPING.json
```

Supplement catalogue gaps and visible-part labels manually. VAW does not establish coverage of RentHub's complete catalogue. Generate a coverage report after review:

```powershell
.\.venv\Scripts\python.exe -m app.training.prepare_item_attributes --output .data/attribute-coverage --manifest .data/reviewed-items/manifest.jsonl
```

## Train, evaluate and load a candidate

Use `services/ai/notebooks/train_item_attributes.ipynb` on a GPU computer or Colab. Supply the checkout and reviewed dataset yourself. The notebook does not purchase compute or contain pre-filled results. Local scripts also work on CPU, with longer training time.

```powershell
.\.venv\Scripts\python.exe -m app.training.train_item_attributes --manifest .data/reviewed-items/manifest.jsonl --output .data/candidates/attributes-v1 --epochs 15 --batch-size 16 --allow-download --acknowledge-source-permission
.\.venv\Scripts\python.exe -m app.training.evaluate_item_attributes --manifest .data/reviewed-items/manifest.jsonl --model .data/candidates/attributes-v1 --output .data/attribute-evaluation-v1.json
```

The explicit download flag permits ImageNet initialization only; runtime inference never downloads weights. The shared EfficientNet-B0 backbone initially stays frozen; `--fine-tune` enables backbone training. Cross-entropy trains object classification; masked binary cross-entropy trains the other heads. There is no colour-changing augmentation that could corrupt colour labels.

Training exports `weights.pt`, `model.ts`, `metadata.json`, coverage, loss/accuracy history, validation predictions and independent test predictions. The checkpoint is selected on validation loss, never test performance. Evaluation reports object accuracy, precision/recall/F1, confusion matrix, per-class counts, per-attribute metrics and actual-label/prediction comparisons. The validation-only confidence sweep supports object-threshold tuning; attribute scores are included for further validation analysis.

Review results and limitations, then set `ITEM_ATTRIBUTE_MODEL_DIR` to the complete candidate directory. Use a new immutable directory for each model. The loader checks architecture, preprocessing, head dimensions, finite logits, evaluation presence and weight SHA-256. Existing deployed models are never overwritten by training. Weight/metadata/routing fingerprints invalidate old local evidence and queued cloud snapshots when a new runtime is observed.

Foreground removal uses deterministic OpenCV GrabCut on the selected crop and is approximate. Colours are withheld when no foreground estimate is established. CNN inference does not receive the selected listing category. Crops are selected by detector confidence, with full-image fallback explicitly labelled. Grad-CAM is computed from gradients of the actual selected logit and actual CNN input. A zero/nonpositive activation produces an unavailable visualization, not a simulated heatmap. Only the object and one confident attribute are visualized per photo to bound CPU and storage use.

## Demonstrate without Gemini

```powershell
.\.venv\Scripts\python.exe -m app.training.demo_item_local --images .data/demo/front.jpg .data/demo/back.jpg .data/demo/detail.jpg --category Devices --subcategory Cameras --product-type camera --output .data/demo-local-01
.\.venv\Scripts\python.exe -m app.training.demo_item_local --inventory-only --output .data/model-inventory-01
```

The demo has no provider execution path. It writes actual local results and JPEG evidence. Before attribute training it reports “Attribute model not trained”; after loading a compatible candidate it includes genuine predictions and Grad-CAM. Inventory mode reports model readiness and available existing YOLO training-run metrics, clearly separated from independent test accuracy. A successful demonstration is not a model evaluation.

From `services/api`, `node src/scripts/reportItemAi.js --output PATH_TO_NEW_REPORT.json` reads genuinely stored assessments/jobs and produces image counts, fallback reasons, attempted provider calls, measured timings and disagreement examples. It makes no provider calls and includes no invented measurements. Current-assessment and historical-job cohorts remain separate; unavailable timings are null. YOLO mAP is reported only from real available annotations/training results, not inferred from confidence scores.

## Routing, freshness and access

`renthub-local-first-v1` is the centralized Python decision policy. Node consumes its structured result, checks its bound input fingerprint, and enforces it for submission, retries, recovery and workers. All confident compatible required evidence skips Gemini. Missing optional attributes do not trigger it. Confident compatible general YOLO labels need not identify brands or exact catalogue variants. When both models agree on an incompatible object, retain the mismatch and send to administrator review without requesting a different cloud answer. Unsupported categories, uncertainty, unavailable required models and disagreement can trigger fallback; high photo-risk warnings survive every fallback.

Fallback responses include `not_required`, `required_pending`, `completed`, `unavailable`, `failed`, `disabled`, plus actual routing reasons. Existing provider quota, timeout and platform-controlled photo-processing authorization remain in place; legacy owner consent records are preserved but no new consent UI is introduced.

Evidence is bound to owned upload fingerprints, relevant listing inputs, model evidence, runtime fingerprints, policy and timestamp. Old jobs are rechecked before provider calls and before saving results. Local saves use optimistic concurrency. Public listing responses expose only an assessment summary; full evidence and history are available to the owner and authorized administrators. Administrator sanitisation explicitly allows the bounded photo evidence without relaxing KYC/OCR privacy.

The FastAPI cloud endpoint also checks local fallback eligibility. A bounded five-minute cache contains only actual local routing decisions keyed by image contents and runtime fingerprint; cache misses run local assessment first. Calling the cloud endpoint directly cannot skip this check.

## Remaining manual work

Collect and label genuine photos; review public-source permissions and label mappings; run GPU training; examine independent performance and error cases; load the evaluated candidate; run demonstrations on new physical items. Continue expanding until each of the 83 target types has adequate evidence. No full-catalogue recognition claim is justified yet.
