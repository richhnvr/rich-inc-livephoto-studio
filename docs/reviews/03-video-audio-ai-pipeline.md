# Media Pipeline & Local AI Audit — LivePhoto Studio

**Reviewer:** `Media & Local AI Pipeline Specialist`  
**Pipeline Score:** **5.5 / 10**

---

## Executive Verdict

The core Live Photo pairing mechanics (`MakerApple["17"]`, `com.apple.quicktime.content.identifier`, `still-image-time` timed metadata track, `.pvt` bundle structure, and `PHAssetCreationRequest` import) are structurally sound and work well for standard 8-bit SDR clips on the developer's machine.

However, the pipeline is **not production-ready for public release** and has several **Critical** and **High** correctness/reliability gaps:
1. **Broken portability & distribution**: Hardcoded `/opt/homebrew/bin/ffmpeg` (`stem_splitter.py`), hardcoded developer paths, a `944 MB` symlinked `.venv`, and unbundled `rife-ncnn-vulkan` / `ffmpeg` mean Local AI fails on any other Mac.
2. **`htdemucs` crash on >16 GB Macs**: `stem_splitter.py` passes `segment=10` to `htdemucs` (whose maximum supported segment is `7.8s`), causing both MPS and CPU fallback to crash.
3. **Audio desync & VFR mismatch**: Deleting frames in `exportVideoSource` compacts video PTS without compacting or shifting audio, and uses `nominalFrameRate` estimates instead of actual frame PTS.
4. **Anamorphic image distortion & data race**: `exportFramesSource` computes `targetSize` only from frame `0` and stretches differently proportioned images or per-frame crops non-uniformly, and mutates `writeErr` across queues without synchronization.
5. **Color-space & HDR/10-bit loss**: Both `FilterEngine` and `ai_pipeline.py` force 8-bit sRGB/Rec.709 pipelines, clipping 10-bit HLG/Dolby Vision HDR.

---

## Prioritized Findings

### Critical

#### C1. Hardcoded Developer Paths, Unbundled Dependencies & 944 MB `.venv` Break Public Distribution
- **Files:** `stem_splitter.py:18-19`, `ai_pipeline.py:23-32`, `MediaViewModel.swift:122-172`, `build_macos.sh:37-39`, `ai/requirements.txt:1-31`
- **Impact:** Homebrew `ffmpeg` is dynamically linked against dozens of Cellar dylibs and cannot be dropped into `.app` naively; `get_model("htdemucs")` (`stem_splitter.py:171`) silently downloads ~80 MB on first run while `--check` never verifies weights.
- **Solution:** Replace `ffmpeg` + Python runtime with native AVFoundation + CoreML/Metal/MLX-Swift or a managed on-demand runtime.

#### C2. `htdemucs` Segment Crash on >16 GB RAM Macs & MPS Concurrency Bug
- **File:** `ai/scripts/stem_splitter.py:163-209`
- **Details:** On `ram_gb > 16`, `segment=10` exceeds `htdemucs`'s hard cap (`7.8s` -> `ValueError`), and the `except Exception` falls back to CPU with the exact same `segment=10`, crashing every 24/32/64 GB Mac! Also `num_workers=jobs` (`2`/`4`) on `device="mps"` causes MPS memory spikes.
- **Solution:** Clamp `segment = min(segment, 7.5)` (`5.0` / `6.5` / `7.5`), force `num_workers=1` on MPS, and catch `RuntimeError` rather than `ValueError`.

#### C3. Severe Audio/Video Desync & Keyframe Drift When Deleting Frames in `exportVideoSource`
- **File:** `apps/macos/Sources/Engine/LivePhotoExporter.swift:212-223, 469-553`
- **Details:** Video deletion shifts subsequent frame PTS earlier (`skippedAccumSec`), while audio is copied unmodified from `t=0` and only hard-truncated at `compactedDurSec + 0.05`. Also `estFrameCount` / `keyRawIdx` use clamped `nominalFrameRate` (`12...60`) instead of real frame timestamps.
- **Solution:** Pre-scan real frame PTS/durations and build an `AVMutableComposition` removing deleted time ranges from audio too.

