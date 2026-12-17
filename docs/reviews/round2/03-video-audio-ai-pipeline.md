# Media Pipeline & Local AI Audit — Round 2 (LivePhoto Studio)

**Reviewer:** `Media & Local AI Pipeline Specialist`  
**Round 1 Score:** `5.5 / 10`  
**Round 2 Score:** **`7.3 / 10`**  
**Release Bar (`>= 8.0 / 10`):** **Not yet met**

---

## 1. Round 1 Verification Summary
- `htdemucs` `segment <= 7.5` + `num_workers=1` on MPS + `15th` percentile speech floor: **FIXED**.
- `compute_target_frame_count` no longer doubling duration when downsampling: **FIXED**.
- `best_effort_timestamp_time`, `next_fast_len` RL-TV FFT + 8K/16GB worker cap: **FIXED**.
- `exportVideoSource` header PTS scan + `AVMutableComposition` audio compaction (macOS), `FilterEngine.scale` aspect-fit, `extendedLinearSRGB` (macOS), atomic `exportAsLoosePair`, removed fake Apple/iPhone TIFF tags (macOS), `applyStemMixToVideo` target preservation, Python `unittest` (6/6), RIFE bundled in `.app`: **FIXED**.

---

## 2. Remaining Pipeline Bugs & Packaging Caveats
1. **iOS Pipeline Parity Gaps (`iOSLivePhotoExporter.swift`, `iOSFilterEngine.swift`):** Missing `scanVideoFrameTimeline` + `AVMutableComposition` audio compaction, still using `sRGB` working space and fake Apple/iPhone TIFF tags.
2. **`SIGTERM` Cancellation & Orphaned Child Process Bug:** `_handle_sigterm` calling `sys.exit(143)` prevents `proc.terminationReason == .uncaughtSignal` from triggering in `SubprocessRunner.swift` and doesn't kill active `ffmpeg`/`rife` child processes (`run_mix` also lacks `SIGTERM` handler).
3. **macOS Audio Fade-Out Timebase Bug on Deleted Frames (`LivePhotoExporter.swift:353-398`):** `cutStart`/`rawCutEnd`/`fadeIn`/`fadeOut` are evaluated against uncompacted `durSec` instead of `compactedDurSec`, clipping fade-out when frames are deleted.
4. **`FilterEngine.swift:289` Perspective Tilt Scaling:** `applyGeometry` calls `scale(cropped, to:)` after `CIPerspectiveTransform`, which now adds black bars instead of refitting bounds.
5. **AI Runtime Packaging for Clean Macs & Top-Level Imports:** End-user DMG still needs a real on-demand/managed runtime setup (replacing dev `setup_ai_env.sh` message) + `ffmpeg`/`htdemucs` weights handling; `stem_splitter.py` top-level `numpy`/`scipy` imports mask `--check`.
6. **HDR / 10-Bit Preservation:** Currently 8-bit SDR/Rec.709 end-to-end.

---

## 3. Items Needed to Reach `>= 8.0 / 10`
1. Port `scanVideoFrameTimeline` + audio compaction + `extendedLinearSRGB` + TIFF cleanup to `iOSLivePhotoExporter` / `iOSFilterEngine`.
2. Fix `SIGTERM` re-raise / exit-code `143` cancellation detection and child PID termination in `ai_pipeline.py`, `stem_splitter.py`, and `SubprocessRunner.swift`.
3. Compute audio cut/fade envelopes against `compactedDurSec` after `removeTimeRange` in `LivePhotoExporter.swift`.
4. Use aspect-fill / crop-back inside `FilterEngine.applyGeometry` perspective tilt (not aspect-fit `scale()`).
5. Replace dev-only `setup_ai_env.sh` end-user prompt with real managed runtime/weights verification + native AVFoundation/Accelerate fallback path.
