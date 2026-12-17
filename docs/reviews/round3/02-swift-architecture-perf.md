# Swift Architecture & Performance Audit — Round 3 Report

**Target:** `/Users/richard/LivePhoto Studio`
**Round 2 Baseline:** `7.0 / 10` (`docs/reviews/round2/02-swift-architecture-perf.md`)
**Round 3 Overall Score:** **`8.4 / 10`**
**Meets `>= 8.0 / 10` Bar?** **YES** (all Round 2 macOS/`LivePhotoCore` concurrency, performance, memory, and test blockers are resolved and verified with `-strict-concurrency=complete`; one iOS UI binding regression and minor residual cleanup items remain).

### Subscores (Round 3 vs. Round 2)
- **Core Imaging, Timeline & Export Functionality:** `8.8 / 10` *(was 8.0)*
- **Concurrency & Thread Safety:** `8.5 / 10` *(was 6.5)*
- **Memory & CPU/GPU Performance:** `8.5 / 10` *(was 6.5)*
- **Modularity, Persistence & Testability:** `7.8 / 10` *(was 7.0)*

---

## 1. Verification of Round 2 Blockers

### A. StrictConcurrency & Thread Safety
- **`Package.swift` & `scripts/build_macos.sh` — VERIFIED FIXED:**
  - `Package.swift:20-22, 28-30` enables `.enableUpcomingFeature("StrictConcurrency")` on both `LivePhotoCore` and `LivePhotoCoreTests`.
  - `scripts/build_macos.sh:29-30, 51-52` compiles both `LivePhotoCore` and all macOS app sources with `-swift-version 5 -strict-concurrency=complete`.
  - **Build check:** Read-only `swiftc -typecheck -swift-version 5 -strict-concurrency=complete -target arm64-apple-macosx14.0` passed with **0 errors and 0 warnings** for both `Packages/LivePhotoCore/Sources/LivePhotoCore/*.swift` and all `apps/macos/Sources/**/*.swift`.
- **`Concurrency.swift` (`LockedBox`, `SubprocessHelpers`) — VERIFIED FIXED:**
  - `Packages/LivePhotoCore/Sources/LivePhotoCore/Concurrency.swift:4-30` implements `LockedBox<Value>: @unchecked Sendable` using `NSLock` with `get()`, `set(_:)`, and `withLock(_:)`.
  - `Concurrency.swift:32-79` implements `SubprocessHelpers` (`ProgressUpdate`, `sanitizedEnvironment`, `parseProgressLine`, `isCancellation` checking `isUncaughtSignal || terminationStatus == 143 || terminationStatus == 130`).
- **`SubprocessRunner.swift` — VERIFIED FIXED (with 1 minor residual edge case):**
  - `SubprocessRunner.swift:40`: `onProcessCreated(proc)` now runs synchronously on `@MainActor` **before** `try proc.run()` (`line 118`), eliminating the fast-exit race.
  - `SubprocessRunner.swift:120, 124`: `try? writeHandle.close()` closes the parent write FD immediately after launch (and on `catch`).
  - `SubprocessRunner.swift:79-115`: Non-blocking `proc.terminationHandler` replaces `proc.waitUntilExit()`, detects `143`/`130`/`.uncaughtSignal` via `SubprocessHelpers.isCancellation`, protects `buffer`/`recentLines` inside `OutputState` + `state.lock`, and dispatches `onProgress`/`onComplete` via `Task { @MainActor in }`.
  - *Minor residual note:* `SubprocessRunner.swift:82` calls `(try? readHandle.readToEnd()) ?? Data()` inside `terminationHandler`; if a spawned grandchild inherited the pipe FD and stayed alive, `readToEnd()` still waits for EOF (unlike a non-blocking `O_NONBLOCK` drain).
- **`DiagnosticsLogger.swift` — VERIFIED FIXED:**
  - `DiagnosticsLogger.swift:11-15` caches a single `isoFormatter: ISO8601DateFormatter` instance and invokes both `rotateIfNeededLocked()` and `isoFormatter.string(from: Date())` inside `append()` under `lock` (`lines 51-55`).
