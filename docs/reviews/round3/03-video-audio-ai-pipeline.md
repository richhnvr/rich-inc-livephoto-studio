# Media & Local AI Pipeline Audit — Round 3 (LivePhoto Studio)

**Round 2 Baseline:** `7.3 / 10` (Not yet met)
**Round 3 Score:** **`8.6 / 10`**
**Release Bar (`>= 8.0 / 10`):** **YES — MET**

## Subscores (Round 3 vs Round 2)
- **Filter & Geometry Engine (`FilterEngine`):** `9.0 / 10` (was `~7.2`)
- **Video & Live Photo Export (macOS + iOS Parity):** `9.0 / 10` (was `~7.0`)
- **Local AI Pipelines & Process/Signal Safety:** `8.5 / 10` (was `~7.3`)
- **Automated Pipeline & Core Tests:** `8.5 / 10` (was `~7.5`)
- **AI Runtime Packaging / Clean-Mac Readiness:** `7.5 / 10` (was `~7.0`)

---

## Verified Evidence for Round 2 Blockers

### 1. `FilterEngine` Perspective Warp & Shared Pipeline — **VERIFIED FIXED**
- **Shared Module:** `Packages/LivePhotoCore/Sources/LivePhotoCore/FilterEngine.swift` (lines 7–528). `iOSFilterEngine.swift` is removed; both macOS (`apps/macos`) and iOS (`apps/mobile/iOS`) import `LivePhotoCore` and call `FilterEngine.shared`.
- **Color Space:** `FilterEngine.swift:14-21` configures `CIContext` with `.workingColorSpace: CGColorSpace.extendedLinearSRGB` and `.outputColorSpace: CGColorSpace.sRGB` (GPU renderer).
- **Aspect-Fit `scale(_:to:)`:** `FilterEngine.swift:506-523` computes `min(targetSize.width / srcSize.width, targetSize.height / srcSize.height)`, centers `dx, dy`, and composites over `.black` when aspect ratios differ.
- **Perspective Tilt `stretchFill`:** `FilterEngine.swift:496-504` defines `private func stretchFill(_:to:)`, and `applyGeometry` (line 297) uses `img = stretchFill(cropped, to: CGSize(width: fw, height: fh))` after `CIPerspectiveTransform` + `safeRect` crop so asymmetric tilt fills edge-to-edge without black bars.
- **`orientVideoImage`:** `FilterEngine.swift:42-55` transforms `AVAssetTrack.preferredTransform` into CoreImage Y-up space (`b: -preferredTransform.b, c: -preferredTransform.c`) and normalizes origin to `(0, 0)`.

### 2. macOS & iOS `LivePhotoExporter` Parity & Correctness — **VERIFIED FIXED**
Inspected `apps/macos/Sources/Engine/LivePhotoExporter.swift` and `apps/mobile/iOS/Sources/iOSLivePhotoExporter.swift`:
- **VFR Frame Scan (`scanVideoFrameTimeline`):** Present in macOS (`270, 946-963`) and iOS (`224, 876-893`), scanning sample PTS/durations with `AVAssetReaderTrackOutput(track:outputSettings: nil)`.
- **Native Video Reader + Orientation:** Both use `AVAssetReaderTrackOutput` (`32BGRA`, `alwaysCopiesSampleData = false`) and orient directly via `FilterEngine.shared.orientVideoImage(..., preferredTransform: prefTransform)` (macOS `353-364, 626`; iOS `305-316, 574`).
- **Audio Compaction & Envelope Timebase:** Both build an `AVMutableComposition`, remove `deletedRanges.reversed()`, and anchor `cutStart`, `rawCutEnd`, `fadeIn`, and `fadeOut` to compacted `audioDurSec = max(0.05, min(compactedDurSec, CMTimeGetSeconds(comp.duration)))` (macOS `373-434`; iOS `324-384`).
- **Atomic Loose-Pair Replacement (macOS):** `exportAsLoosePair` (`108-140`) uses `replaceOrMove`, calling `fileManager.replaceItemAt(dst, withItemAt: src, backupItemName: nil, options: .usingNewMetadataOnly)` when overwriting existing targets.
- **Unified `holdFrames` (`sequenceTimeline` match):** `Models.swift:700-728` clamps `holdFrames` to `1...240` (default `1`). Both macOS (`759-766`) and iOS (`705-712`) expand `keptFrames` via `repeatElement(item, count: state.holdFrames(forFrame: item.origIndex))` and compute `keyIdx = floor(keyTimeSeconds * effectiveFPS)`.
- **Cancellation:** Both wrap video and frame exports in `withTaskCancellationHandler` with `cancelFlag`, `Task.checkCancellation()`, loop cancellation checks, `reader.cancelReading()`, and `writer.cancelWriting()` (macOS `246-721, 740-928`; iOS `201-669, 686-873`).
- **Fake Apple/iPhone TIFF Tags Removed:** `writeHEIC` on both macOS (`971-984`) and iOS (`914-927`) writes only `kCGImagePropertyTIFFDateTime` in `kCGImagePropertyTIFFDictionary`.

