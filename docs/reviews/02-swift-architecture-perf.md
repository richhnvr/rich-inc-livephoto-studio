# Swift Architecture & Performance Audit — LivePhoto Studio

**Reviewer:** `Swift Architecture & Performance Auditor`  
**Overall Score:** **5.5 / 10**
- Core Imaging & Export Functionality: **7.5 / 10**
- Concurrency & Thread Safety: **4.5 / 10**
- Memory & CPU/GPU Performance: **4.5 / 10**
- Modularity, Persistence & Testability: **4.0 / 10**

---

## Executive Verdict

LivePhoto Studio delivers impressive feature depth, but its rapid growth into a ~7,400-line macOS app concentrated in 6 files (with >66% of code in `ContentView.swift` at ~3,000 lines and `MediaViewModel.swift` at ~1,900 lines) has introduced critical main-thread stalls on large image sequences, subtle concurrency/data-race bugs, and timeline edge-case mismatches between the preview and exporter.

---

## Prioritized Findings

### Critical

#### C1. Main-Thread Freeze & Multi-GB Memory Spike in `loadFrames(_:)`
- **Location:** `apps/macos/Sources/ViewModels/MediaViewModel.swift:1014-1034`
- **Root Cause:** `loadFrames` runs synchronously on `@MainActor` and calls `NSImage(contentsOf: u)` for every URL in `frameItems` and again for up to 18 `filmstripThumbnails`. Loading 100–300 high-res photos freezes the UI and retains full-resolution representations in RAM.
- **Fix:** Use an async `ThumbnailService` with `CGImageSourceCreateWithURL` + `CGImageSourceCreateThumbnailAtIndex` (`kCGImageSourceThumbnailMaxPixelSize: 192`) off `@MainActor` with bounded concurrency and reuse thumbnails for `filmstripThumbnails`.

#### C2. Unsynchronized Data Race on `writeErr` in `LivePhotoExporter.exportFramesSource`
- **Location:** `apps/macos/Sources/Engine/LivePhotoExporter.swift:680-763`
- **Root Cause:** `var writeErr: Error?` is mutated without synchronization from `mQueue` and `vQueue` and read inside `group.notify` (unlike `exportVideoSource`, which uses `NSLock`).
- **Fix:** Protect `writeErr` with `NSLock`/`OSAllocatedUnfairLock` and support `Task.isCancelled` + `writer.cancelWriting()`.

#### C3. Out-of-Order Thumbnail Corruption in `populateVideoFramePicker`
- **Location:** `apps/macos/Sources/ViewModels/MediaViewModel.swift:1109-1127`
- **Root Cause:** The `generateCGImagesAsynchronously` callback ignores `requested` `CMTime` and assigns thumbnails using a monotonically incremented `nextReqIdx` counter, mapping thumbnails to wrong frame indices whenever `AVAssetImageGenerator` completes out of order.
- **Fix:** Match callbacks by `requested` `CMTime` (just as `generateVideoThumbnailsAndScrubCache` does).

#### C4. Stale-Write Races, Unchecked Cancellation & Double-Render Bug
- **Location:** `apps/macos/Sources/ViewModels/MediaViewModel.swift:1348-1413`, `apps/macos/Sources/Views/ContentView.swift:71-73`
- **Root Cause:**
  1. `renderFilteredPreview(frameIndex:)` spawns untracked `DispatchQueue.global` work that can overwrite newer frames out of order.
  2. `onEditStateChanged()` never checks `work.isCancelled` before rendering or committing to main.
  3. `ContentView.swift:71-73` calls `vm.onEditStateChanged()` on `.onChange(of: vm.editState)`, while ViewModel mutators *also* call `onEditStateChanged()`, triggering **two full renders per edit**.
- **Fix:** Replace with a single generation-counter / cancellable `Task` pipeline and remove the duplicate render trigger.

#### C5. `sequenceTimeline` / `holdFrames` Preview–Export Divergence & Navigation Bugs
- **Location:** `Models.swift:424-426, 703-736, 755`, `MediaViewModel.swift:431-441, 478-484, 660-680, 1236-1252`, `LivePhotoExporter.swift:614-633`
- **Root Cause:**
  1. **Single-frame cliff (`holdFrames == 1` → `2`):** Default 1-frame sequence expands to 72f / 3.0s in summary/export, while the UI card shows `1 Frame / 0.04 s`; clicking `+` collapses duration from `3.00s` to `0.08s`.
  2. **Deleted frames unreachable & `stepKeyFrame` stuck:** `recalculateSequenceTimeline()` assigns `lastStartSec` to deleted frames, so `setPreviewFrame(deletedIdx)` or `stepKeyFrame` round-trips back to the adjacent kept frame.
  3. **Keyframe rounding mismatch:** `frameIndexForSequenceTime` uses half-open intervals whereas `exportFramesSource` uses `.rounded()`.
