# LivePhoto Studio — Release-Roadmap für die Mac-App

Diese Roadmap basiert auf den strukturierten Engineering-Arbeiten sowie **3 iterativen Review-Runden** mit 4 spezialisierten Agents (`macOS UX & HIG`, `Swift Architecture & Performance`, `Media & Local AI Pipeline`, `macOS Release, Security & QA` — Details siehe [docs/reviews/synthesis.md](docs/reviews/synthesis.md)).

**Aktueller Review-Stand (Runde 3):**
- **macOS UX & HIG:** `8.5 / 10` *(vorher 5.8 → 7.6)*
- **Swift Architecture & Performance:** `8.4 / 10` *(vorher 5.5 → 7.0)*
- **Media & Local AI Pipeline:** `8.6 / 10` *(vorher 5.5 → 7.3)*
- **macOS Release, Security & QA:** `8.3 / 10` *(vorher 3.0 → 6.8)*

**Gewählte Distributions-Strategie:**
- **macOS (`LivePhoto Studio` Pro):** **Direct Distribution** über Website / LemonSqueezy / Gumroad als **signierte, mit Hardened Runtime versehene und Apple-notarisierte `.dmg`** (optional Sparkle 2 nach Xcode-Einbindung).
- **iOS & iPadOS (`LivePhotoStudio_Mobile`):** Universelle Companion-App auf Basis von `Packages/LivePhotoCore` für den Apple App Store.

---

## Phase 0 & 1 — Architektur, Features & Media-Korrektheit *(Abgeschlossen)*

- [x] **Saubere Projektstruktur** in `/Users/richard/LivePhoto Studio` (`Packages/LivePhotoCore`, `apps/macos`, `apps/mobile`, `apps/shared`, `ai/`, `scripts/`, `prototypes/`, `docs/`).
- [x] **Shared SwiftPM Modul `LivePhotoCore` (`Models`, `FilterEngine`, `Concurrency`):**
  - Reine Domain-Typen (`Codable`, `Sendable`), `SequenceFrameSpan`, gemeinsame Core-Image-Engine (`FilterEngine.shared` inkl. `extendedLinearSRGB`, Aspect-Fit `scale`, `stretchFill` für Perspektive, `orientVideoImage`), `LockedBox<T>` & `SubprocessHelpers`.
- [x] **Neues Feature — Pro-Bild Frame-Dauer (`holdFrames`) + Sekunden-Anzeige:**
  - `holdFrames` (`1...240`) + Sekundenanzeige direkt unter jedem Bild (Grid, Liste, Inspector), Mehrfachauswahl-Batching, `↑`/`↓` Umordnung in Grid & Liste, inline `Sequenz-Framerate` im `Frames & Crop`-Tab und konsistenter `LivePhotoExporter`.
- [x] **Modulare macOS-App & Strict Concurrency (`0` Compiler-Warnungen unter `-strict-concurrency=complete`):**
  - `ContentView.swift` in 11 Views aufgeteilt, `MediaViewModel` über 5 Dateien + `Services/` (`DiagnosticsLogger.swift` mit rotierendem `os.Logger`, nicht-blockierender `SubprocessRunner.swift`), `PlaybackProgressState`-Isolation gegen 45Hz Inspector-Re-Renders, 48-Slot LRU-Frame-Cache & Off-MainThread-Decode, O(1) Live-Playback-Compositor-State-Box (`12...120 fps`), Export-Abbruch & atomares `replaceItemAt`.
- [x] **Media- & KI-Pipeline-Hardening:**
  - VFR-Timeline-Scan (`scanVideoFrameTimeline`), `AVAssetReaderTrackOutput` ohne überflüssige Composition, Audio-Fade/Cut auf kompaktierter Dauer nach gelöschten Frames, `htdemucs` `segment <= 7.5s`, `next_fast_len` RL-TV, Prozessgruppen-`SIGTERM`-Cleanup (`ai_pipeline.py` & `stem_splitter.py`).