- **`LivePhotoExporter.swift`, `MediaViewModel`, & `SelfTestRunner` `@Sendable` + Cancellation — VERIFIED FIXED:**
  - `LivePhotoExporter.swift:28-63`: Uses `SendableBox`, `VideoPumpState`, `FramePumpState`, `LockedBox`, `formatterLock` around `exifDateFormatter`, and `date.ISO8601Format()` (thread-safe).
  - `LivePhotoExporter.swift:170-189`: `importToApplePhotos` uses `LockedBox<String?>(nil)`.
  - `LivePhotoExporter.swift:246-248, 566-721, 740-928`: Both `exportVideoSource` and `exportFramesSource` wrap work in `withTaskCancellationHandler` (`cancelFlag = LockedBox(false)`), check `Task.checkCancellation()` / `cancelFlag.get()` in `requestMediaDataWhenReady` and `group.notify`, call `cancelReading()`/`cancelWriting()`, and throw `CancellationError`. `MediaViewModel+Export.swift:73-113` + `ExportTabView.swift:264-269` wire `exportTask` and user cancellation.
  - `LivePhotoExporter.swift:353-364, 387-433, 759-763`: Removed the redundant `AVMutableVideoComposition(propertiesOf:)` reader pass (now uses `AVAssetReaderTrackOutput` + `FilterEngine.shared.orientVideoImage`), anchored audio fade-out ramps to `compactedDurSec`/`comp.duration` after `removeTimeRange`, and removed the silent 72-frame override in `exportFramesSource` so single-frame exports match `sequenceTimeline`.
  - `MediaViewModel.swift:620-633, 678-692`, `MediaViewModel+Playback.swift:187-215`, `AppMain.swift:136-249, 323-339`: All mutable local captures in `@Sendable` closures replaced with `LockedBox`. `regenerateFilterThumbnails()` (`MediaViewModel.swift:842-869`) now tracks/cancels `thumbRenderTask`. `cleanupStaleTempDirectories()` (`MediaViewModel.swift:905`) sweeps `LivePhotoStudio_`, `LivePhotoPair_`, and `LivePhotoImport_`.

### B. Performance & Memory
- **H3 Live Playback Compositor Non-Reallocation — VERIFIED FIXED:**
  - `MediaViewModel.swift:170-171` adds `livePlaybackStateBox = LockedBox(EditState())` and `livePlaybackRenderSize: CGSize`.
  - `MediaViewModel+Playback.swift:130-142` (`buildLiveVideoComposition`) reads `stateBox.get()` per frame and sets `frameDuration` using `12...120` fps (`Int32(max(12, min(120, Int(sourceFPS.rounded()))))`).
  - `MediaViewModel+Playback.swift:222-237` (`updateLivePlayerComposition`) updates `livePlaybackStateBox` + audio mute/volume without reallocating `AVMutableVideoComposition`, rebuilding only when `desiredRenderSize` changes by `> 1.0` px.
- **H1 Off-`@MainActor` Frame Decode + Header-Only Load — VERIFIED FIXED:**
  - `MediaViewModel+FrameSequence.swift:534-536, 559-568` uses header-only `CGImageSourceCreateWithURL` + `CGImageSourceCopyPropertiesAtIndex` (`imageHeaderPixelSize`) instead of decoding `CIImage(contentsOf:)` on `@MainActor`.
  - `MediaViewModel+FrameSequence.swift:638-683` (`loadSpecificFrameImage`) decodes and downscales (`<= 1280px`) off `@MainActor` via `frameLoadTask` + `Task.detached` with `frameLoadGeneration` + `Task.isCancelled` guards.
- **48-Item LRU `framePreviewCache` — VERIFIED FIXED:**
  - `MediaViewModel+FrameSequence.swift:621-636` promotes cache hits in `framePreviewOrder` and evicts `framePreviewOrder.removeFirst()` while `framePreviewOrder.count > 48`.
- **Lazy `originalPreviewImage` — VERIFIED FIXED:**
  - `MediaViewModel.swift:35-41, 783-792, 830-834`, `MediaViewModel+Playback.swift:32-34, 86-88`, and `MediaViewModel+FrameSequence.swift:643-647, 673-677` only render/populate `originalPreviewImage` when `showOriginal == true` (setting it to `nil` otherwise).
- **Export Preview 65ms Coalesce — VERIFIED FIXED:**
  - `MediaViewModel.swift:804-808` sleeps `65_000_000` ns and checks `Task.isCancelled` when `simulateExport` (`selectedTab == .export && showQualityPreview`) is active.
- **`PlaybackProgressState` Isolation — VERIFIED FIXED:**
  - `MediaViewModel.swift:12-16, 51, 61-72` isolates `playheadSeconds`, `hoverTime`, and `isPlaying` in `PlaybackProgressState`.
  - Only `MediaCanvasView` (`MediaCanvasView.swift:6`) and `TimelineScrubberView` (`TimelineScrubberView.swift:6`) observe `@ObservedObject var playback: PlaybackProgressState`; `ContentView` and all 5 inspector tabs only observe `vm`, preventing 45Hz hover/playhead re-renders of inspector tabs.