### 3. Python AI Pipeline & Signal Handling — **VERIFIED FIXED**
Inspected `ai/scripts/ai_pipeline.py` and `ai/scripts/stem_splitter.py`:
- **Tracked Subprocess & `SIGTERM` Cleanup:** Both implement `run_tracked_subprocess` (`Popen(..., start_new_session=True)` under `_ACTIVE_CHILD_LOCK`), `terminate_active_child()` (`os.killpg(..., SIGTERM)` with 1.5s wait and `SIGKILL` fallback), and `install_sigterm_handler(work_dir)` which terminates the active child, deletes `work_dir`, restores `signal.SIG_DFL`, and re-raises `os.kill(os.getpid(), signal.SIGTERM)` (`ai_pipeline.py:322-377, 410`; `stem_splitter.py:34-89`).
- **Coverage of `run_split` & `run_mix`:** `stem_splitter.py` installs `install_sigterm_handler(work_dir)` in both `run_split` (line 244) and `run_mix` (line 353), and routes FFmpeg calls through `run_checked_ffmpeg` -> `run_tracked_subprocess`.
- **Safe/Lazy Imports for `--check`:** `stem_splitter.py` guards `numpy` and `scipy` imports (`17-29`) and quotes `"np.ndarray"` annotations (`152, 213, 219`). Verified directly with system `python3` (which lacks `numpy`/`scipy`): `stem_splitter.py --check` and `ai_pipeline.py --check` both exit `1` and emit valid JSON (`"numpy": false, "scipy": false, "ready": false`) without crashing.

### 4. Tests — **VERIFIED PASSING**
- **Python Pipeline Tests (`ai/tests/test_pipelines.py`):** Executed `./ai/.venv/bin/python -m unittest discover -s ai/tests -v` -> **8/8 passed** in `1.746s` (including `test_sigterm_handler_cleans_workdir_and_reraises_sigterm` and `test_stem_splitter_check_handles_missing_numpy_cleanly`).
- **Swift Core Tests (`Packages/LivePhotoCore/Tests/LivePhotoCoreTests/LivePhotoCoreTests.swift`):** Executed `swift test` in `Packages/LivePhotoCore` -> **11/11 passed** in `0.062s` (including `filterEngineScaleAndTilt` and `filterEnginePreferredTransform`).

---

## Remaining Non-Blocking Notes
1. **Clean-Mac AI Distribution & HDR:** `scripts/build_ai_runtime.sh` + `MediaViewModel+AI.swift:116-189` now add SHA-256-verified relocatable AI runtime archive support via `LIVEPHOTO_AI_RUNTIME_URL`, though a default hosted runtime URL / native AVFoundation fallback is not yet built in, and `htdemucs` weights (`weights_cached: false` in test env) still download on first run if not pre-staged. Video export remains 8-bit SDR / Rec.709 (`32BGRA` + `ITU_R_709_2`).
2. **Older Python Compatibility (`ai_pipeline.py`):** `ai_pipeline.py:107-286` uses unquoted `np.ndarray` type hints without `from __future__ import annotations`; this works on Python 3.14/3.15 (PEP 649), but would raise `AttributeError` on Python <= 3.13 when `numpy` is absent.
3. **Tilt Corner Test Assertion:** `LivePhotoCoreTests.swift:121-129` verifies tilted `extent.size > 16` and `renderCGImage != nil`, whereas pixel-level corner-fill verification is handled in `AppMain.swift:170-189` rather than `LivePhotoCoreTests`.
