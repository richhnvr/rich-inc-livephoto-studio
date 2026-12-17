# macOS UX & Apple HIG Audit — LivePhoto Studio

**Reviewer:** `macOS UX & HIG Reviewer`  
**Score:** **5.8 / 10**

---

## Executive Verdict

LivePhoto Studio has a strong visual aesthetic foundation (`StudioTheme`, clean card hierarchy, Premiere-inspired waveform visualization, and Apple Photos-style scrub bar) and impressive local capabilities. However, it currently feels like a **developer/power-user prototype** rather than a polished native macOS app ready for non-technical Mac users.

Key structural issues hold the experience back:
1. **System Light/Dark Mode is broken** by an outer `.preferredColorScheme(.dark)` override in `AppMain.swift`, plus hardcoded white-on-light-gray contrast failures in Light Mode.
2. **Error/status feedback is invisible** across 3 of 5 tabs (`Anpassen`, `Zuschneiden`, `Audio`) and in the empty drop state.
3. **Zero Undo/Redo (`⌘Z`)** paired with instant destructive actions (unconfirmed "Zurück zum Original" and AI module uninstalls).
4. **The new `holdFrames` / duration-in-seconds UI** works well mathematically in `Models.swift`, but suffers from discoverability (buried inside the *Crop* tab), a jarring `3.00s → 0.08s` duration drop bug on single-image inputs, tiny `18×20 pt` hit targets in Compact List view, and a `1–120` slider vs `1–240` stepper mismatch.
5. **No frame reordering**, **no VoiceOver/accessibility labels**, and **no first-run onboarding** or explanation of core concepts (like setting the Live Photo Key Photo / *Schlüsselfoto*).

---

## Prioritized Findings

### Critical

#### 1. Hardcoded `.preferredColorScheme(.dark)` breaks Appearance Setting & System Mode
- **Files:** `apps/macos/Sources/App/AppMain.swift:30`, `apps/macos/Sources/Models/Models.swift:151`, `apps/macos/Sources/Views/ContentView.swift:46-52, 70, 2777`
- **Explanation:** `AppMain.swift:30` attaches `.preferredColorScheme(.dark)` directly to `ContentView(vm: vm)` at the `WindowGroup` root. Meanwhile, `ContentView.swift:70` applies `.preferredColorScheme(vm.appSettings.appearance.colorScheme)`. When the user chooses **"System"** (`colorScheme == nil`), the outer `.dark` modifier wins—forcing `colorScheme == .dark` inside `ContentView.swift:50` even when macOS is in Light Mode. Additionally, defaulting `AppSettings.appearance` to `.dark` ignores the Mac user's system preference on first launch, and AppKit panels (`NSOpenPanel`/`NSSavePanel`) + window titlebar ignore SwiftUI's inner color scheme.
- **Fix:**
  - Remove `.preferredColorScheme(.dark)` from `AppMain.swift:30`.
  - Apply `.preferredColorScheme(vm.appSettings.appearance.colorScheme)` on the `WindowGroup` root (or sync `NSApp.appearance` via `AppAppearanceMode`) so titlebars, menus, and file panels match.
  - Default `AppSettings.appearance` to `.system` (per Apple HIG).

#### 2. Status & Error Banners Are Completely Invisible in 3 of 5 Tabs (and Empty State)
- **Files:** `apps/macos/Sources/Views/ContentView.swift:2037-2039, 2504-2518`, `apps/macos/Sources/ViewModels/MediaViewModel.swift:839, 901, 937, 977, 1904-1907`
- **Explanation:** `statusBanner` is only rendered inside `aiTabContent` and `exportTabContent`. If a user drops an unsupported file on the empty state, pastes invalid clipboard content, or encounters a video load failure while on the default `.adjust` tab (or `.crop` / `.audio`), `vm.showStatus(..., isError: true)` sets `statusMessage`, **but nothing appears anywhere on screen**. Even in `.export`, `statusBanner` sits at the bottom of the `ScrollView`, often scrolled below the fold at `minHeight: 700`.
- **Fix:** Render a dismissible floating toast/banner overlay at the top or bottom of `centerCanvas` (for errors, warnings, and export completion), with a close button (`×`) and auto-dismiss for non-error confirmations.

