# macOS UX & Apple HIG Audit — Round 3 (LivePhoto Studio)

- **Round 1 Score:** `5.8 / 10`
- **Round 2 Score:** `7.6 / 10`
- **Round 3 Score:** **`8.5 / 10`** (`+0.9` vs. Round 2)
- **Release Bar (`>= 8.0 / 10`) Verdict:** **MET (`PASS`)** — All High/Medium-High Round 2 blockers have been resolved cleanly across `LivePhotoCore` and `apps/macos/Sources`. Only minor non-blocking polish items remain.

---

## Subscores (Round 3 vs. Round 2)

| Dimension | Round 2 | Round 3 | Notes |
| --- | --- | --- | --- |
| Visual Design, Theme & Disabled States | `7.4` | **`8.6`** | `StudioPlainButtonStyle` & `StudioPillButtonStyle` + `vm.source == nil` dimming across all 4 editing/export tabs |
| Workflow, Undo/Redo & Discoverability | `7.4` | **`8.7`** | `(editState, frameURLs)` undo snapshots, `"Frames & Crop"` tab, Grid & List `↑`/`↓`, `Sequenz-Framerate` inline, export cancel |
| Accessibility, Shortcuts & Ergonomics | `7.6` | **`8.1`** | `frameListRow` & `audioTimelineBar` VoiceOver coverage, `>= 24pt` hit targets, `HSplitView`, `⌘Z`/`⇧⌘Z` & navigation shortcuts |
| Feedback & Destructive Safety | `8.5` | **`8.5`** | Global canvas status banner (Finder + System Settings CTAs) & confirmation dialogs |
| **Overall** | **`7.6 / 10`** | **`8.5 / 10`** | **Clears the `>= 8.0 / 10` macOS UX & HIG bar** |

---

## Verification of Round 2 Blockers & HIG Requirements

