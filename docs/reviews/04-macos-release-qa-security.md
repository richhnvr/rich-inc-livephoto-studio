# macOS Release, Security & QA Audit — LivePhoto Studio

**Reviewer:** `macOS Release & QA Engineer`  
**Release Readiness Score:** **3.0 / 10 (Not Ready for External Distribution)**

---

## Executive Verdict

While the core Swift/CoreImage/AVFoundation Live Photo export engine (`LivePhotoExporter.swift`, `FilterEngine.swift`) is functionally solid, **the current macOS build cannot run AI features on any machine other than the developer's Mac and will be blocked by macOS Gatekeeper on all user Macs.** The app is built via a raw `swiftc` script with ad-hoc signing (`--sign -`), lacks Hardened Runtime, entitlements, notarization, dSYMs, auto-updates (Sparkle 2), crash/diagnostic logging, and automated tests, and relies on hardcoded user paths and `/opt/homebrew/bin/ffmpeg` while omitting the Python/PyTorch/RIFE/FFmpeg runtime from the `.app` bundle.

**Recommended Distribution Path:** **Direct Distribution** (Website / LemonSqueezy / Gumroad) with a signed, Hardened Runtime, Apple-notarized `.dmg` + Sparkle 2 updates — alongside keeping the **iOS/iPadOS** companion on the App Store.

---

## Prioritized Findings

### Critical

#### 1. Ad-Hoc Signing & Missing Hardened Runtime / Notarization (Gatekeeper Rejection)
- **Files:** `scripts/build_macos.sh:84-85`, `project.yml:79-99`
- **Impact:** macOS Gatekeeper blocks downloaded ad-hoc apps. Using `--deep` also breaks notarization with nested binaries (`rife-ncnn-vulkan`, Python `.so`/`.dylib`, `ffmpeg`).
- **Checklist:**
  - Create `apps/macos/Resources/LivePhotoStudio.entitlements` (and `PythonRuntime.entitlements` for Python/PyTorch/Vulkan if needed: `com.apple.security.cs.disable-library-validation`, `com.apple.security.cs.allow-unsigned-executable-memory` / `allow-jit` scoped to helper binaries).
  - Replace `codesign --deep --sign -` with **inside-out** `Developer ID Application` signing (`--options runtime --timestamp --force`) for all nested binaries before signing the outer `.app`.
  - Integrate `xcrun notarytool submit --wait` and `xcrun stapler staple`.

#### 2. Missing Bundled AI Runtime & Hardcoded Developer Paths
- **Files:** `scripts/build_macos.sh:37-39`, `project.yml:85-88`, `MediaViewModel.swift:127-172, 304-323`, `AppMain.swift:207-218`, `ai_pipeline.py:23-29`, `stem_splitter.py:18-19`, `setup_ai_env.sh:5, 12-21`
- **Impact:** Video AI and Stem-Splitter fail completely on clean user Macs (`PATH` in Finder-launched GUI apps excludes `/opt/homebrew/bin`; `stem_splitter.py` strictly hardcodes `/opt/homebrew/bin/ffmpeg`; `ai/.venv` is a non-relocatable local symlink).
- **Checklist:**
  - Remove all developer-machine paths from Swift and Python.
  - Bundle `rife-ncnn-vulkan`, `rife-v4.26`, and statically linked/re-signed `ffmpeg` + `ffprobe` inside `Contents/Resources/` (or `Contents/Helpers/`), and pass `LIVEPHOTO_FFMPEG_BIN` / `LIVEPHOTO_FFPROBE_BIN` from Swift.
  - Replace host `python3 -m venv` with either a bundled relocatable Python (`python-build-standalone`) OR an in-app on-demand installer downloading a signed, SHA-256-verified AI runtime tarball + `htdemucs` weights into `~/Library/Application Support/LivePhotoStudio/ai_runtime/`.

#### 3. Broken In-App AI Installer/Uninstaller UX & Silent Network Model Download
- **Files:** `Models.swift:158-159`, `MediaViewModel.swift:190-297`, `stem_splitter.py:171`
- **Impact:** `videoAIInstalled` and `audioStemAIInstalled` default to `true`, `installVideoAI()`/`installAudioStemAI()` only run `--check` without installing anything, uninstall only deletes output caches, and `get_model("htdemucs")` silently hits HuggingFace/PyTorch Hub on first run without checksum verification or offline error handling.
- **Checklist:**
  - Default `videoAIInstalled` and `audioStemAIInstalled` to `false` until verified on disk.
  - Implement real download + SHA-256 verification + extraction for runtime installation and full removal on uninstall.
  - Pre-bundle or explicitly download `htdemucs` weights during setup.

---

### High

