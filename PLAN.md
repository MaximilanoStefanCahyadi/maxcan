# Doc Scanner: Product Plan

Native scanning continues to use local storage. The web app uses Supabase accounts and cloud storage so
people can scan, edit, and export documents in a browser.

The current app (scan, crop, filters, PDF/image/long-image export) is the starting point.

## 0. Summary

**Current status:** Native phases 0-3 and the core Phase 4 editing milestone are implemented. The Supabase-backed
web scanner is implemented and verified with `flutter analyze`, Flutter tests, and a release web build. Camera
behavior, crop feel, and large-photo performance still need device verification; the detector fallback and Phase
4b annotation tools remain.

| # | Workstream | What it is | Layout change? | Status |
|---|---|---|---|---|
| 1 | Claymorphism theme | New colors, shadows, shapes, type, reusable `Clay*` widgets | No | DONE |
| 2 | Data model upgrade | Non-destructive pages, stable IDs, repository interface | No (invisible) | DONE |
| 3 | Polaroid | Frames, film filters, caption, export | One entry point | DONE |
| 4 | Editing features | Re-crop, reorder, adjust, loupe, batch, auto-capture, focus | Small additions | DONE |
| 5 | Text (OCR) | Extract text, copy/share TXT, searchable PDF, Word | Fills the "Extract text" tile | Planned |
| 6 | PDF tools, import, ID cards | Merge/split/compress, import files, two-sided ID layout | Fills three placeholder tiles | Planned |
| 7 | Organization and settings | Folders, full-text search, settings, Indonesian + English, onboarding | Folders row (needs your OK) | Planned |
| 8 | Parked | Accounts and cloud sync | n/a | Parked |

Order: **0 housekeeping, 1 theme, 2 data model, 3 Polaroid, 4 editing, 5 OCR, 6 PDF/ID, 7 organization, then polish.**
The theme goes first because it touches every screen. The data model upgrade comes before Polaroid and editing
because re-editing, reordering and Polaroid settings all need pages stored non-destructively.

---

## 1. Housekeeping

From your `flutter analyze`:

- `package:flutter/material.dart` is deprecated in your Flutter version. Run `flutter pub add material_ui` and replace the import
  in every file with `package:material_ui/material_ui.dart` (done in the same pass as the theme, since every file is touched anyway).
- Delete the template's `test/widget_test.dart`; keep `flutter_test` and `flutter_lints` in `dev_dependencies`.

Exit: `flutter analyze` reports no errors and no deprecation infos.

---

## 2. Claymorphism theme

### 2.1 Goal

Match the reference screenshot's look: light, airy, soft pastel cards, puffy rounded shapes, one strong blue accent.
**The layout does not change.** Search bar, quick-action grid, Recent panel, camera button and bottom nav stay where they are.

### 2.2 Design tokens

Sampled from the reference image:

| Token | Value | Use |
|---|---|---|
| `primary` | `#337EEE` | Buttons, camera button, active nav |
| `background` | `#FFFFFF` | Screens |
| `surface` | `#F5F9FE` | Cool clay card tint |
| `surfaceWarm` | `#FDF8F3` | Warm clay card tint |
| `blobBlue` | `#A6C6F6` | Icon blob on cool cards |
| `blobPeach` | `#F1C092` | Icon blob on warm cards |
| `accent` | `#E06F09` | Indicator dot, "NEW" tags |
| `textPrimary` | `#111111` | Headings |
| `textSecondary` | `#7E869F` | Subtitles |
| `textTertiary` | `#928F8C` | Dates, sizes |

Extra pastels for the quick-action blobs (not in the reference, chosen to match): mint `#CFF1E3`, lavender `#E3DBFA`, rose `#FADADD`.

### 2.3 What "clay" means in Flutter

Soft shapes lit from the top-left. One clay surface:

1. **Fill:** a subtle gradient (lighter top-left), not a flat color.
2. **Two outer shadows:** a white highlight at `offset(-6, -6)` and a tinted soft shadow at `offset(8, 10)`, 20-26 px blur, about 18% opacity. The shadow is the card's own tint darkened, not gray; that is what separates it from Material elevation.
3. **Radii:** 22 px for cards, fully round for pills and blobs.
4. **Inner shading (optional):** Flutter has no inset shadow; use a `foregroundDecoration` gradient or a `CustomPainter`. Skip in v1.
5. **Press state:** scale to 0.97 and shrink the shadow over 120 ms.

