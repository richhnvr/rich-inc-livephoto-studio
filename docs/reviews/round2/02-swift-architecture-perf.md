# Swift Architecture & Performance Audit — Round 2 Report

**Target:** `/Users/richard/LivePhoto Studio`
**Round 1 Score:** `5.5 / 10` (`docs/reviews/02-swift-architecture-perf.md`)
**Round 2 Overall Score:** **`7.0 / 10`**
**Meets `>= 8.0 / 10` Bar?** **NO** (strong macOS progress, but blocked by Swift 6/concurrency gaps, unshared/unpatched iOS target, live-playback compositor reallocation, and main-thread image decode).

### Subscores (Round 2 vs. Round 1)
- **Core Imaging, Timeline & Export Functionality:** `8.0 / 10` *(was 7.5)*
- **Concurrency & Thread Safety:** `6.5 / 10` *(was 4.5)*
- **Memory & CPU/GPU Performance:** `6.5 / 10` *(was 4.5)*
- **Modularity, Persistence & Testability:** `7.0 / 10` *(was 4.0)*

---

## 1. Round 1 Verification Matrix

| Round 1 Item | Status | Evidence & Notes |
|---|---|---|
| **SwiftPM `LivePhotoCore` + Swift Testing** | **FIXED (macOS only)** | `Package.swift` defines `LivePhotoCore` (`.macOS(.v14), .iOS(.v17)`) + `LivePhotoCoreTests`. `Packages/LivePhotoCore/Sources/LivePhotoCore/Models.swift` (843 lines) cleanly isolates pure `Codable`/`Sendable` domain models + `SequenceFrameSpan` + `hasVisualEdits`/`hasTimingEdits`. `LivePhotoCoreTests.swift` (111 lines) has 7 Swift Testing `@Test` cases. **Gap:** `apps/mobile` (`project.yml:20-41`) does **not** depend on `LivePhotoCore`, and `AppMain.swift:99-313` still retains `SelfTestRunner`. |
| **View & ViewModel Modularization** | **MOSTLY FIXED (macOS)** | `ContentView.swift` shrunk from ~3,000 lines to `318` lines across 11 view files; `MediaViewModel` split across 5 files (`MediaViewModel.swift` + 4 extensions, 2,256 lines total); `Services/` added (`DiagnosticsLogger.swift`, `SubprocessRunner.swift`). **Gap:** `MediaViewModel` remains a single monolithic `ObservableObject` with ~50 `@Published` properties; `CropAndFramesTabView.swift` is still `787` lines. |
| **`deinit` Lifecycle Cleanup** | **FIXED** | `MediaViewModel.swift:144-154` invalidates `framePlayTimer`, removes `playerEndObserver`, cancels `loadTask`/`scrubTask`/`renderTask`, and terminates `aiProcess`/`stemProcess`. |
| **Generation-Guarded `renderFilteredPreview` + Double-Render Removal** | **FIXED (macOS) / UNFIXED (iOS)** | macOS `ContentView.swift` removed `.onChange(of: vm.editState)`. `MediaViewModel.swift:726-748` cancels `renderTask`, increments `renderGeneration &+= 1`, checks `Task.isCancelled` in `Task.detached`, and guards `self.renderGeneration == gen`. **Gaps:** `regenerateFilterThumbnails()` (`765-790`) still spawns an untracked `Task`; **iOS/iPadOS** still has the triple-render bug (`iOSMediaViewModel.swift:33-35` `didSet`, `iOSContentView.swift:102-104` / `iPadContentView.swift:72-74` `.onChange`, plus explicit mutator calls) and untracked `DispatchQueue.global` preview rendering (`779-796`). |
| **Async Downsampled Thumbnails in `loadFrames` (C1)** | **FIXED (macOS) / UNFIXED (iOS)** | macOS `MediaViewModel+FrameSequence.swift:465-556` initializes `FrameItem(thumbnail: nil)` and decodes 256px thumbnails in `Task.detached` via `CGImageSourceCreateWithURL` + `CGImageSourceCreateThumbnailAtIndex`, then reuses them in `refreshFilmstripFromFrameItems()`. **Gap:** `loadFrames` line 500 still calls `CIImage(contentsOf: urls[0])` on `@MainActor`, and **iOS** `iOSMediaViewModel.swift:516-532` still decodes full-res `UIImage(contentsOfFile:)` synchronously on `@MainActor`. |
| **`CMTime` Lookup in `populateVideoFramePicker` (C3)** | **FIXED** | `MediaViewModel.swift:599-646` maps callbacks via `msToItemIndex: [Int64: Int]` keyed by millisecond-rounded `requested` `CMTime` under `NSLock`. |
| **`NSLock` `writeErr` in `exportFramesSource` & iOS Parity (C2)** | **FIXED (lock)** | Both macOS (`LivePhotoExporter.swift:762-773`) and iOS (`iOSLivePhotoExporter.swift:638-649`) protect `writeErr` with `NSLock` (`setError`/`getError`). **Gap:** `Task.isCancelled` / `writer.cancelWriting()` on task cancellation is still missing on both platforms. |
| **Sequence Timeline / `holdFrames` / `stepKeyFrame` (C5)** | **PARTIALLY FIXED (macOS) / UNFIXED (iOS)** | macOS `stepKeyFrame` (`MediaViewModel+Playback.swift:46-58`) steps over `tl.spans` (kept frames); deleted frames remain previewable via `setPreviewFrame` + `currentFrameIndex`; `loadFrames` initializes 1-frame sequences to 3.0s (`72f @ 24fps`). **Gaps:** `LivePhotoExporter.swift:696-698` still silently expands a 1-frame sequence with `holdFrames == 1` to `72` frames (`3.0s`) even when the UI displays `1f · 0.04s`; **iOS** has none of `SequenceFrameSpan`/`sequenceTimeline` and still uses `.rounded()` (`iOSLivePhotoExporter.swift:588`). |
| **Reusable `AVAssetImageGenerator` (H6)** | **FIXED (macOS) / UNFIXED (iOS)** | macOS reuses `previewImageGenerator` per `videoAsset` (`MediaViewModel.swift:494-499, 750-763`). iOS (`iOSMediaViewModel.swift:717`) still allocates a new generator on every `extractPreviewFrame`. |
| **`async let` Parallel Loading in `loadVideo` (M2)** | **FIXED (macOS) / UNFIXED (iOS)** | macOS (`MediaViewModel.swift:536-543`) runs `scrubJob`, `pickerJob`, and `waveJob` concurrently with `async let`. iOS (`iOSMediaViewModel.swift:472-476`) remains sequential. |
| **`SubprocessRunner` EOF, Lock & Cancel State (H4)** | **MOSTLY FIXED** | `SubprocessRunner.swift:80-82` sets `fh.readabilityHandler = nil` on `data.isEmpty`; `bufLock` guards `buffer` + `recentLines`; `aiRunning`/`stemRunning` reset only in `onComplete`. Remaining issues detailed below. |
| **Temp/Cache Pruning & Log Rotation (H5)** | **MOSTLY FIXED** | `cleanupStaleTempDirectories()` (`MediaViewModel.swift:819-830`), `pruneDirectory` for `ai_outputs` (8) & `stems` (4) (`MediaViewModel+AI.swift:238, 341, 412`), and `DiagnosticsLogger` 2MB rotation (`DiagnosticsLogger.swift:37-44`). Minor gap: `LivePhotoPair_*` / `LivePhotoImport_*` prefixes aren't swept by `cleanupStaleTempDirectories`. |