#### 3. Zero Undo / Redo (`⌘Z` / `⇧⌘Z`) & Unconfirmed Destructive Resets
- **Files:** `apps/macos/Sources/App/AppMain.swift:44-62`, `apps/macos/Sources/Views/ContentView.swift:103-105, 831-833, 2800-2813`, `apps/macos/Sources/Models/Models.swift:772-791`
- **Explanation:** There is no `UndoManager` anywhere in the codebase. Clicking "Zurück zum Original" (or pressing `⌘R`), resetting a section, or toggling frame deletions cannot be undone. Furthermore, `resetVisualEdits()` silently wipes `frameOverrides.removeAll()`—destroying all per-frame filters, crops, deletions, and `holdFrames` timings—without calling `recalculateSequenceTimeline()` (leaving `durationSeconds` and `frameItems[i].timeSec` out of sync!). Similarly, "Deinstallieren" in `SettingsSheetView` immediately deletes `Application Support` folders with no confirmation dialog.
- **Fix:**
  - Integrate `UndoManager` snapshots around `editState` commits and expose standard `Undo (⌘Z)` / `Redo (⇧⌘Z)` menu items.
  - Add a confirmation alert (`.confirmationDialog`) before `resetVisualEdits()` and before AI uninstallation.
  - Wrap visual resets in a `MediaViewModel` method that preserves or cleanly recalculates `sequenceTimeline`.

#### 4. Single-Image `holdFrames` Duration Collapse Bug & Timing Inconsistency
- **Files:** `apps/macos/Sources/Models/Models.swift:703-723`, `apps/macos/Sources/ViewModels/MediaViewModel.swift:431-441, 673-674`, `apps/macos/Sources/Engine/LivePhotoExporter.swift:616-627`, `apps/macos/Sources/Views/ContentView.swift:1524-1536, 1658-1686`
- **Explanation:** When 1 still image is loaded with `holdFrames == 1`, `sequenceTimelineSummary` and `recalculateSequenceTimeline()` hardcode a fallback of **72 frames / 3.00 s**, while the frame's own card (`frameHoldStepper` and `Anzeigedauer`) displays **`1 Frame` / `0.04 s`**. Worse, if a user clicks `+` once (`holdFrames = 2`) expecting to make the Live Photo slightly longer than 3.00s, `isSingleDefault` becomes `false` and total duration **collapses from `3.00 s` to `0.08 s`**! Also, `LivePhotoExporter.swift:617` ignores `sequenceFPS` in that 1-frame default case.
- **Fix:** Represent single-image default honestly (e.g., initialize a single loaded image with `holdFrames = Int(round(3.0 * sequenceFPS))` = `72` frames @ 24fps, or clearly label `holdFrames == 1` for a single photo as `Auto (3.00 s)` and step up/down smoothly from 72 frames). Remove the hidden magic `isSingleDefault` discrepancy.

---

### High

#### 5. Light Mode Contrast Failure in Timeline & Audio Bars
- **Files:** `apps/macos/Sources/Views/ContentView.swift:34-36, 406-426, 466-525, 574-598`
- **Explanation:** In `appleClipPreviewBar`, icons, play/pause, frame chevrons, and duration text are hardcoded to `.foregroundColor(.white)` with a `Color.white.opacity(0.16)` border, while in Light Mode `theme.appleClipBarBg` is `Color(white: 0.52, opacity: 0.34)` over a `0.949` light canvas. Similarly, `audioTimelineBar` puts white text over `premiereMint.opacity(0.55)`, failing WCAG contrast in Light Mode.
- **Fix:** Keep the media transport bar dark-tinted in both modes (or adapt icon/text colors to `theme.textPrimary` in Light Mode) and darken the audio header strip.

#### 6. No Frame Reordering or Incremental Frame Adding in `.frames` Mode
- **Files:** `apps/macos/Sources/ViewModels/MediaViewModel.swift:793-825, 882-903`, `apps/macos/Sources/Views/ContentView.swift:1277-1511`
- **Explanation:** `loadURLs` sorts images alphabetically and replaces the entire project on every drop. Users cannot reorder frames via drag-and-drop or move buttons, and cannot drop an extra image to append to the sequence.
- **Fix:** Support drag-and-drop reordering inside the Frame Picker Grid/List (with re-indexed `frameURLs` + `frameOverrides`), plus a "+" button or append option on drop.

#### 7. `holdFrames` UI Is Buried Under "Zuschneiden" (Crop) & Forces Frame-Math on Casual Users
- **Files:** `apps/macos/Sources/Views/ContentView.swift:1142-1603, 2267-2282`, `apps/macos/Sources/ViewModels/MediaViewModel.swift:993`
- **Explanation:** Non-technical users loading photos will never look under "Zuschneiden" to adjust frame durations. `Anzeigedauer` slider range is `1...120` while `+` and `Models.swift` allow `240`. `Sequenz-Framerate` lives in `Export` instead of alongside `Anzeigedauer`.
- **Fix:** Make a dedicated "Frames" tab (or auto-show a bottom/sidebar frame strip when `.frames` are loaded), align slider range to `1...240`, show seconds prominently alongside frames, and add a Live Photo duration hint when exceeding ~5–6s.

#### 8. Accessibility / VoiceOver Completely Missing (`0` Accessibility Modifiers)
- **Files:** `apps/macos/Sources/Views/ContentView.swift`
- **Explanation:** Zero `.accessibilityLabel`, `.accessibilityValue`, or `.accessibilityAdjustableAction` modifiers exist. Pseudo-buttons built with `.onTapGesture` are unreachable via Full Keyboard Access.
- **Fix:** Replace `.onTapGesture` pseudo-buttons with `Button`s and add descriptive German accessibility labels/values across all controls.