#### 4. Raw `swiftc` Build Script Lacks Xcode/SPM Reproducibility, dSYMs, and Complete AppIcon Assets
- **Files:** `scripts/build_macos.sh`, `project.yml:79-99`, `apps/shared/Assets/AppIcon.xcassets/AppIcon.appiconset/Contents.json`
- **Checklist:**
  - Standardize on `xcodebuild` with shared `Info.plist`, `DEBUG_INFORMATION_FORMAT = dwarf-with-dsym`, and explicit architecture decision (`arm64` vs `arm64 x86_64` Universal).
  - Add `CFBundleDocumentTypes` / `UTImportedTypeDeclarations` to `Info.plist` for `.pvt`, `.mov`, `.mp4`, `.heic` (Finder "Open With" & Dock drops).
  - Populate all macOS icon sizes (`16x16` through `512x512@2x`) in `AppIcon.appiconset`.

#### 5. Zero Auto-Update Mechanism & Zero Crash/Diagnostic Logging
- **Files:** `AppMain.swift:33-63`, `MediaViewModel.swift:1567-1628, 1772-1818`
- **Checklist:**
  - Integrate **Sparkle 2** (`SUFeedURL`, EdDSA `SUPublicEDKey`, "Nach Updates suchen…" menu item).
  - Adopt `os.Logger` and capture bounded subprocess stderr/stdout into rotating logs (`~/Library/Logs/LivePhotoStudio/`) with a "Diagnosebericht exportieren" action.

#### 6. Uncleaned Temp/Cache Files, Subprocess Env Leakage & Cancel Signal Leaks
- **Files:** `MediaViewModel.swift:208-212, 864-880, 1540-1543, 1633, 1669-1672, 1720-1723, 1765`, `ai_pipeline.py:307, 481`, `stem_splitter.py:152, 234, 262, 304`, `LivePhotoExporter.swift:83-84`
- **Checklist:**
  - Sanitize subprocess environment (strip `PYTHONPATH`, `PYTHONHOME`, `DYLD_*`).
  - Register `signal.signal(signal.SIGTERM, ...)` in both Python scripts so cancelled jobs clean up temp frame directories.
  - Sweep stale paste/AI temp dirs and enforce an LRU cap on `Application Support/LivePhotoStudio/`.
  - Make `exportAsLoosePair` render to temp first and replace target files atomically on success.

#### 7. QA & Automated Testing Gaps
- **Files:** `AppMain.swift:10-24, 67-269`
- **Checklist:**
  - Add `LivePhotoStudioTests` (`XCTest`) in `project.yml` and `pytest` tests for `ai_pipeline.py` / `stem_splitter.py`.
  - Add GitHub Actions macOS CI running unit tests and clean-`PATH` smoke tests.

---

### Medium

#### 8. Direct Distribution vs Mac App Store & iOS/iPadOS Companion Alignment
- **Files:** `project.yml:16-99`, `apps/macos/Resources/PrivacyInfo.xcprivacy`, `apps/mobile/`
- **Trade-off Summary:** Direct Distribution is strongly recommended for macOS Pro (supports local Python/RIFE/FFmpeg, Sparkle 2, no sandbox barriers). Mac App Store would require Core ML / Metal rewrites or a "Lite" tier.
- **Checklist:** Move `PrivacyInfo.xcprivacy` to `apps/shared/Resources/`, extract `LivePhotoCore` shared Swift Package for macOS + iOS + iPadOS, and add English localization (`Localizable.xcstrings`).

---

## Pre-Release Verification & Notarization Pipeline

1. **Preflight & Tests:** `pytest ai/tests/` + `xcodebuild test` + version consistency check.
2. **Archive Build:** `xcodebuild archive -scheme LivePhotoStudio_macOS_Direct -configuration Release ENABLE_HARDENED_RUNTIME=YES DEBUG_INFORMATION_FORMAT=dwarf-with-dsym`.
3. **Inside-Out Signing:** Sign all nested `.so`/`.dylib`/helpers (`rife-ncnn-vulkan`, `ffmpeg`, `ffprobe`, Python, `Sparkle.framework`) with `Developer ID Application` + `--options runtime --timestamp`, then sign `.app`.
4. **Clean-Environment Verification:** `codesign --verify --deep --strict` + clean `PATH=/usr/bin:/bin:/usr/sbin:/sbin` smoke test + `otool -L`/`strings` check for zero dev/Homebrew paths.
5. **DMG & Notarization:** Build `.dmg` with `/Applications` link → sign `.dmg` → `xcrun notarytool submit --wait` → `xcrun stapler staple` → `spctl -a -vvv`.
6. **Sparkle Appcast:** Sign DMG with Sparkle `sign_update` (EdDSA) → publish `appcast.xml` + release artifact.
