# Photo appearance display

Completed 29 November 2026. This improves the shared Owner/admin Photo checks
display and explains missing characteristic results; it does not deploy a model.

## What changed

Each expanded photo now shows **Visible characteristics** with labelled Colour,
Shape and Visible parts rows. A brief description combines actual returned
attributes. For example, a controlled UI fixture with those predictions reads:
“Appears black and rectangular. Visible parts: screen, buttons.” This example
demonstrates rendering, not measured model accuracy.

Missing values are no longer silently hidden:

| Saved result | Display |
|---|---|
| Supported predictions returned | Actual labels and brief description |
| Object-only model | “This model checks item type only”; Not identified values |
| Supported head without an accepted prediction | Not identified |
| Foreground not established for colour | Not clear in this photo |
| Model unavailable | Not available |

Description text never comes from the selected category, a listing colour,
example defaults or Gemini. Invalid confidence values, explicit absent states,
unsupported labels and stale colours when foreground extraction failed are not
described. Legacy results without the new statuses remain readable.

The Python response adds bounded `attributeChecks` and `supportedAttributes`
metadata. The admin listing-photo projection explicitly permits only the three
known heads and five approved states. It continues excluding arbitrary server,
provider and identity fields. Viewing results does not call providers, submit a
form, alter a listing or choose another model.

The UI uses the existing blue-and-white theme, Inter font, responsive layout and
visible labels. Rows stack at narrow widths or larger text sizes. Guidance came
from the installed ui-ux-pro-max Flutter references for LayoutBuilder and text
scaling; no dependencies or new design system were added.

## Why colour may still be missing

The private AI configuration still selects
`.data/candidates/item-object-cpu-v1` (version `attribute-cnn-5338c7d63bb0`).
That artifact predicts item type only. The separate characteristic candidate,
`attribute-cnn-19236572bce2`, can emit some shapes and parts, but its colour
recognition is weak. It has not been activated by this work.

A real-model execution check using one existing public diagnostic crop confirmed:
the configured model returned `not_trained` for all three characteristic heads;
the experimental model returned shape/part predictions and `not_identified` for
colour. This is an execution check, not a new accuracy evaluation. All 25 tracked
protected model/configuration files retained their checksums.

To inspect the UI changes, restart the usual launcher/rebuild the app, open
Photo checks and expand a photo. An administrator can choose **Check photos** to
refresh saved local evidence. Existing records are not bulk-rewritten. Fresh
checks still report missing characteristics honestly while the object-only model
is configured. The trained candidate needs more balanced reviewed colour data
and further evaluation before a separate deployment decision.

## Verification

| Check | Result |
|---|---|
| AI suite | 721 passed; four existing warnings |
| Focused Flutter checks | 52 passed |
| Full Flutter suite | 1,207 passed; three existing skips |
| Flutter analysis | No issues found |
| Renter/Owner and admin web builds | Passed |
| Android debug build | Passed |
| Isolated API suite | 950 passed; three existing skips |
| Rendered fixtures | Inspected at 360, 390, 1024 and 1440 widths; 390 also at 1.8 text scale |
| Protected artifacts and configuration | Unchanged |

Tests cover real prediction states, object-only models, foreground failure,
unavailable inference, unknown/invalid attributes, legacy payloads, admin safe
projection bounds, source preservation, text scaling and overflow. Rendered
fixtures use controlled values, Inter and Material icons, not private photos or
proof of recognition performance. No physical-device walkthrough was performed.

The first relative-output web build hit a Windows shader-output path error;
absolute output paths succeeded. Existing Cupertino-font and Android Kotlin
plugin warnings remain. The initial direct API invocation inherited the local
authentication mode and produced 401s; rerunning through the existing isolated
test runner passed without changing authentication rules. Test databases were
temporary, and the isolated run disabled external integrations.

Private evidence:

- `.data/testing/item-appearance-display-20261128/`: AI/focused Flutter/analysis logs.
- `.data/testing/item-appearance-display-20261129/`: builds, full Flutter results,
  real-model execution and rendered fixtures.
- `.data/testing/20261129-103417-e8d67004/`: isolated API results and artifact checks.

## Commit message

```text
fix(ai): show explicit item appearance descriptions and missing-result states

- display colour, shape and visible parts in shared photo checks
- generate short descriptions from supported returned predictions only
- distinguish object-only, uncertain, foreground-failed and unavailable checks
- allow bounded appearance status metadata through the admin privacy projection
- retain legacy evidence, active model selection and confidence thresholds
- verify AI, API, Flutter, responsive layouts and web/Android builds
```