### C. Mobile Parity & Code Sharing
- **`project.yml`, `iOSFilterEngine.swift`, `iOSModels.swift` — VERIFIED FIXED:**
  - `project.yml:7-9, 31-32` adds `LivePhotoCore` package dependency to `LivePhotoStudio_Mobile`.
  - `apps/mobile/iOS/Sources/iOSFilterEngine.swift` is deleted; `iOSMediaViewModel` and `iOSLivePhotoExporter` share `FilterEngine.shared` from `LivePhotoCore`.
  - `apps/mobile/iOS/Sources/iOSModels.swift` is trimmed from 557 lines to 88 lines of mobile/UIKit-only types (`AppAppearanceMode`, `AppSettings`, `MobileInspectorTab`, `FramePickerLayout`, `FrameItem`).
- **iOS/iPadOS Triple-Render Fix & Regression Found — PARTIAL / BUG FOUND:**
  - `iOSContentView.swift`, `iPadContentView.swift` (removed `.onChange(of: vm.editState)`), and `iOSMediaViewModel.swift:41` (removed `didSet { onEditStateChanged() }`) successfully eliminated the triple-render bug.
  - **Regression:** Unlike macOS (which uses `vm.editBinding(...)` in `AdjustTabView.swift`), `iOSContentView.swift` (`lines 149, 530, 542, 568, 578-596`) and `iPadContentView.swift` (`lines 100, 556, 613-622, 648-696`) still bind directly to `$vm.editState.*` or mutate `vm.editState` without calling `vm.onEditStateChanged()`. As a result, Adjust-tab sliders, filter preset taps, Auto, and Reset no longer trigger `renderFilteredPreview` on iOS/iPadOS.
- **`iOSMediaViewModel` & `iOSLivePhotoExporter` Parity — MOSTLY FIXED:**
  - `iOSMediaViewModel.swift:497-504` runs `async let` parallel loading (`scrubJob`, `pickerJob`, `waveJob`); `547-592` uses header-only `CGImageSourceCopyPropertiesAtIndex` + async `CGImageSourceCreateThumbnailAtIndex`; `793-824` decodes frames off `@MainActor` via `frameLoadTask`; `844-898` uses generation-guarded `renderTask` + 65ms coalesce + `thumbRenderTask`; `904-989` reuses `livePlaybackStateBox` compositor; `764-774` uses `sequenceTimeline`.
  - `iOSLivePhotoExporter.swift` now imports `LivePhotoCore`, uses `FilterEngine.shared`, `LockedBox`, `withTaskCancellationHandler`, `scanVideoFrameTimeline`, `AVAssetReaderTrackOutput`, compacted audio fade-out, `holdFrames` + `effectiveState` + `CVPixelBuffer` reuse cache, and `floor(...)`.
  - *Note:* Xcode iOS SDK is not installed in this CLI environment (`xcrun --sdk iphonesimulator` unavailable), so `apps/mobile` was audited statically rather than compiled.

### D. Test Coverage
- **`LivePhotoCoreTests.swift` — VERIFIED FIXED:**
  - `Packages/LivePhotoCore/Tests/LivePhotoCoreTests/LivePhotoCoreTests.swift` now contains **11 `@Test` cases** (`lines 10-174`): `sequenceTimelineWithHoldFramesAndDeletions`, `holdFramesClamping`, `resetVisualEditsPreservesTimingOnly`, `editStateCodableRoundTrip`, `resolutionTargetSizeAnd8KCap`, `fadeCurvesAndRAMLimits`, `stemMixSoloAndPresets`, `filterEngineScaleAndTilt`, `filterEnginePreferredTransform`, `subprocessHelpersBehavior`, and `lockedBoxConcurrency`.

---

## 2. Remaining Architectural & Quality Notes
1. **Fix iOS/iPadOS Adjust-tab `onEditStateChanged()` wiring (Medium):** Add `editBinding(...)` on `iOSMediaViewModel` (matching macOS `MediaViewModel.swift:247-257`) and call `vm.onEditStateChanged()` on Adjust/Filter/Auto/Reset/Audio-playback actions in `iOSContentView.swift` and `iPadContentView.swift`.
2. **Complete `iOSMediaViewModel` hygiene (Minor):** Add `deinit` cleanup (timer/observer/task cancellation), `48`-item LRU `framePreviewCache`, `sequenceTimeline` support in `stepKeyFrame` and `effectiveDurationForEstimate`, `Task { @MainActor in }` in `iOSPlayerLayerHostView`/`iPadPlayerLayerHostView` (instead of `DispatchQueue.main.async`), and enable `-strict-concurrency=complete` in `project.yml` (`OTHER_SWIFT_FLAGS`).
3. **Subprocess pipe drain & shared exporter (Minor):** Replace `readHandle.readToEnd()` in `SubprocessRunner.swift:82` with a non-blocking drain so leaked grandchild FDs cannot hang `terminationHandler`. Long-term, consolidate `LivePhotoExporter` into `LivePhotoCore` and remove unused legacy `@main` files `LivePhotoStudioiOSApp.swift` / `LivePhotoStudioiPadApp.swift`.
