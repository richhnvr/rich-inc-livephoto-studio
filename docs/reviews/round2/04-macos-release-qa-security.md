# macOS Release, Security & QA Audit — Round 2 (LivePhoto Studio)

**Reviewer:** `macOS Release & QA Engineer`  
**Round 1 Score:** `3.0 / 10`  
**Round 2 Score:** **`6.8 / 10`**  
**Release Bar (`>= 8.0 / 10`):** **Not yet met**

---

## 1. Round 1 Verification Summary
- Shared `Info.plist` (`CFBundleDocumentTypes` + Sparkle keys), Hardened Runtime `.entitlements`, `PrivacyInfo.xcprivacy` in `apps/shared/Resources/`, zero `/Users/richard/...` paths in `apps/` and `ai/scripts/`: **Verified**.
- Bundled universal `rife/` inside `.app/Contents/Resources/rife/`, `.dSYM` generation, `os.Logger` + rotating logs (`DiagnosticsLogger.swift`), sanitized subprocess env (`SubprocessRunner.swift`), `SIGTERM` cleanup, temp/cache pruning, `LivePhotoCoreTests` (7/7), `ai/tests/test_pipelines.py` (6/6), GitHub Actions CI, inside-out `release_macos.sh` + DMG build: **Verified**.

---

## 2. Remaining Release, Security & QA Gaps
1. **Critical — Clean-Mac AI Runtime (`Python`, `ffmpeg`/`ffprobe`, `htdemucs` weights):** `LivePhotoStudio-2.3.dmg` still lacks bundled/on-demand relocatable Python + `ffmpeg`/`ffprobe` + verified `htdemucs` weights; `installVideoAI()`/`installAudioStemAI()` still reference `scripts/setup_ai_env.sh` instead of a managed runtime installer or native fallback.
2. **High — Sparkle 2 Not Integrated (Plist Stubs Only):** `Info.plist` has placeholder `SUPublicEDKey` without `SPUStandardUpdaterController` or Sparkle SPM dependency.
3. **Medium-High — Over-Broad Entitlements on Main `.app`:** `disable-library-validation` & `allow-unsigned-executable-memory` belong on `PythonRuntime.entitlements` (for helper binary), not the outer Swift GUI app.
4. **Medium — Finder/Dock Open Handler & `AppIcon.appiconset`:** `AppMain.swift` needs `.onOpenURL` / `application(_:open:)` for `CFBundleDocumentTypes`; `AppIcon.appiconset` needs all macOS icon sizes.
5. **Medium — Script Hygiene:** `trap` cleanup in `release_macos.sh`/`run_tests.sh`, `$HOME/Desktop` in `build_macos.sh`, `FileManager.replaceItemAt` in `exportAsLoosePair`, log rotation inside `append()`.

---

## 3. Concrete Items Required to Reach `>= 8.0 / 10`
1. Implement real on-demand SHA-256-verified AI runtime + `ffmpeg`/`htdemucs` installer (or clean runtime manifest/installer + native fallback) and pass `LIVEPHOTO_FFMPEG_BIN` / `LIVEPHOTO_FFPROBE_BIN`.
2. Cleanly scope `LivePhotoStudio.entitlements` vs `PythonRuntime.entitlements`.
3. Wire Sparkle 2 or remove dead placeholder keys until Sparkle framework is linked; add `.onOpenURL` + `application(_:open:)` for Finder/Dock drops.
4. Populate all macOS icon slots in `AppIcon.appiconset` + add `trap` cleanup & `$HOME/Desktop`.