---

## 2. Remaining Concurrency, Performance, Memory & Structural Issues

### A. Concurrency & Swift 6 Readiness
1. **No Strict Concurrency Checking & Masked Data Races:**
   - `scripts/build_macos.sh:25, 46` and `project.yml:12` build with `-swift-version 5` and no `-strict-concurrency=complete`. `FilterEngine`, `LivePhotoExporter`, and `DiagnosticsLogger` use `@unchecked Sendable` alongside `@preconcurrency import AVFoundation` / `CoreImage`.
   - **Mutable captures in `@Sendable` closures:**
     - `MediaViewModel.swift:567-582, 624-640`: `var collected`, `var thumbsBySlot`, and `var remaining` are captured and mutated inside `generateCGImagesAsynchronously` `@Sendable` closures (even though locked, Swift 6 rejects mutable local captures).
     - `MediaViewModel+Playback.swift:172-190`: `var outTick` and `var lastLoadedIdx` captured in `Timer.scheduledTimer` `@Sendable` closure and mutated inside `Task { @MainActor in }`.
     - `LivePhotoExporter.swift:504-658, 760-854` (and iOS counterpart): `requestMediaDataWhenReady` `@Sendable` closures capture mutable locals (`metaIdx`, `srcIdx`, `skippedAccumSec`, `lastWrittenPts`, `frameIdx`, `cachedKey`, `cachedPixelBuffer`, `writeErr`) and non-Sendable AVFoundation objects (`AVAssetWriter`, `AVAssetWriterInput`, `AVAssetWriterInputPixelBufferAdaptor`, `AVAssetReaderTrackOutput`, `CVPixelBuffer`).
     - `LivePhotoExporter.swift:138-156`: `var localId: String?` captured across `PHPhotoLibrary.performChanges` and its completion handler.
     - `SubprocessRunner.swift:55-56, 86-114`: `var buffer` and `var recentLines` captured in `readabilityHandler` (`@Sendable`); `DispatchQueue.main.async` (`lines 66, 126, 132`) invokes `@MainActor` closures `onProgress`/`onComplete` without `Task { @MainActor in }`; `StudioComponents.swift:129` has the same pattern.
     - `AppMain.swift:101-103, 179-181, 288` (`SelfTestRunner`): `var finished`, `var outErr`, and unsynchronized `var resumed` inside `PHLivePhoto.request` callback.
   - **Non-Sendable formatters shared across threads:** `LivePhotoExporter.swift:30-40` shares static `DateFormatter` and `ISO8601DateFormatter` across concurrent queues via `@unchecked Sendable`.