### 2.4 New code

| File | Contents |
|---|---|
| `lib/theme/tokens.dart` | The table above as a `ClayColors` `ThemeExtension` |
| `lib/theme/clay.dart` | `ClayCard`, `ClayButton`, `ClayIconBlob`, `ClayField`, `ClayPill`, `ClayNavBar` |
| `lib/theme/theme.dart` | `ThemeData` built from the tokens (replaces `theme.dart`) |

Screens stop using hard-coded colors and use these, so a later restyle is a token edit.

### 2.5 Component mapping

| Today | Becomes |
|---|---|
| Dark background | White with a faint cool wash |
| Search field | Inset clay pill |
| 4x2 quick actions | Icon on a pastel clay blob (blue, peach, mint, lavender, rose); label in `textSecondary` |
| "NEW" badge | Small `accent` pill with soft shadow |
| Recent panel | Large white clay sheet, 28 px top radius, soft upward shadow |
| Recent tiles | `ClayCard` alternating warm and cool tint; first tile still expanded |
| Share / To PDF / View | `ClayButton` pills (tinted surface, `primary` text) |
| Selection checkbox | Same place, clay-rounded square, `primary` fill |
| Camera button | Blue clay orb with highlight and glow |
| Bottom nav | White clay bar; active item gets a `primary` pill |
| Crop/enhance chrome, filter chips | Light chrome; filter thumbnails as selectable clay chips; crop handles keep the blue accent |
| Document grid, export sheet | Clay page cards with badge; clay bottom sheet with tinted icon blobs |
| **Camera screen** | **Stays dark** (a light UI behind a viewfinder hurts contrast). Only the buttons get clay styling; the shutter becomes a clay ring |

### 2.6 Typography

The reference uses a rounded geometric sans (close to DM Sans or Poppins). **Bundle DM Sans as an asset** (400, 500, 700) so the app needs no network at startup.

### 2.7 Acceptance

- No hard-coded colors in screens (grep for `Color(0x` outside `tokens.dart`).
- Body text on tinted cards meets 4.5:1 contrast. `textTertiary` on `surfaceWarm` is borderline; check it.
- The Recent list scrolls at 60 fps on a mid-range Android phone. If not, wrap cards in `RepaintBoundary` or reduce blur.

---

## 3. Data model upgrade (foundation)

**Status: implemented.** The app now stores `ScanDoc` and `DocPage` records behind `DocRepository`, with the JSON
implementation in `JsonDocRepository`. Existing flattened pages migrate with no `rawPath`, so they remain viewable
and exportable but cannot be re-cropped. New captures retain an app-owned raw image and their crop/filter/rotation
metadata. Migration and metadata persistence are covered by `test/doc_repository_test.dart`.

Today a saved page is one flattened JPEG, so it can't be re-cropped or re-filtered. Change to **non-destructive pages**.

| Field | Why |
|---|---|
| `Page.rawPath` | Original capture (orientation-corrected JPEG), kept |
| `Page.quad` | Crop corners (normalized) |
| `Page.filter`, `Page.turns`, `Page.adjust` | Filter, rotation, brightness/contrast/sharpness |
| `Page.annotations` | Strokes, text, signature placements (vector, not baked in) |
| `Page.renderedPath` | Cached final image, regenerated when anything above changes |
| `Doc.id` | Random UUID (not a timestamp), so IDs stay unique if sync is added later |
| `Doc.updatedAt`, `Doc.kind` | `scan`, `polaroid` or `id-card`; `updatedAt` updated on every change |

And put the store behind a **`DocRepository` interface**, with the current JSON implementation behind it. Screens depend on the interface only.
That is the single piece of "later backend" preparation in this plan, and it costs almost nothing now.

Storage note: keeping raw captures roughly doubles disk use per page. Add a setting to "free up space by flattening old documents".

Migration: existing pages (flattened only) load as pages with no `rawPath`; re-crop is disabled for those.

---

## 4. Polaroid

### 4.1 Goal

Take any photo (camera, gallery, or an existing scan page) and turn it into a Polaroid: pick a frame, apply a film look, add a caption and date stamp, then save or share.