#### C4. Non-Uniform Anamorphic Stretching for Mixed Aspect Ratios & Per-Frame Crops in `exportFramesSource`
- **Files:** `LivePhotoExporter.swift:608-611, 640, 718`, `FilterEngine.swift:492-500`
- **Details:** `FilterEngine.scale(_:to:)` scales X and Y independently, squashing/stretching photos whose aspect ratio differs from frame `0` or per-frame crops.
- **Solution:** Use aspect-fit (letterbox/pillarbox over black/blurred canvas) or aspect-fill with uniform scale `s`.

#### C5. Unsynchronized Data Race on `writeErr` & Potential `DispatchGroup` Deadlock
- **File:** `LivePhotoExporter.swift:682-754`
- **Details:** `writeErr` in `exportFramesSource` is mutated from `mQueue` and `vQueue` without a lock and read on `group.notify`.
- **Solution:** Protect `writeErr` with `NSLock` / `OSAllocatedUnfairLock` and cancel writer cleanly on error.

---

### High

- **H1 (`ai_pipeline.py:406, 412-426`):** `num_out = max(len(current_entries), ...)` doubles video duration when `target_fps < source_fps` (e.g., 60fps → 30fps). Fix: `num_out = max(2, int(round(duration * target_fps)))`.
- **H2 (`ai_pipeline.py:287-301, 318, 337-344, 412-445`):** Spawns `rife-ncnn-vulkan` per frame (~4.5 GB PNG disk churn for 300 4K frames) and probes `packet=pts_time` instead of `frame=best_effort_timestamp_time`.
- **H3 (`FilterEngine.swift`, `LivePhotoExporter.swift`, `ai_pipeline.py`):** 10-bit HLG/Dolby Vision HDR and Display P3 wide-gamut clip to 8-bit sRGB/Rec.709; HEIC vs MOV can diverge in gamma.
- **H4 (`ai_pipeline.py:231-285, 383-395`):** RL-TV Deblur risks OOM on 8K frames on 8–16 GB Macs (`~3 GB/worker`); pad dimensions to `scipy.fft.next_fast_len`.
- **H5 (`MediaViewModel.swift:216-297, 1572-1818`):** Subprocess stderr is discarded, EOF `readabilityHandler` isn't cleared, `SIGTERM` orphans `rife-ncnn-vulkan`/`ffmpeg`, and `applyStemMixToVideo` uses `originalBackupURL` instead of the latest Video AI output.

### Medium

- **M1:** Single-image `holdFrames` collapse (`3.00s → 0.08s`) & synchronous full-res thumbnails in `loadFrames`.
- **M2 (`ai_pipeline.py:49-61`):** `--check` hardcodes `"numpy": True, "scipy": True, "pillow": True` instead of probing via `try/except ImportError`.
- **M3 (`LivePhotoExporter.swift:801-802`, `stem_splitter.py:93`):** Hardcoded `Apple/iPhone` TIFF tags; `35th` percentile noise floor in `stem_splitter.py` can thin continuous speech on short 2–3s Live Photos (`15th` percentile or VAD is safer).

---

## Packaging Recommendation for Mac App Release
1. **Eliminate `ffmpeg` / `ffprobe`:** Replace frame extraction, muxing, and audio denoise with native `AVAssetReader`/`AVAssetWriter` (`hevc_videotoolbox`) + `Accelerate` (`vDSP`) / `AVAudioEngine`.
2. **Bundle Native RL-TV + RIFE v4.26:** Port RL-TV Deblur (~150 lines) to Swift + `vDSP_DFT`/Metal (0 MB, in-memory `CVPixelBuffer`s); Developer-ID sign universal `rife-ncnn-vulkan` (links only Apple system frameworks) or convert RIFE v4.26 to CoreML `.mlpackage`.
3. **On-Demand Managed Demucs Pack:** Convert `htdemucs` to MLX Swift or CoreML `.mlpackage` (~45–85 MB) downloaded over HTTPS with SHA-256 verification into `~/Library/Application Support/LivePhotoStudio/Models/` (keeping the base `.app` ~50–70 MB).