- **Fix:** Extract a shared `SequenceTimelineBuilder` in `Models`, step `stepKeyFrame` across kept indices directly, and decouple `selectedFrameIndex` previewing from timeline scrubbing.

---

### High

#### H1. Synchronous Main-Thread Decode & Double `CIContext` Render in `loadFrameAtTime`
- **Location:** `MediaViewModel.swift:1325-1346, 1463-1490`
- **Fix:** Cache downscaled (`≤1280px`) `CGImage`/`CIImage` entries in an async LRU cache and render `originalPreviewImage` lazily when `showOriginal` is active.

#### H2. Redundant Compositor Pass & Audio Desync on Deleted Frames in Video Export
- **Location:** `LivePhotoExporter.swift:245-254, 494-500, 539-544`
- **Fix:** Read native hardware YUV frames and apply `preferredTransform` inside `FilterEngine`; build `AVMutableComposition` using kept audio time ranges so deleted middle frames don't desync audio.

#### H3. Mid-Playback `AVMutableVideoComposition` Reallocation & 30fps Clamp
- **Location:** `MediaViewModel.swift:1435-1441, 1496-1508`
- **Fix:** Use a custom `AVVideoCompositing` parameter box instead of replacing `item.videoComposition` on every slider drag, and preserve `sourceFPS` instead of hardcoding `timescale: 30`.

#### H4. `readabilityHandler` EOF Busy-Spin, Unsynchronized `buffer`, & Premature Cancel State
- **Location:** `MediaViewModel.swift:1573-1636, 1770-1818`
- **Fix:** Use `FileHandle.bytes.lines` (or set `readabilityHandler = nil` on EOF `data.isEmpty`) and only reset `aiRunning`/`stemRunning` in the process termination callback.

#### H5. Missing `deinit` Lifecycle Cleanup & Unbounded Disk Accumulation
- **Location:** `MediaViewModel.swift:112-117, 865, 1540-1543`
- **Fix:** Add `deinit` to invalidate timers, remove notification observers, and terminate child processes; sweep temp paste directories and cap `Application Support` caches.

#### H6. Duplicate `AVAssetImageGenerator` Allocation & Synchronous JPEG Simulation
- **Location:** `MediaViewModel.swift:1305-1323`, `FilterEngine.swift:178-209`
- **Fix:** Reuse one `AVAssetImageGenerator` per `videoAsset` and throttle/debounce export preview JPEG round-trips.

---

### Medium
- **M1:** Enable strict concurrency checking (`-strict-concurrency=complete`) and isolate `@Sendable` boundaries cleanly.
- **M2:** Reuse `CGColorSpace` and `DateFormatter` in `LivePhotoExporter`, stream waveform peaks directly into fixed bins, and run thumbnail/waveform/frame-picker extraction concurrently with `async let`.
- **M3:** Decouple pure `Codable` domain models from `AppKit`/`SwiftUI` and `UserDefaults`; separate `hasVisualEdits` from `hasTimingEdits`.
- **M4:** Replace CLI `SelfTestRunner` flags inside `@main` with dedicated `XCTest` / `Swift Testing` targets.

---

## Concrete Module-Splitting Plan
1. **`Packages/LivePhotoCore`** (`Models/`, `Timeline/`, `Rendering/`, `Export/`, `Tests/LivePhotoCoreTests/`).
2. **`apps/macos/Sources/Services/`** (`SettingsStore`, `MediaIngestionService`, `ThumbnailAndWaveformService`, `SubprocessRunner`, `AppKitDialogService`).
3. **`apps/macos/Sources/ViewModels/`** (`MediaSessionViewModel`, `FramePickerViewModel`, `PlaybackCoordinator`, `AIWorkflowViewModel`, `ExportViewModel`).
4. **`apps/macos/Sources/Views/`** (`Theme/`, `Components/`, `Canvas/`, `Inspector/`, `Settings/`, thin `ContentView.swift` < 150 lines).
