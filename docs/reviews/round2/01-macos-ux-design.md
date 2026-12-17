# macOS UX & Apple HIG Audit — Round 2 (LivePhoto Studio)

**Reviewer:** `macOS UX & HIG Reviewer`  
**Round 1 Score:** `5.8 / 10`  
**Round 2 Score:** **`7.6 / 10`**  
**Release Bar (`>= 8.0 / 10`):** **Not yet met** (3 targeted fixes needed to clear `8.0+`).

---

## 1. Round 1 Verification Summary
- **Light / Dark / System Appearance + `NSApp.appearance` Sync:** FIXED (`AppMain.swift:31`, `Models.swift:16-35`, `MediaViewModel.swift:59-63, 139`, `ContentView.swift:9-15`).
- **Global Status Banner + Finder / System Settings Actions:** FIXED (`MediaCanvasView.swift:26-36, 196-256`, `MediaViewModel.swift:808-817`).
- **Undo/Redo (`⌘Z` / `⇧⌘Z`) + Confirmation Dialogs:** MOSTLY FIXED — 40-step stack + slider coalescing + confirmation dialogs on Reset & AI Deactivate; remaining caveat: `undoStack` only snapshots `EditState` without `frameURLs`.
- **Single-Image `holdFrames` 72f Continuity + `1...240` Slider:** FIXED (`MediaViewModel+FrameSequence.swift:488-491`, `CropAndFramesTabView.swift:629`).
- **Light Mode Contrast, VoiceOver Labels, Shortcuts, `HSplitView`, Onboarding, Hit Targets (`>= 24pt`), Async Thumbnails:** FIXED.

---

## 2. Remaining UX / HIG Gaps
1. **Disabled Buttons Look Active (`.buttonStyle(.plain)` Without Opacity Dimming) — High:** Toolbar `Export`/`Undo`/`Redo`/`Reset`/`Zoom`/`Auto`, `ExportTabView`, `AITabView`, `AudioTabView`, and `CropAndFramesTabView` boundary buttons don't dim when `.disabled(true)` is active.
2. **Undo Desync on `moveFrame` & `appendFramesPanel` — High:** `undoStack` should snapshot `(editState, frameURLs)` together.
3. **Frame Reordering & Discoverability — Medium-High:** `frameListRow` lacks `↑`/`↓` reorder buttons, `InspectorTab.crop` still reads `"Zuschneiden"` (hiding Frames), and `Sequenz-Framerate` lives in `Export` instead of alongside `Anzeigedauer`.
4. **Minor Accessibility & Pan Polish — Medium:** Add `.accessibilityLabel` to `frameListRow`, `.accessibilityAddTraits(.isButton)` to `audioTimelineBar`, and optional drag-to-pan when zoomed.

---

## 3. Path to `>= 8.0 / 10`
1. Apply disabled opacity dimming across all `.buttonStyle(.plain)` controls & tabs (`AudioTabView`, `ExportTabView`, toolbar, `AITabView`).
2. Snapshot `(editState, frameURLs)` in `undoStack`/`redoStack` so `⌘Z` cleanly reverts frame reordering/appends.
3. Rename `InspectorTab.crop` to `"Frames & Crop"`, add `↑`/`↓` buttons to `frameListRow`, and expose `Sequenz-Framerate` right next to `Anzeigedauer`.
