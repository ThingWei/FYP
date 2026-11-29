# Visible item descriptions

29 November 2026

The owner/admin photo-check panel now presents **Colour**, **Shape** and
**Visible parts** in the existing compact **Visible characteristics** section.
It does not display a model name or add a duplicate paragraph when the local
description is available. Existing item-type checks and optional Gemini review
retain their current responsibilities.

## Implementation and source records

The description component is a pretrained local image-caption model, separate
from the project's trained EfficientNet attribute CNN. Its outputs are stored in
`images[].visibleDescription`, **not** attributed to `attributeCnn`. No CNN
accuracy, training or authenticity claim is attached to generated descriptions.
Developer records retain the source, pinned revision, artifact hashes, crop,
timing, raw bounded caption and whether a cached result was used. Administrator
projections exclude raw captions, paths, tokens and unapproved metadata.

The native checkpoint is
[`florence-community/Florence-2-base`](https://huggingface.co/florence-community/Florence-2-base),
revision `00921df66db728a9ceb750f5eca43e5c203a2051`, converted from
[`microsoft/Florence-2-base`](https://huggingface.co/microsoft/Florence-2-base).
The publisher declares MIT licensing; its model card is retained with the
downloaded bundle. The integration follows the
[native Transformers documentation](https://huggingface.co/docs/transformers/v4.57.1/en/model_doc/florence2).

The optional dependency is pinned in `services/ai/requirements-item-description.txt`.
Existing Torch and Pillow are reused. The installer downloaded twelve allowlisted
files from the pinned public revision, retained their SHA-256 values and rejected
non-native configurations. Inference uses native classes, safetensors,
`local_files_only=True` and `trust_remote_code=False`. Listing photos are processed
locally. No Gemini call is made by this component.

## Behaviour and limits

- The highest-scored valid detector crop is used, with full-image fallback.
  Selected listing names, brands and category text are not supplied to the
  caption model. The original crop is used, without colouring it through
  background-removal processing.
- Only explicit colour, shape and part words are extracted. Scene/background,
  printed-logo and uncertain/negated statements are filtered conservatively.
  There is no mapping that assumes a phone must be rectangular or headphones
  must be black. Unmentioned attributes remain unidentified.
- The trained CNN continues to supply item-type evidence and its supported
  appearance predictions. A generated trait is preferred when present; missing
  description fields can retain available CNN traits. The underlying records
  remain separate so disagreements can be inspected rather than rewriting the
  original predictions.
- Descriptions never change category matching, payment/listing approval,
  photo-risk findings, authenticity status or Gemini opt-in eligibility.
- CPU float32 generation is deterministic, with one concurrent caption request,
  at most 96 generated tokens and a cooperative six-second generation budget
  per photo. Optional description time shares an 18-second budget per listing.
  These are cooperative limits, not hard process-termination deadlines; model
  loading and an individual tensor operation can take additional time.
- A bounded 24-entry memory cache stores results keyed by actual crop content,
  shape and model version. Concurrent requests can return a safe unavailable
  description while existing checks continue. There is no disk photo cache.
- Disabled, missing, busy, exhausted-budget and failed descriptions preserve
  the existing photo-check results. Error messages contain no provider or
  server details. A missing trait is not an authenticity failure.
- Bundle contents, enablement, processor task and library version contribute
  to the runtime signature, invalidating stale stored checks when applicable.

Generated captions can still describe an item incorrectly or confuse a feature
with its surroundings. Three working examples are **functional execution
evidence**, not a benchmark or proof of full-catalogue accuracy. Independent
real-rental-photo performance remains **Not evaluated**. The trained CNN's
evaluation reports do not measure this description component.

## This laptop and another laptop

The local bundle is prepared under `services/ai/models/item_description/`.
That folder is ignored by Git. The current private AI configuration now includes:

```dotenv
ITEM_DESCRIPTION_ENABLED=true
ITEM_DESCRIPTION_MODEL_DIR=models/item_description
```

Other settings, including the chosen `ITEM_ATTRIBUTE_MODEL_DIR`, were preserved.
No existing model weights, listing records or dataset annotations were changed.

Stop the **original** launcher with Ctrl+C, rerun the usual `run-renthub.ps1`
command, then run **Photo checks** again on a listing. Reopening Flutter alone
does not reload the AI environment. Old saved checks are not bulk rewritten.

On another laptop, either copy the complete description bundle, including its
model card and metadata, or run the explicit one-time preparation from
`services/ai`:

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements-item-description.txt
.\.venv\Scripts\python.exe -m app.training.prepare_item_description `
  --allow-download --output models/item_description
```

Preparation refuses to overwrite an existing directory. Runtime does not
download missing files. Add the two settings above to that laptop's private AI
configuration. Turning the option off restores the existing CNN-only appearance
path; it does not alter the CNN artifact.

## Verification

Private logs and results are under `.data/testing/item-description-*`.

- Full AI suite: **750 passed**, four existing dependency/sparse-fixture warnings.
- Isolated API suite: **952 passed, 3 skipped**, no failures; no shared database
  writes or external provider deliveries.
- Full Flutter suite: **1,212 passed, 3 skipped**. Final focused photo-check
  tests were repeated after making the description view compact.
- Flutter analysis: no issues after correcting a local display variable and
  adding the required conditional braces.
- Main/admin web and Android debug builds passed. The existing Cupertino
  icon-font and Android Kotlin plugin notices remain.
- Actual local model loading and inference passed on existing public-source
  photos. An integrated three-photo check retained ready CNN results and
  returned three ready descriptions in **15.62 seconds** in a separate CPU
  process with four Torch threads. HTTP requests were disabled in that process.
  This timing is specific to that run; it is not an app-wide performance claim.
- A checked black-headphone photo produced black colouring, a curved shape,
  earcups and a headband. Raw captions and parsed fields were retained privately.
- Tests cover disabled/missing artifacts and dependencies, fingerprints, crop
  selection, background/uncertainty filtering, no inferred class attributes,
  cache bounds, concurrency/budget fallback, unchanged local routing, source
  separation, safe admin projections and old Flutter response compatibility.
- All **24 previously protected model files** retained their checksums. The
  private environment change was limited to the two description settings. The
  separate freshly trained appearance candidate was not modified or deployed
  by this integration.

No live phone/admin walkthrough or stored-listing reassessment was performed.
The running service needs its normal launcher restart to load the new settings.

## Commit message

```text
feat(ai): add offline visible item descriptions to photo checks

- prepare pinned local caption weights with native offline loading and hashes
- extract explicit colours, shapes and parts without altering CNN predictions
- retain description provenance separately from trained-model evidence
- bound CPU generation, cache results and preserve checks when descriptions fail
- show compact appearance rows without model names or duplicate descriptions
- preserve Gemini opt-in routing, privacy rules and existing model artifacts
- document setup, functional checks, source attribution and evaluation limits
```