### 4.2 Flow

```
Entry -> pick/take photo -> aspect crop -> Polaroid editor (Frame | Film | Caption) -> Save / Share
```

**Entry points:**

- A **Polaroid** tile on the home grid, **replacing the "All" tile** (the Tools tab already lists every tool, so "All" is redundant). This changes my earlier suggestion of replacing "Smart eraser", which is now a real feature in section 7.
- "Make Polaroid" in the page viewer.
- A "Polaroid" mode chip in the camera screen.

### 4.3 Frames

Frames are data (`assets/frames.json`), so adding one is a data edit.

| Frame | Outer ratio (w:h) | Photo window | Notes |
|---|---|---|---|
| Classic 600 | 88 : 107 | 79 x 79 mm, square | Standard white Polaroid, wide bottom border |
| SX-70 | 88 : 107 | square | Slightly warmer white |
| Instax Mini | 54 : 86 | 46 x 62 mm, portrait | Narrower, smaller bottom border |
| Instax Wide | 108 : 86 | 99 x 62 mm, landscape | Wide format |
| Black frame | as Classic | square | Black border, white caption ink |
| Vintage cream | as Classic | square | Aged paper tint, faint edge stains |

Per frame: border widths, corner radius, paper color, texture strength, shadow, caption box. Sizes are the commonly published film sizes; verify against the film you want to match.

Options: caption (bundled handwriting font such as Caveat, so it works offline) and orange digital date stamp. The exported image is only the selected Polaroid frame: no extra background, tilt, or drop shadow.

### 4.4 Aspect crop (new, shared)

A new `AspectCropScreen`: pinch to zoom, drag to pan, rotate 90, **aspect locked to the chosen frame** (changing frame re-crops live).
It is also reused for ID cards (section 6), so build it as a reusable component.

### 4.5 Film filters

Each look is a **`FilmProfile`** (data) run through one shared pipeline:

| Stage | Effect |
|---|---|
| Tone curves per channel | Lifted blacks (about 20-30 / 255), capped highlights (about 245), per-channel bends for color cast |
| Color matrix (3 x 3) | Saturation and tint |
| Fade | Flat tone blended into shadows (the washed instant-film look) |
| Bloom / halation | Blur the brightest areas and add them back |
| Softness | About 0.5 px blur |
| Grain | Seeded, luminance-dependent noise, scaled to image size so it looks the same at any resolution |
| Vignette | Soft edge falloff |
| Light leak / chemical edge | Optional gradient masks near the borders |

Looks: **Polaroid 600** (warm, low contrast, faded blacks), **SX-70** (warm, richer), **Time-Zero** (70s, low saturation, yellow-green cast),
**669 peel-apart** (cooler, punchy), **B&W 600**, **Instax Mini** (cooler, saturated greens, more contrast), **Expired** (cyan/magenta shifts, leaks).
An intensity slider (0-100%) blends original and filtered.

Implementation:

- **v1: pure Dart on isolates**, same architecture as `lib/scanner/` (no Flutter dependencies), so it is unit-tested with `dart run`. Preview on a downscaled copy; export at full size.
- **Later:** a GLSL `FragmentProgram` port for real-time slider preview, keeping Dart as the export path. Needs on-device testing.
- The looks are **tuned by eye**, not measured from real film.

### 4.6 Composition and export

Preview and export both use one Flutter widget (`PolaroidCanvas`) rendered through `RepaintBoundary.toImage` at 3x and sized to the selected frame's outer aspect ratio. This keeps text (handwriting font, date stamp)
WYSIWYG, because text rendering needs the Flutter engine and can't run in a plain isolate. The film filter is applied to the photo first, then the frame is composed around it.
Save and share export a PNG containing only the selected Polaroid frame. A saved Polaroid is a document with `kind = polaroid` and keeps its settings (frame, film, intensity, caption, date stamp); reopening the composition in the editor is a follow-up.

### 4.7 Stretch

Collage (2 x 2 or scattered), stickers and tape, a "developing" reveal animation on save.

### 4.8 Acceptance

- Unit tests on synthetic gradients: black lift and highlight cap match the profile; intensity 0 returns the input unchanged.
- A 12 MP photo exports in about 3 s or less on a mid-range phone (measure on device, adjust with downscaling).
- Caption and date stamp are crisp at export resolution.

