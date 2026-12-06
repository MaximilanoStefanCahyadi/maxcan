# Progress

Source of truth for what is done. Updated after each chunk of work. Plan: `PLAN.md`.
Project folder: `maxscan/`.

**Verification legend**
- **VERIFIED**: checked with the relevant Flutter tests and `flutter analyze`.
- **DEVICE CHECK**: visual behavior or performance that needs a physical device.

| Phase | Status | Verification |
|---|---|---|
| Supabase auth / web scanning | DONE | VERIFIED: analyzer, all Flutter tests, configured web release build; live Supabase migration and deployment still need setup |
| 0 Housekeeping | DONE | VERIFIED |
| 1 Clay theme | DONE | VERIFIED via analyzer; look and feel needs your eyes on a device |
| 2 Data model | DONE | VERIFIED: migration, metadata persistence tests, analyzer |
| 3a Aspect crop, frames, Polaroid editor | DONE | VERIFIED: analyzer, frame catalog, loupe and portrait-crop interaction tests |
| 3b Film filters | DONE | VERIFIED: analyzer, intensity/profile tests, settings persistence |
| 3c Polaroid entry points | DONE | VERIFIED: Home regression test and analyzer; camera behavior needs device check |
| 4 Editing features | DONE | VERIFIED: analyzer, 15 tests; camera runtime needs device check |
| 4b Annotate, signature, smart eraser | not started | |
| 5 OCR | not started | |
| 6 PDF tools / import / ID cards | not started | |
| 7 Folders, search, settings, i18n, onboarding | not started | |

## Phase 0: Housekeeping (done)

- All Dart sources use `package:material_ui/material_ui.dart`, with `lib/ui.dart` retained as the shared export point.
  **If `material_ui` causes any error, change that one line to `export 'package:flutter/material.dart';`.**
- `pubspec.yaml`: pinned `material_ui: ^1.12.0`, and kept `flutter_test` / `flutter_lints`.
- Removed the obsolete `test/widget_test.dart` template (it referenced an old `MyApp`).
- The stale root-level `camera_screen.dart`, `home_screen.dart`, and `pipeline.dart` copies were removed; `lib/screens/*`
  are now the active UI implementations.
- DM Sans assets are bundled and registered in `pubspec.yaml`.
- `flutter analyze` passes with no issues.
- Theme config is in `lib/theme.dart`; `fmtDate` is in `lib/format.dart`.

## Phase 1: Clay theme (done, layout unchanged)

- `lib/tokens.dart`: colors sampled from your reference. **Deliberate deviation:** the sampled gray text colors
  measured 3.2-3.6:1 contrast on white (below the 4.5:1 minimum), so text uses darker shades (5.3:1 and 4.9:1). Surfaces,
  primary blue and accent keep the sampled values. `primaryDeep` (`#2A69D3`) is used where white text sits on blue (5.0:1).
- `lib/clay.dart`: `ClayCard` (gradient + white highlight + tinted shadow + press animation), `ClayBlob`, `ClayButton`,
  `ClayField` (pressed-in search pill), `ClayOrb` (camera button), `ClayNavBar`, `claySheet`.
- `lib/theme.dart`: light `ThemeData` with bundled **DM Sans** (`assets/fonts/`, SIL OFL license included).
- Restyled: home (Home, Files, and Me), editor (crop + enhance), document screen and export sheet, page viewer.
- Camera screen stays dark by design (wrapped in a dark `Theme`); only colors changed.
- Not done: inner (inset) shadows, dark mode. Both were deferred in the plan.

Things to check when you run it: card shadow strength (tuned by guess, edit the alpha in `clayShadows`), the Recent list
scroll smoothness on a mid-range phone, and the camera screen's text and icons (they rely on the dark `Theme` wrapper).

## Phase 2: Data model and repository (done)

- Added `ScanDoc`, `DocPage`, adjustment/annotation models, stable UUIDs, document kind and `updatedAt`.
- Added the `DocRepository` API and JSON-backed `JsonDocRepository`; screens and export code use the interface.
- New captures save an app-owned raw image plus the rendered image, normalized crop quad, selected filter and rotation.
- Existing string-path pages migrate to page records with `rawPath == null`, preserving viewing and export.
- `flutter test` covers legacy migration and persistence/reload of new page metadata; analyzer is clean.

## Phase 3: Polaroid (implemented)

- Added the reusable pinch/pan/rotate aspect crop screen, six data-driven frame designs, and a frame-aware re-crop flow.
- Added the Polaroid editor with film profiles and intensity, frame, caption and date stamp; artwork exports tightly to the fixed Polaroid frame without added background or tilt.
- Added preview/export rendering, PNG document storage, share/save actions, and JPG/PNG/PDF/long-image export support.
- Polaroid settings survive repository reloads; film intensity and frame catalog are covered by tests.
- Added Polaroid launch points on Home, the page viewer and a Scan/Polaroid camera mode.
- Polaroid crop positioning stays constrained to the photo frame during gestures and fling animation, preventing exposed gaps at crop edges.
- Fixed the crop viewer's fling damping to keep portrait-frame transforms finite.
- Instax Mini crop confirmation clamps subpixel edge rounding before encoding the crop.
- Added the zoomed circular crop magnifier to the scan editor; widget coverage verifies the image is enlarged while dragging and the loupe disappears on release.
- `flutter analyze` and `flutter test` pass. Device checks remain for UI feel and large-photo export performance.

## Phase 4: Editing (core milestone implemented)

- Added re-crop for pages with a retained raw image; legacy flattened pages correctly disable it.
- Added drag-and-drop page ordering and repository update/reorder persistence.
- Added brightness, contrast and sharpness controls; values persist in page adjustments and are applied during preview/export.
- Added optional one-second stable-edge auto-capture, batch capture/review, and tap-to-focus/exposure controls.
- The circular crop loupe was completed early in Phase 3.
- `flutter analyze` and all 14 Flutter tests pass. Camera-device behavior and the low-contrast detector fallback remain to verify/follow up.

## Supabase auth and web foundation

- Added Supabase email/password sign-up and sign-in, an auth gate, and sign-out.
- New auth users receive a `profiles` row through `supabase/migrations/20261206000000_create_profiles.sql`; row-level security restricts profile access to its owner.
- Supabase URL and publishable key are compile-time values (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`); no credentials are committed.
- Added a browser scan flow: image upload/camera capture, per-user cloud document/page storage, image normalization, auto-crop/filter/rotate/adjust editor, JPG downloads, and PDF export. Native scanning and its local repository remain unchanged.
- Matched the web Home/Files/Me structure to the native app, including the quick-action grid, Recent list, floating camera button, account stats, and bottom navigation; kept cloud-backed web data separate from native file-path screens.
- Feature gaps: the native Polaroid editor is not yet ported to web. OCR, ID cards, advanced PDF tools, and smart eraser are still placeholders in the native action grid too. Web PDF import, manual crop adjustment, and page reordering also remain to be implemented.
- Added `supabase/migrations/20261206000001_create_web_scans.sql` for scan metadata, a private image bucket, and owner-only RLS/Storage policies.
- Added a correctly located GitHub Actions workflow that installs Flutter, runs checks, links/pulls the Vercel project, builds a prebuilt deployment, and deploys production with the Vercel CLI.
- `flutter analyze`, all 17 Flutter tests, and a release `flutter build web` with sample compile-time Supabase values pass. Apply both migrations in order, configure Supabase email confirmation and Vercel/GitHub settings, then deploy to verify against the live project.
