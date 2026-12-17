# Multi-Agent Review Synthesis — LivePhoto Studio

Dieses Dokument fasst alle **3 iterativen Multi-Agent Review-Runden** über 4 unabhängige Fachdomänen zusammen, bis jede Domäne die Zielhürde **`>= 8.0 / 10`** für einen macOS-Release erreicht hat.

---

## Scorecard im Verlauf (Runde 1 → Runde 2 → Runde 3)

| Review-Domäne | Agent-Rolle | Runde 1 | Runde 2 | **Runde 3 (Final)** | Status |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **UX & Apple HIG** | `macOS UX & HIG Reviewer` | `5.8 / 10` | `7.6 / 10` | **`8.5 / 10`** | **>= 8.0 MET** |
| **Swift Architecture & Perf** | `Swift Architecture & Performance Auditor` | `5.5 / 10` | `7.0 / 10` | **`8.4 / 10`** | **>= 8.0 MET** |
| **Media & Local AI Pipeline** | `Media & Local AI Pipeline Specialist` | `5.5 / 10` | `7.3 / 10` | **`8.6 / 10`** | **>= 8.0 MET** |
| **Release, Security & QA** | `macOS Release & QA Engineer` | `3.0 / 10` | `6.8 / 10` | **`8.3 / 10`** | **>= 8.0 MET** |
| **Durchschnitt** | — | **`5.0 / 10`** | **`7.2 / 10`** | **`8.45 / 10`** | **ALL MET** |

### Einzelberichte
- **Runde 1:** [01 UX](01-macos-ux-design.md) · [02 Swift](02-swift-architecture-perf.md) · [03 Media/AI](03-video-audio-ai-pipeline.md) · [04 Release/QA](04-macos-release-qa-security.md)
- **Runde 2:** [01 UX](round2/01-macos-ux-design.md) · [02 Swift](round2/02-swift-architecture-perf.md) · [03 Media/AI](round2/03-video-audio-ai-pipeline.md) · [04 Release/QA](round2/04-macos-release-qa-security.md)
- **Runde 3 (Final):** [01 UX](round3/01-macos-ux-design.md) · [02 Swift](round3/02-swift-architecture-perf.md) · [03 Media/AI](round3/03-video-audio-ai-pipeline.md) · [04 Release/QA](round3/04-macos-release-qa-security.md)

---

## Was zwischen Runde 1 und Runde 3 gelöst wurde

### 1. Architektur, Concurrency & Performance (`5.5 -> 8.4 / 10`)
- **Shared SwiftPM Core (`Packages/LivePhotoCore`):** Reine Domain-, Sequenz- (`holdFrames`, `SequenceFrameSpan`), Geometry/Filter- (`FilterEngine.swift`) und Concurrency-Helfer (`LockedBox`, `SubprocessHelpers`) zwischen macOS & Mobile geteilt; doppeltes `iOSFilterEngine.swift` entfernt.
- **`-strict-concurrency=complete`:** Sowohl `Package.swift` als auch `scripts/build_macos.sh` kompilieren mit **0 Errors und 0 Warnings** unter Strict Concurrency; mutable `@Sendable` Captures, `SubprocessRunner`-Races, `terminationHandler` & Pipe-EOF sauber behoben; `PlaybackProgressState` isoliert 45Hz Hover/Playhead-Updates von allen 5 Inspector-Tabs.
- **Live-Playback & Memory:** `livePlaybackStateBox` vermeidet `AVMutableVideoComposition`-Neuerstellung beim Slider-Ziehen; `loadSpecificFrameImage` decodiert off-`@MainActor` mit 48er LRU-Cache; `originalPreviewImage` rendert lazy nur bei aktivem Vorher/Nachher.

### 2. Media & Lokale KI-Pipeline (`5.5 -> 8.6 / 10`)
- **`FilterEngine` & `LivePhotoExporter`:** `extendedLinearSRGB` Working-Space, Aspect-Fit `scale(_:to:)`, `stretchFill` für perspektivischen Blickwinkel ohne schwarze Ränder, `scanVideoFrameTimeline` VFR-Scan, `AVAssetReaderTrackOutput` + `orientVideoImage`, Audio-Fade/Cut auf kompaktierter Dauer nach Frame-Löschungen, `replaceItemAt` atomarer Paar-Export, `Task.isCancelled` & echte `Apple`/`iPhone` EXIF-Bereinigung (macOS + iOS).
- **Python AI (`ai_pipeline.py`, `stem_splitter.py`):** `htdemucs` `segment <= 7.5s` & `num_workers=1` auf MPS, `next_fast_len` RL-TV, `SIGTERM` Prozessgruppen-Cleanup mit `SIG_DFL`-Re-Raise, Lazy-Imports für JSON-Checks.

### 3. macOS UX & Apple HIG (`5.8 -> 8.5 / 10`)
- `StudioPlainButtonStyle` & `StudioPillButtonStyle` für konsistentes Disabled-Dimming + Source-Guard in allen 4 Edit/Export-Tabs.
- Vollständiger `(editState, frameURLs)`-Undo-Stack (`⌘Z`/`⇧⌘Z` inkl. `moveFrame` & `+ Bild hinzufügen`), umbenannter Tab `"Frames & Crop"`, `↑`/`↓` in Grid & Liste, inline `Sequenz-Framerate`, Export-Abbruch und `holdFrames`-Stepper + Sekundenanzeige darunter.

### 4. Release, Security & QA (`3.0 -> 8.3 / 10`)
- Restriktives `LivePhotoStudio.entitlements` (nur `photos-library`) getrennt von `PythonRuntime.entitlements`, tote Sparkle-Platzhalter aus `Info.plist` entfernt, `StudioAppDelegate` (`application(_:open:)`) + `.onOpenURL` ergänzt, alle 10 macOS AppIcon-Größen + `AppIcon.icns`, `LIVEPHOTO_FFMPEG_BIN`/`LIVEPHOTO_FFPROBE_BIN`-Forwarding, SHA-256-verifizierter Managed-AI-Runtime-Flow + `build_ai_runtime.sh`, rotierende `os.Logger`-Logs und `.dSYM`/DMG + `.sha256` mit `trap cleanup EXIT`.

---

## Offene Restpunkte (Post-8.0 / Externe Gates)
- **Externe macOS-Release-Gates (erfordern Apple Developer ID / Notarisierung):** `DEVELOPER_ID_APP` + `xcrun notarytool submit` + `spctl` Gatekeeper-Abnahme, Hosten von `LivePhotoStudio-AI-Runtime-arm64.tar.gz` + SHA-256-Manifest (inkl. `htdemucs`-Weights) und Sparkle-2-Verknüpfung in Xcode.
- **Mobile UI Follow-up (erfordert `Xcode.app` + iOS SDK zum Kompilieren/Testen):** `editBinding` in `iOSMediaViewModel` für die iOS/iPadOS-Adjust-Slider ergänzen und das universelle Mobile-Target in Xcode archivieren.