---

## 5. Editing features

| Feature | Notes | Size |
|---|---|---|
| **Re-crop saved pages** | Needs section 3; opens the existing quad editor on `rawPath` | S |
| **Reorder pages** | Drag to reorder in the document grid | S |
| **Adjust sliders** | Brightness, contrast, sharpness on top of the filter | S |
| **Magnifier loupe** | Zoomed circle while dragging a crop corner; implemented early in Phase 3 | S |
| **Auto-capture** | When the page outline has been stable for about 1 s, take the shot (toggle in the camera) | S |
| **Batch capture** | Take many shots, then edit them one by one; today it is capture, edit, capture | M |
| **Tap to focus, exposure** | Camera plugin supports both | S |
| **Annotate** | Pen, highlighter, text; stored as vectors in `Page.annotations`, baked in on export | M |
| **Signature** | Draw once, save as a transparent PNG, place and resize on any page | M |
| **Smart eraser** | Brush over a mark or stain and fill it from the estimated paper level (the shadow-removal code already estimates it). v1 works on plain paper; v2 adds proper inpainting for textured backgrounds | M |
| **Detector upgrade** | Edge-based or small-model fallback for low-contrast pages (white paper on a white desk); follow-up after device checks | L |

---

## 6. Text (OCR)

- On-device OCR with Google ML Kit text recognition (`google_mlkit_text_recognition`). The Latin model covers **Indonesian and English**.
  Chinese, Japanese, Korean and Devanagari are separate models; add only if you need them.
- The **Extract text** tile opens a screen with the recognized text, editable, with copy, share as TXT, and per-page selection.
- **Searchable PDF:** the page image with an invisible text layer. Whether the `pdf` package can place invisible text is something to **verify** before promising this; the fallback is a visible-text export.
- **To Word (.docx):** the recognized text as paragraphs in a minimal .docx (built as a zip of XML). The original page layout is **not** preserved.
- OCR results are stored per page, which also enables full-text search (section 8).

---

## 7. PDF tools, import, ID cards

| Feature | Notes |
|---|---|
| **Import files** | `file_picker` for images and PDFs. PDF pages are rasterized (`pdfx` or `printing`) into pages |
| **PDF tools** | Merge, split, reorder, rotate pages; compress (re-encode JPG at a lower quality with a size preview) |
| **Password-protect PDF** | Only if the `pdf` package supports encryption; verify first |
| **ID cards** | Aspect-locked crop (about 1.586:1, reusing `AspectCropScreen`), front and back, laid out **on one A4 page at real card size** (85.6 x 54 mm) for printing |
| **Print** | `printing` package; print a document directly |

---

## 8. Organization, settings, onboarding

- **Folders:** the reference has Folders and Files sections. Adding a Folders row to the Files tab is a small **layout addition**; I won't add it without your OK. Moving a document into a folder from the selection mode on Home.
- **Storage engine:** when folders and OCR search arrive, move the JSON index to **SQLite (`drift`)** behind the same `DocRepository`, with FTS5 for full-text search over titles and OCR text. The current search box starts matching OCR text too.
- **Me tab becomes Settings** (no account yet): default filter, default PDF page size (A4 / Letter / original), JPEG quality, storage used with a clear-cache button, language, about.
- **Languages:** English and **Bahasa Indonesia**, via `flutter_localizations` and ARB files. Do this early, because every new string should go through it.
- **Onboarding:** the three-step intro from the reference (illustration, title, subtitle, page dots, "Get started"), first run only, with the camera permission explained. No sign-in step.
- **Polish:** app icon and splash, empty and error states, haptics, accessibility labels, tests.

---

## 9. Milestones

| Phase | Deliverable | Depends on | Status |
|---|---|---|---|
| 0 | Analyzer clean, `material_ui` migration | none | DONE |
| 1 | `Clay*` widgets and tokens; every existing screen restyled; DM Sans bundled | 0 | DONE |
| 2 | Data model upgrade, `DocRepository`, migration | 1 | DONE |
| 3a | `AspectCropScreen`, frames, composition, export | 1, 2 | DONE |
| 3b | Film profiles, pipeline, tests, intensity slider | 3a | DONE |
| 3c | Home tile, viewer entry, camera chip | 3a | DONE |
| 4 | Re-crop, reorder, adjust, loupe, auto-capture, batch, focus | 2 | DONE |
| 4b | Annotate, signature, smart eraser | 4 | Next |
| 5 | OCR screen, TXT, Word, searchable PDF | 2 | Planned |
| 6 | Import files, PDF tools, ID cards, print | 3a, 2 | Planned |
| 7 | Folders, SQLite + search, settings, localization, onboarding | 2 | Planned |
| 8 | Polish and release prep | all | Planned |

