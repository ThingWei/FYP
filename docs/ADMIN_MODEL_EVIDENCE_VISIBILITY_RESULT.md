# Administrator photo-check evidence

Updated 5 December 2026.

## Behaviour

- Open a physical listing in the administrator portal. The first photo's saved model evidence opens automatically. Other photos remain expandable.
- Model evidence shows the CNN object prediction and confidence, available CNN colour/shape/visible-part predictions, YOLO detections and bounding-box image, CNN input crop and saved Grad-CAM heatmaps.
- Tap an evidence image to enlarge and zoom it. Missing images or predictions show an unavailable state rather than invented output. Use **Check photos** to regenerate missing older evidence.
- Older saved results containing CNN or annotated-image evidence work even without the newer local-decision summary. Older quality-only results retain their existing summary.
- The Owner's evidence stays collapsed by default.

## Gemini restriction

Gemini remains an explicit administrator choice. It is offered only for current local results with one or more of these reasons:

- YOLO confidence below the configured threshold (default 65%).
- Supported CNN object confidence below the configured threshold (default 70%).
- YOLO/CNN disagreement or disagreement across photos.

High-confidence results, stale results and limitations caused only by unavailable models, unsupported categories or image quality cannot enable Gemini. They remain reviewable locally. **Check photos** refreshes local evidence; it does not request Gemini.

The API derives eligibility from the current server-owned decision, ignoring a stored eligibility flag. Job enqueueing, worker execution and post-inference checks enforce the rule. FastAPI independently applies it to direct fallback requests. Existing administrator opt-in, photo authorization and provider configuration/quota rules remain required.

CNN predictions, local visible descriptions, photo-manipulation risk and Gemini observations remain separate evidence. None establishes authenticity or ownership. No model retraining, weight replacement, historical record rewrite or automatic cloud request was performed.

## Verification

- API: 45 focused photo-review/projection tests passed using a temporary MongoDB and stubbed providers.
- AI: 26 local-first/routing tests passed, including direct-request confidence gates.
- Flutter: 44 focused evidence/admin/Gemini widget tests passed.
- Flutter analysis: no issues.
- Administrator web build passed, written separately to `apps/renthub_flutter/.data/testing/admin-photo-evidence-web`. The build reported WebAssembly dry-run and missing optional Cupertino-icon font warnings; JavaScript web compilation succeeded.
- Widget coverage includes 360/390/1024/1440 widths, default evidence visibility, image enlargement, legacy summaries, account changes and explicit Gemini selection.
- Read-only inspection of three recent stored assessments confirmed that YOLO images, CNN object results and Grad-CAM images already exist. This verifies saved availability, not model accuracy.
- No manual Android or browser walkthrough is claimed by these automated results.

Restart the API and AI service to load the routing changes, then reload/rebuild the administrator app. Previously compiled web bundles do not update from Dart source alone.

## Suggested commit message

```text
fix(ai): expose admin model evidence and confidence-gate Gemini

- expand saved CNN, YOLO and Grad-CAM evidence in admin photo checks
- support older saved evidence and zoomable image previews
- restrict explicit Gemini fallback to low-confidence or conflicting local results
- enforce the gate in API jobs and direct AI requests
- cover responsive evidence rendering and fallback restrictions with tests
```
