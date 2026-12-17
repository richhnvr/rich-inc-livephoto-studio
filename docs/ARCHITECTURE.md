# LivePhoto Studio — Architektur & Struktur

## Verzeichnisstruktur

```text
LivePhoto Studio/
├── README.md
├── ROADMAP.md                      # Phased Mac App Release Roadmap (Round 1–3 Status)
├── Package.swift                   # SwiftPM Manifest (LivePhotoCore + StrictConcurrency)
├── project.yml                     # XcodeGen-Definition (macOS Direct + Mobile Universal)
├── .github/workflows/ci.yml        # GitHub Actions CI (Swift Testing + Python unittest + DMG)
├── .gitignore
├── Packages/
│   └── LivePhotoCore/
│       ├── Sources/LivePhotoCore/
│       │   ├── Models.swift        # Pure Codable/Sendable Domain, EditState, SequenceTimeline
│       │   ├── FilterEngine.swift  # Shared macOS/iOS CoreImage Engine (extendedLinearSRGB)
│       │   └── Concurrency.swift   # LockedBox<T> & SubprocessHelpers
│       └── Tests/LivePhotoCoreTests/
│           └── LivePhotoCoreTests.swift  # 11 Swift Testing (@Test) Cases
├── apps/
│   ├── macos/
│   │   ├── Sources/
│   │   │   ├── App/AppMain.swift   # StudioAppDelegate (Finder/Dock Open), Commands & SelfTests
│   │   │   ├── Models/Models.swift # AppAppearanceMode, FrameItem, AppSettings
│   │   │   ├── Services/           # DiagnosticsLogger (os.Logger + 2MB Rotation), SubprocessRunner
│   │   │   ├── Engine/             # LivePhotoExporter (macOS)
│   │   │   ├── ViewModels/         # MediaViewModel + PlaybackProgressState + AI/Export/FrameSequence
│   │   │   └── Views/              # 11 modulare Studio-Views (StudioTheme, Tabs, Canvas, Scrubber)
│   │   └── Resources/
│   │       ├── Info.plist
│   │       ├── LivePhotoStudio.entitlements
│   │       ├── PythonRuntime.entitlements
│   │       └── AppIcon.icns
│   ├── mobile/                     # iPhone 9:16 + iPadOS 4:3 (teilt LivePhotoCore)
│   │   ├── MobileApp/
│   │   ├── iOS/Sources/            # iOSModels, iOSLivePhotoExporter, iOSMediaViewModel, iOSContentView
│   │   └── iPadOS/Sources/         # iPadContentView
│   └── shared/
│       ├── Assets/AppIcon.xcassets # Vollständige macOS (16..512@2x) + iOS (1024) Slots
│       └── Resources/PrivacyInfo.xcprivacy
├── ai/
│   ├── scripts/
│   │   ├── ai_pipeline.py          # VFR-Deduplizierung, RL-TV Deblur, RIFE v4.26 + SIGTERM-Cleanup
│   │   └── stem_splitter.py        # Demucs (htdemucs) Stem-Separation, Mix & Denoise + SIGTERM-Cleanup
│   ├── tests/test_pipelines.py     # 8 Python Unittests inkl. SIGTERM & fehlendes numpy --check
│   ├── tools/rife/                 # Universal rife-ncnn-vulkan + rife-v4.26 Weights
│   ├── .venv                       # Lokale Python-Laufzeitumgebung (nicht im Git)
│   └── requirements.txt
├── scripts/
│   ├── build_macos.sh              # arm64 macOS Build (-strict-concurrency=complete, dSYM, RIFE)
│   ├── run_tests.sh                # Swift Testing + Python unittest + Clean-PATH App Self-Tests
│   ├── release_macos.sh            # Inside-Out Codesign, Notarization & DMG + SHA-256 Builder
│   ├── build_ai_runtime.sh         # Verpackt portables AI-Runtime-Archiv + SHA-256
│   ├── make_icon.swift             # Programmatischer AppIcon & XCAssets Generator
│   └── setup_ai_env.sh             # Reproduzierbares lokales AI-Env Setup
├── prototypes/                     # Frühere Design-/Algorithmus-Labs
└── docs/
    ├── ARCHITECTURE.md
    ├── reviews/                    # Multi-Agent Reviews (Runde 1, 2 & 3) + Synthese
    └── archive/
```

---

## Kern-Pipelines

### 1. Shared Core Image Engine (`Packages/LivePhotoCore/.../FilterEngine.swift`)
- Läuft identisch auf macOS und iOS/iPadOS im `extendedLinearSRGB`-Arbeitsfarbraum mit `sRGB`-Ausgabe:
  1. Video-Track-Orientierung (`orientVideoImage(_:preferredTransform:)`) & Origin-Normalisierung
  2. Geometrie (`CropTransform`: Seitenverhältnis, freier Beschnitt, Zoom, Pan, Drehung, 90°-Schritte, Spiegelung, `CIPerspectiveTransform` + randloses `stretchFill`)
  3. Belichtung, Kontrast, Sättigung, Highlights/Shadows, exakter Black-Point via `CIColorMatrix`, Vibrance, Temperature/Tint, S/W- & Silber-Finish, Sharpen, Vignette
  4. Aspect-Fit `scale(_:to:)` mit schwarzem Letterbox-Padding statt Verzerrung.

### 2. Frame-Sequenz-Timeline & Pro-Bild-Dauer (`Models.swift` & `MediaViewModel+FrameSequence.swift`)
- Jedes Bild in `.frames` besitzt `holdFrames: Int?` (`1...240` Frames) und eine live berechnete Sekundendauer darunter.
- `EditState.sequenceTimeline(frameCount:)` liefert kumulative `SequenceFrameSpan`-Einträge (überspringt gelöschte Frames).
- `PlaybackProgressState` trennt hochfrequente Playhead-/Hover-Ticks von den 5 Inspector-Tabs; `UndoSnapshot(editState, frameURLs)` macht auch Umordnungen (`moveFrame`) und `+ Bild hinzufügen` per `⌘Z` rückgängig.

### 3. Apple Live Photo Export (`LivePhotoExporter.swift` & `iOSLivePhotoExporter.swift`)
- Scannt echte Video-PTS (`scanVideoFrameTimeline`), liest direkt per `AVAssetReaderTrackOutput`, entfernt gelöschte Bereiche aus `AVMutableComposition`-Audio und berechnet Fades/Cuts exakt auf der kompaktierten Audiodauer.
- Exportiert `.pvt`, atomar per `FileManager.replaceItemAt` als `.HEIC + .MOV` Paar oder via `PHAssetCreationRequest` in Apple Fotos — komplett abbrechbar über `Task.isCancelled` / `withTaskCancellationHandler`.

### 4. Lokale KI-Bridge (`ai/scripts/` & `SubprocessRunner.swift`)
- **Video-AI (`ai_pipeline.py`):** VFR-Deduplizierung, Gradient-Domain PSF + `next_fast_len` RL-TV Deblurring (mit RAM/8K-Worker-Cap) sowie RIFE v4.26 Vulkan/Metal Interpolation (`compute_target_frame_count`).
- **Stem-Splitter (`stem_splitter.py`):** `htdemucs` auf MPS (`segment <= 7.5s`, `num_workers=1`) inkl. Hauptperson-/Nebenstimmen-Separation und `afftdn` Denoise.
- Beide Skripte starten Kindprozesse in eigenen Process Groups (`start_new_session=True`), bereinigen Work-Dirs & Kinder sauber bei `SIGTERM` und übergeben `SIGTERM` per `SIG_DFL` an macOS zurück.