2. **`SubprocessRunner` Process/Pipe Hazards (`SubprocessRunner.swift:48-101`):**
   - `Task { @MainActor in onProcessCreated(proc) }` (`48-50`) runs asynchronously and can race with `proc.run()` / fast failure `onComplete`, potentially overwriting `aiProcess`/`stemProcess` *after* `onComplete` cleared it to `nil`.
   - `proc.waitUntilExit()` (`97`) blocks a `.userInitiated` GCD cooperative/global worker thread for the full duration of AI/Demucs runs (minutes), and `handle.readDataToEndOfFile()` (`101`) can hang indefinitely if any spawned child/Vulkan helper inherits the stdout/stderr pipe FD.

### B. Performance & Memory
1. **H3 Unfixed — Mid-Playback `AVMutableVideoComposition` Reallocation (`MediaViewModel+Playback.swift:197-209`):**
   - `updateLivePlayerComposition()` still constructs a brand new `AVMutableVideoComposition(asset:)` and reassigns `item.videoComposition` on **every slider drag** while playing, forcing AVFoundation to tear down and rebuild the compositor mid-playback. Also `comp.frameDuration` (`141, 205`) still clamps playback composition to `24...60` fps.
2. **H1 Only Partially Fixed — Sync Main-Thread Image Decode & Eager `originalPreviewImage`:**
   - `MediaViewModel+FrameSequence.swift:578-596` (`loadSpecificFrameImage`) still decodes `CIImage(contentsOf: url)` and calls `FilterEngine.shared.renderCGImage(previewCI)` **synchronously on `@MainActor`**, causing frame drops on large photos when scrubbing image sequences.
   - `framePreviewCache` (`lines 587-590`) does `removeAll(keepingCapacity: true)` at 48 items instead of LRU eviction.
   - Both `loadSpecificFrameImage` (`594-596`) and `extractPreviewFrame` (`MediaViewModel.swift:757`) eagerly render `originalPreviewImage` via `CIContext` on every frame change even when `showOriginal == false`.
3. **Monolithic `@Published` `MediaViewModel` Re-rendering Entire Inspector:**
   - ~50 `@Published` properties on one `ObservableObject` mean 45Hz `hoverTime` updates or `playheadSeconds` / `exportProgress` ticks invalidate every view holding `@ObservedObject var vm` (`ContentView`, `MediaCanvasView`, `TimelineScrubberView`, `AdjustTabView`, `CropAndFramesTabView`, `ExportTabView`).