#### 9. Missing Standard macOS Keyboard Shortcuts & Broken Pasteboard Menu Group
- **Files:** `apps/macos/Sources/App/AppMain.swift:33-63`
- **Explanation:** `CommandGroup(replacing: .pasteboard)` deletes standard Cut/Copy/Select All items. Missing `←`/`→`, `⌘+`/`⌘-`/`⌘0`, `⌘1`–`⌘5`, `⌫`, `Esc`, and `⌘Z`/`⇧⌘Z`.
- **Fix:** Use `CommandGroup(after: .pasteboard)` and wire standard navigation/edit shortcuts.

#### 10. Non-Native Custom Toolbar Overflows at `minWidth: 1020` & Static `LIVE` Pill
- **Files:** `apps/macos/Sources/App/AppMain.swift:29`, `apps/macos/Sources/Views/ContentView.swift:84-243`
- **Explanation:** At `1020px` width the custom toolbar has ~6px of slack. The static `LIVE` pill mimics interactive buttons even with no media loaded.
- **Fix:** Adopt native SwiftUI `.toolbar`, remove or restyle the static `LIVE` badge, and expose a top-right primary Export button.

#### 11. Zero Onboarding / First-Run Experience & Heavy Technical Jargon
- **Files:** `apps/macos/Sources/Views/ContentView.swift:284-325, 1858-1900, 2061, 2442-2491, 2523-2778`
- **Explanation:** Technical terms (`.pvt`, `RL-TV`, `PSF`, `RIFE`, `VFR`, `Demucs`, `RAMTier`) overwhelm casual users; no explanation that the scrubber picks the Live Photo's cover photo (*Schlüsselfoto*).
- **Fix:** Add a 3-step empty-state guide, an optional sample clip, a clear "Titelbild / Schlüsselfoto" label on the playhead, and plain-German labels.

---

### Medium & Nice-to-Have
12. **Undersized Hit Targets (`18×20 pt`, `22×20 pt`) & Missing Hover States** (`ContentView.swift:116, 134, 1352, 1668, 2227, 2322`) — bump to `≥ 24×24 pt`.
13. **Nested ScrollView & Fixed 280pt Height in Frame Picker** (`ContentView.swift:792, 1513`) — move to `HSplitView` / `.inspector` and keep Grid card heights uniform when deleted.
14. **`stepKeyFrame` & `AKTIVE BEARBEITUNGEN` Sync** (`MediaViewModel.swift:660-680, 1236-1252`, `ContentView.swift:2417-2435`) — include `holdFrames` in active edits summary and skip deleted frames when stepping.
15. **Disabled States & Async `.frames` Thumbnails** (`MediaViewModel.swift:1030`, `ContentView.swift:794-825, 2010`) — dim inspector when `source == nil`, disable video-AI button for `.frames`, downsample image thumbnails off main thread.
16. **Duplicate Reset Buttons & Competing Yellow CTAs** (`ContentView.swift:103-107, 830-846, 2005, 2160`).
17. **Canvas Panning / Drag-to-Crop & MagnifyGesture** (`ContentView.swift:327-385`).
18. **"Im Finder zeigen" & System Settings Link on Photos Permission Error** (`LivePhotoExporter.swift:22, 97-104`).
19. **Cancel Shortcut (`Esc`) on Settings Sheet** (`ContentView.swift:2523-2548`).

---

## Top 5 Quick Wins vs. Pre-Release Must-Haves

### Top 5 Quick Wins
1. Remove `.preferredColorScheme(.dark)` override from `AppMain.swift:30` & fix Light Mode contrast in `appleClipPreviewBar`/`audioTimelineBar`.
2. Move `statusBanner` to a global dismissible overlay on `centerCanvas`.
3. Align `Anzeigedauer` slider to `1...240`, fix the `3.00s → 0.08s` single-image collapse, and list `holdFrames` in `AKTIVE BEARBEITUNGEN`.
4. Remove duplicate Reset button + fake static `LIVE` pill; disable video-AI button in `.frames` mode.
5. Bump `frameHoldStepper`/icon hit targets to `≥ 24×24 pt` and add confirmation dialogs for destructive resets/uninstalls.

### Pre-Release Must-Haves
1. `UndoManager` (`⌘Z` / `⇧⌘Z`) + standard macOS shortcuts (`←`/`→`, `⌘+`/`⌘-`/`⌘0`, `⌫`, `Esc`).
2. VoiceOver & Full Keyboard Accessibility across all controls.
3. Drag-and-drop frame reordering + discoverable `Frames` tab/strip + async thumbnail loading.
4. Native `.toolbar` + resizable `HSplitView` / `.inspector`.
5. First-run onboarding guide, plain-language copy, and "Im Finder zeigen" post-export CTA.