- [x] **Automatisierte Tests & CI (lokal verifiziert):**
  - **11/11** Swift Testing Tests (`LivePhotoCoreTests`), **8/8** Python Unittests (`ai/tests/test_pipelines.py`), Clean-`PATH` `--self-test-ai-check`, `--self-test-frames` (`PHLivePhoto.request` `720x1080` PASSED) & GitHub Actions `.github/workflows/ci.yml`.

---

## Phase 2 — Native macOS UX, Signing-Hygiene & Local Packaging *(Abgeschlossen)*

- [x] **Undo / Redo (`⌘Z` / `⇧⌘Z`)** inkl. `UndoSnapshot(editState, frameURLs)` für `moveFrame` & `appendFramesPanel`, Bestätigungsdialoge, globales Canvas-Statusbanner (*„Im Finder zeigen“*, *„Systemeinstellungen“*), VoiceOver-Labels (`frameListRow`, `audioTimelineBar`), `StudioPlainButtonStyle`/`StudioPillButtonStyle` Disabled-Dimming, `HSplitView` & Finder/Dock File-Open (`StudioAppDelegate` + `.onOpenURL`).
- [x] **Hardened Runtime & Bundle-Hygiene:**
  - `LivePhotoStudio.entitlements` strikt auf `photos-library` beschränkt (`PythonRuntime.entitlements` für eingebettete Python-Runtime getrennt), `PrivacyInfo.xcprivacy`, tote Sparkle-Platzhalter aus `Info.plist` entfernt, alle 10 macOS Icon-Slots + `AppIcon.icns`, `.dSYM`, `LIVEPHOTO_FFMPEG_BIN`/`LIVEPHOTO_FFPROBE_BIN`-Forwarding, SHA-256-verifizierter Managed-AI-Runtime-Installer & `scripts/build_ai_runtime.sh`, Ad-hoc-Release-DMG (`build/LivePhotoStudio-2.3.dmg` + `.sha256`) verifiziert.

---

## Phase 3 — Externe Release-Schritte & Distribution *(Benötigt Apple Developer Account / Xcode.app)*

- [ ] **Apple Developer ID Signing, Notarization & Gatekeeper:**
  - `DEVELOPER_ID_APP` & `NOTARY_KEYCHAIN_PROFILE` konfigurieren und `bash scripts/release_macos.sh` ausführen (Signierung mit `--options runtime --timestamp`, `xcrun notarytool submit --wait`, `xcrun stapler staple`, `spctl -a -vvv`).
- [ ] **AI-Runtime-Archiv & Weights Hosting (Clean-Mac Out-of-the-Box):**
  - `scripts/build_ai_runtime.sh` auf Ziel-Release-Build ausführen (inkl. `htdemucs`-Weights & relokierbarem Python) und auf HTTPS/GitHub Releases mit SHA-256-Manifest bereitstellen; mittelfristig RIFE/Demucs als native CoreML/MLX-Pakete ohne Python/`.venv` portieren.
- [ ] **Optional v1.1 Auto-Update (Sparkle 2) & Lokalisierung (`en`):**
  - Sparkle 2 Framework per SwiftPM im `Xcode.app`-Workspace verknüpfen (`SPUStandardUpdaterController`, EdDSA `SUPublicEDKey`, `appcast.xml`).
- [ ] **Mobile Companion (`LivePhotoStudio_Mobile`) finalisieren:**
  - `editBinding` in `iOSMediaViewModel` für die Adjust-Slider in `iOSContentView`/`iPadContentView` verdrahten (in Round 3 Review entdeckt), Projekt mit `xcodegen generate` in `Xcode.app` bauen/archivieren und via TestFlight / App Store Connect einreichen.
- [ ] **Closed Beta (10–20 Mac-Tester) & v1.0 Public Mac Launch:**
  - Fokus auf frische macOS-Accounts (ohne Homebrew/Xcode), 8 GB vs. 32+ GB Apple Silicon Macs, gemischte Bildsequenzen & Direct-Checkout (LemonSqueezy / Gumroad).