4. **Remaining Pipeline / Logger Allocations:**
   - `LivePhotoExporter.swift:318-325` still uses `AVMutableVideoComposition(propertiesOf:)` + `AVAssetReaderVideoCompositionOutput` (redundant BGRA compositor pass before `FilterEngine`) instead of native track output + `preferredTransform` in `FilterEngine`.
   - **Audio fade-out bug on deleted video frames (`LivePhotoExporter.swift:345-398`):** `compTrack.removeTimeRange` compacts `compTrack` down to `compactedDurSec`, but `rawCutEnd` / fade-out ramps are still computed against uncompacted `durSec`, clipping the fade-out if frames were deleted.
   - `FilterEngine.applyExportPreviewSimulation` (`FilterEngine.swift:180-211`) runs full JPEG encode+decode on every slider tick without a small debounce.
   - `extractAudioWaveform` (`MediaViewModel.swift:666-708`) still buffers samples into unbounded `[Float]` arrays before binning into 180 bins.
   - `DiagnosticsLogger.append` (`DiagnosticsLogger.swift:46-61`) instantiates a new `ISO8601DateFormatter` and opens/seeks/closes `FileHandle` on every log line.

### C. Mobile Parity & Test Coverage
1. **iOS/iPadOS Forked Without `LivePhotoCore`:** `apps/mobile/iOS/Sources/` duplicates `iOSModels.swift` (557 lines), `iOSFilterEngine.swift` (467 lines), `iOSLivePhotoExporter.swift` (875 lines), and `iOSMediaViewModel.swift` (965 lines) instead of importing `LivePhotoCore`. Nearly all Round 1 fixes (`SequenceFrameSpan`, single-render pipeline, async downsampled thumbnails, `async let` loading, reusable `AVAssetImageGenerator`, VFR scan, audio compaction) are missing on iOS/iPadOS.
2. **Test Scope:** `LivePhotoCoreTests` covers pure domain models well, but `FilterEngine`, `LivePhotoExporter`, `SubprocessRunner`, and `MediaViewModel` have zero unit tests (relying only on CLI `SelfTestRunner` inside `@main`).

---

## 3. Concrete Blockers to Reach `>= 8.0 / 10`

1. **Adopt `LivePhotoCore` in `apps/mobile` (`project.yml`) & Port Round 1 Fixes to `iOSMediaViewModel` / `iOSLivePhotoExporter`:** Delete `iOSModels.swift` duplication, fix the iOS triple-render bug, add generation-guarded `Task` preview rendering, async `CGImageSource` thumbnails, and timeline/exporter parity.
2. **Fix Live Playback Compositor Reallocation (H3) & Async Frame Decoding (H1):** Replace `updateLivePlayerComposition()` reallocation with a custom `AVVideoCompositing` parameter box; move `loadSpecificFrameImage` decode off `@MainActor` with LRU caching; make `originalPreviewImage` lazy when `showOriginal == true`.
3. **Resolve Swift 6 Strict-Concurrency Violations & `SubprocessRunner` Races:** Eliminate mutable captures in `@Sendable` closures (`OSAllocatedUnfairLock`/actor/state boxes), fix `SubprocessRunner`'s `onProcessCreated` race + non-blocking termination handler (`terminationHandler`) + pipe-close safety, make `DiagnosticsLogger` reuse its formatter under `lock`, and test building with `-strict-concurrency=complete`.
4. **Fix Video Export Audio Fade-Out Timing & Single-Frame Discrepancy:** Anchor audio `rawCutEnd`/fade-out ramps to `compactedDurSec` after `removeTimeRange`; align `exportFramesSource` 1-frame behavior with UI (`sequenceTimeline`), add `Task.isCancelled` checks + export cancellation UI, and remove the redundant `AVMutableVideoComposition(propertiesOf:)` pass.
5. **Split `MediaViewModel` Published State (`PlaybackState`, `ExportState`, `AIState`):** Prevent 45Hz `hoverTime`/`playheadSeconds` ticks from re-evaluating inspector tabs, and add unit tests for `FilterEngine` geometry/presets and `SubprocessRunner`.