## 10. Risks

| Risk | Mitigation |
|---|---|
| Clay shadows are expensive on long lists | `RepaintBoundary`, cap blur, test on a mid-range phone in phase 1 |
| Film looks feel "off" | They are data profiles, so tuning is a JSON edit; build an A/B reference screen during development |
| CPU film pipeline too slow for live preview | Downscaled preview now; GLSL later |
| Raw captures double storage use | Flatten-old-documents setting |
| OCR quality on skewed or low-light scans | Run OCR on the flattened, filtered page, not the raw photo |
| `pdf` package limits (invisible text, encryption) | Verify first; fall back to the simpler export |
| Camera behavior differs across Android phones | Test on at least two devices before each phase ships |

## 11. Open decisions (defaults used if you don't answer)

1. **Dark mode?** Default: light only (clay shadows need a different recipe on dark surfaces).
2. **Folders row in the Files tab?** Default: yes, as a small addition in phase 7.
3. **OCR languages?** Default: Latin (Indonesian and English) only.
4. **Platforms?** Default: Android first, iOS second.
5. **Polaroid tile replaces "All"?** Default: yes.

---

## 12. Accounts, database, and web deployment

Supabase email/password authentication and user profiles are used by the web app. Web scans, page images, and
edits are stored in the user's private Supabase database rows and Storage folder; native scans remain local.

- Apply `supabase/migrations/20261206000000_create_profiles.sql`, then
  `supabase/migrations/20261206000001_create_web_scans.sql` in the Supabase SQL Editor (or with Supabase CLI).
- To allow immediate email/password sign-in without verification, turn off **Confirm email** in Supabase
  Authentication settings. Configure the deployed web origin under the Auth URL configuration as needed.
- GitHub Actions is the deployment builder: `.github/workflows/deploy.yml` installs Flutter 3.50.1, runs analysis/tests, pulls the linked Vercel project's Production environment, builds its prebuilt output, and deploys it. The Vercel CLI recreates the ignored `.vercel/project.json` link from the `VERCEL_ORG_ID` and `VERCEL_PROJECT_ID` GitHub secrets.
- Add `VERCEL_TOKEN`, `VERCEL_ORG_ID`, and `VERCEL_PROJECT_ID` as GitHub Actions secrets. Set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` as Production environment variables in the Vercel project; `vercel pull` makes them available to the build command in the root `vercel.json`, and the workflow fails clearly if either is missing.
- Set the Vercel Git project's Root Directory to the repository root. Since GitHub Actions deploys the prebuilt output, configure Vercel's Ignored Build Step as `exit 0` to prevent Vercel's separate Git builder from trying to run Flutter without an SDK. The GitHub Action remains responsible for production deploys.
- `vercel.json` contains the Flutter build command, output directory, SPA rewrite, and no-cache headers used by `vercel build` in the GitHub runner.
- Never put a Supabase `service_role` or secret key in Flutter or Vercel client build variables. The publishable key is intended for client apps and is constrained by database RLS.
- The database stores a profile row per auth user and scan document/page metadata. Authenticated users can access only their own rows and Storage objects; profile creation is handled by a database trigger.
- Browser users can import multiple images, capture using a supported browser camera, auto-crop/filter/rotate/adjust pages, rename and delete documents/pages, download JPG pages, and export a PDF.
- The web Home, Files, and Me tabs now follow the native app's layout, action grid, Recent list, camera button, and bottom navigation while using browser-safe cloud storage. Native-only features still need web-specific ports; platform-specific file-path screens cannot simply be reused.
- The native Polaroid editor works on-device but is not yet available in the browser. OCR, ID cards, advanced PDF tools, and smart eraser are still placeholders in the native action grid as well.
- Supabase migrations and Vercel/GitHub settings are external setup steps; a successful local web build does not apply the migrations or deploy the app.