### 1. Disabled States for `.plain` / Pill Buttons & Empty-Source Tab Dimming — **FIXED** (3 minor holdouts)
- `apps/macos/Sources/Views/StudioComponents.swift:98-123`: `StudioPlainButtonStyle` (`isEnabled ? (isPressed ? 0.78 : 1.0) : 0.42`) and `StudioPillButtonStyle` (`isEnabled ? 1.0 : 0.42`) read `@Environment(\.isEnabled)`.
- Adopted on disabled-capable controls in:
  - `ContentView.swift:56-156, 218-252, 277-290` (Compare `\`, Undo, Redo, Reset pill, Zoom `-`/`+`/`%`, toolbar Export CTA, Adjust `Auto`)
  - `TimelineScrubberView.swift:20-49, 119-131, 175-190` (Play/Pause, Frame step `←`/`→`, Audio mute)
  - `CropAndFramesTabView.swift:391-417, 543-575, 650-689, 691-713, 787-828` (Grid/List `↑`/`↓`, `holdFrames` steppers & presets)
  - `AITabView.swift:190-206, 277-293` (Video-AI & Stem-Splitter CTAs, plus section-level `.opacity(isInstalled ? 1.0 : 0.36).disabled(!isInstalled)` at `:224-226, :381-383`)
  - `ExportTabView.swift:203-270` (all 3 export actions + `"Abbrechen"`)
  - `AudioTabView.swift:80-91` (`"Audio zurücksetzen"`)
- Proper empty-source dimming (`.opacity(vm.source == nil ? 0.52 : 1.0).disabled(vm.source == nil)`) is now applied on all 4 editing/export tabs: `AdjustTabView.swift:31-32`, `CropAndFramesTabView.swift:139-140`, `AudioTabView.swift:94-95`, and `ExportTabView.swift:274-275`.
- *Minor leftovers (non-blocking):*
  - `CropAndFramesTabView.swift:48-49` (`"Einzelne Frames"` with `.disabled(vm.frameItems.isEmpty)`), `CropAndFramesTabView.swift:191-192` (`"Auswahl"` filter pill with `.disabled(vm.selectedFrameIndices.isEmpty && !vm.showOnlySelectedFrames)`), and `SettingsSheetView.swift:320-321, 335-336` (AI module install/disable buttons with `.disabled(vm.aiInstallerBusy)`) still use `.buttonStyle(.plain)` instead of `StudioPlainButtonStyle()`.
  - `AudioTabView.swift:63, 78` disables the Audio-Cut and Audio-Fades cards when `!vm.editState.audio.includeAudio` without explicit `.opacity(...)` on the card (so section labels and `fadeCurvePicker` buttons stay at 1.0 opacity).

### 2. Full Undo/Redo Parity Including Frame Sequence Edits — **FIXED**
- `apps/macos/Sources/ViewModels/MediaViewModel.swift:18-21`: `UndoSnapshot(editState: EditState, frameURLs: [URL]?)`.
- `apps/macos/Sources/ViewModels/MediaViewModel.swift:202-245`: `currentSnapshot()`, `undo()`, `redo()`, and `applyUndoSnapshot(_:)` restore `frameURLs` via `restoreFrameSequenceOrder(urls:)` whenever `snapURLs != frameURLs`, then restore `editState`, call `recalculateSequenceTimeline()`, `refreshFilmstripFromFrameItems()`, `loadFrameAtTime(...)`, and `onEditStateChanged()`.
- `apps/macos/Sources/ViewModels/MediaViewModel+FrameSequence.swift:292-363, 365-398`: Both `moveFrame(from:delta:)` (`:299`) and `appendFramesPanel()` (`:376`) record undo checkpoints prior to mutating `frameURLs`/`frameItems`/`editState.frameOverrides`; `restoreFrameSequenceOrder(urls:)` reuses cached thumbnails by URL, clamps selection indices, and asynchronously decodes any missing thumbnails on Redo.

### 3. Frames & Crop Discoverability & Usability — **FIXED**
- **Tab Rename:** `Packages/LivePhotoCore/Sources/LivePhotoCore/Models.swift:260` renames `InspectorTab.crop` to `"Frames & Crop"`. Fits cleanly in `ContentView.swift:164-189` within the `1020pt` minimum window width (~80pt toolbar margin remaining).
- **Reorder Buttons in Grid & List:** `CropAndFramesTabView.swift:391-417` (`frameGridCard`) and `:543-575` (`frameListRow`) both provide `24×24 pt` `↑`/`↓` (`chevron.up`/`chevron.down`) buttons with `StudioPlainButtonStyle()`, boundary `.disabled(...)` states, tooltips, and accessibility labels.
- **Inline Sequence Framerate:** `CropAndFramesTabView.swift:630-633, 717-724` exposes `Sequenz-Framerate` (`1...60 fps`) directly inside `holdFramesInspectorCard` in the `Frames & Crop` tab (and also retains it in `ExportTabView.swift:14-29`).
- **`holdFrames` Stepper + Seconds:** `CropAndFramesTabView.swift:783-832` (`frameHoldStepper`) and `:635-713` (`holdFramesInspectorCard`) display both frame count and calculated duration in seconds underneath (`durText`), with `24×24 pt` `-`/`+` buttons, `1...240` slider, and `1f/6f/12f/24f/48f` quick presets showing seconds underneath.
- **Export Cancellation:** `ExportTabView.swift:254-272` renders a progress bar, percentage readout, and `"Abbrechen"` button wired to `vm.cancelExport()` (`MediaViewModel+Export.swift:73-78`).

### 4. Accessibility, Shortcuts, Contrast & Layout Flexibility — **FIXED** (minor polish items remain)
- **VoiceOver Coverage:**
  - `CropAndFramesTabView.swift:621-622`: `frameListRow` has `.accessibilityElement(children: .contain)` and `.accessibilityLabel("Bild \(item.id + 1), \(vm.holdFrames(for: item.id)) Frames, \(vm.formattedFrameDuration(for: item.id))\(isDel ? ", gelöscht" : "")")`, plus explicit `.accessibilityLabel` on all child action buttons (and matching coverage on `frameGridCard` at `:468-469`).
  - `TimelineScrubberView.swift:376-378`: `audioTimelineBar` has `.accessibilityElement()`, `.accessibilityLabel("Audio-Wellenform im Inspector öffnen")`, and `.accessibilityAddTraits(.isButton)`. The key-photo scrubber (`:93-98`) provides `.accessibilityLabel`, `.accessibilityValue`, and `.accessibilityAdjustableAction`.
- **Keyboard Shortcuts:** `AppMain.swift:69-130` wires `⌘O`, `⇧⌘O`, `⌘Z`, `⇧⌘Z`, `CommandGroup(after: .pasteboard)` + `⌘⇧V`, `\`, `Space`, `←`/`→`, `⌘1–⌘5`, `⌘+`/`⌘-`/`⌘0`, `⌘R`, `⌘E`, `⌘,`, and `SettingsSheetView.swift:27` wires `Esc` (`.cancelAction`).
- **Contrast & Layout:** `StudioTheme.swift:30-33` maintains a high-contrast dark media transport bar in Light Mode; `ContentView.swift:23-28` uses `HSplitView` (`620+` canvas / `320–460` inspector); `CropAndFramesTabView.swift:320` uses `.frame(maxHeight: 320)`.

---

## Remaining Minor Polish Items (Post-Bar / Optional)
1. Swap the 3 remaining `.buttonStyle(.plain)` + `.disabled(...)` instances (`CropAndFramesTabView.swift:48, 191`, `SettingsSheetView.swift:320, 335`) to `StudioPlainButtonStyle()`, and dim `AudioTabView.swift:63, 78` cards with `.opacity(vm.editState.audio.includeAudio ? 1.0 : 0.45)`.
2. Sync `AppMain.swift:104` menu label (`"Tab: Zuschneiden & Frames"` → `"Tab: Frames & Crop"`) and add `.disabled(vm.source == nil || vm.isExporting)` to the `⌘E` menu command (`AppMain.swift:124-128`).
3. Expose frame multi-select toggle on `frameGridCard`/`frameListRow` as a keyboard/VoiceOver-focusable action (`.accessibilityAction` or checkbox `Button`) rather than `.onTapGesture` alone, and optionally add drag-to-pan in `MediaCanvasView.swift` when `vm.zoom > 1.0`.
