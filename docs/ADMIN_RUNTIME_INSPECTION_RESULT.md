# Admin runtime inspection

24 November 2026. Trigger reported by the user: selecting **Users**.

## Observed

The running Windows app displays Flutter's inherited-widget descendant assertion from `InheritedElement.notifyClients`. Tooltip lifecycle errors were also visible in the development console. This is a widget-tree lifecycle failure; the screenshot alone does not identify the application callback that first caused it.

The earlier pie-chart painter type change required replacing retained hot-reload state. The running session may still contain state from the failed reload, but that remains a hypothesis until the same navigation is checked after a full restart. No Flutter SDK files or error handlers were modified to hide the assertion.

## Checks executed

- **142 focused admin tests passed** across records, dashboard, navigation, cases, CSV and price-source controls.
- **7 targeted lifecycle tests passed** in the final navigation suite (six overlap with the focused run): repeated navigation through all ten destinations, widget reassembly at mobile/desktop widths, open hover tooltips, native mouse clicks during tooltip exit, late responses/account changes, resized filters/details and pie-to-Users navigation.
- Flutter analysis: **no issues**.
- No live moderation decisions, messages, financial actions or record changes were performed.

New regression file: `apps/renthub_flutter/test/admin_navigation_lifecycle_test.dart`. Private logs: `apps/renthub_flutter/.data/admin-inspection-focused.log`, `admin-navigation-lifecycle-final.log` and `admin-inspection-analysis.log`.

Widget reassembly tests exercise rebuilding the current widget tree; they do not reproduce arbitrary source-schema changes inside a running Dart VM. The exact reported assertion was not reproduced by these fresh-session automated checks.

## Pending live verification

The existing native window is already in an error state. A full Flutter restart (**capital R**, not lowercase r), or stopping/relaunching the admin app, is required before continuing its read-only walkthrough. Restart confirmation was requested; the live Users transition is not marked passed yet. If the error recurs after restart, capture the first exception and stack trace before subsequent errors obscure it.
