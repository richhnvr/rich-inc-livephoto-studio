# LivePhoto Studio — Rich inc.

Nativer macOS-Studio-Editor (plus universelle iPhone/iPadOS Companion-Targets auf Basis von `Packages/LivePhotoCore`) zum Erstellen, Bearbeiten, Optimieren und Exportieren von **Apple Live Photos** (`.pvt`, `.HEIC + .MOV` oder direkter Import in Apple Fotos) — mit **100 % lokaler KI** für Frame-Interpolation, OIS-Deblurring und Audio-Stem-Separation sowie integriertem, SHA-256-verifiziertem Software-Updater.

[![License: MIT](https://img.shields.io/badge/License-MIT-black.svg)](LICENSE)

---

## Highlights & Features

- **Video → Live Photo & Einzelbilder → Live Photo:**
  - Drag & Drop, Dateiauswahl, Finder *„Öffnen mit“* / Dock-Drop oder Einfügen per `⌘⇧V`
  - **Pro-Bild Frame-Dauer (Sequenz-Modus):** Für jedes Bild einzeln (oder als Multi-Select-Gruppe) festlegen, wie viele Frames es angezeigt wird (`1...240` Frames), inklusive Sekundenanzeige, Umordnung (`↑`/`↓`) und inline `Sequenz-Framerate`.
- **Non-Destruktives Studio-Editing (`-strict-concurrency=complete`):**
  - 40-Schritte Undo/Redo (`⌘Z`/`⇧⌘Z`), Vorher/Nachher (`\`), 45Hz isolierte Timeline-Vorschau, LRU-Frame-Caching
  - Geometrie: Seitenverhältnisse, freier Beschnitt, Drehen, Spiegeln und 2D-Perspektive (*Blickwinkel*)
  - Per-Frame-Bearbeitung + nicht-destruktives Löschen/Wiederherstellen inkl. synchronisierter Audio-Kompaktierung
- **Audio & Stereo-Waveform:**
  - Trimmen, Ein-/Ausblenden mit 4 Kurventypen (*Linear*, *Ruhig*, *Dramatisch*, *Weich*), Lautstärke-Boost
- **100 % Lokale KI (macOS):**
  - **RIFE v4.26 (Metal/MoltenVK):** VFR-Deduplizierung & Interpolation bis 240 fps (RAM-skalierte Profile)
  - **OIS-Deblur:** Gradient-Domain PSF-Schätzung & RL-TV Entfaltung unscharfer Einzelframes
  - **Audio Stem-Splitter (`htdemucs`):** Trennung von Hauptperson, Nebenstimmen/Raum und Hintergrund + Rauschreduzierung
- **Integrierter Update-Mechanismus:**
  - Direkt über die Menüleiste (*LivePhoto Studio → Nach Updates suchen…*), den Update-Button in der Toolbar oder in den *Einstellungen*.
  - Prüft GitHub Releases, verifiziert **SHA-256** und **Code-Signatur**, ersetzt die App atomar (mit Rollback-Schutz) und startet automatisch neu.

---

## Download & Vertrauensprüfung (macOS 14+, Apple Silicon)

Lade die aktuelle `.dmg` direkt aus den [GitHub Releases](https://github.com/richhnvr/rich-inc-livephoto-studio/releases/latest) herunter:

```bash
# Optional: SHA-256-Prüfsumme verifizieren
shasum -a 256 -c LivePhotoStudio-macOS-arm64.dmg.sha256

# Optional: GitHub Build-Provenance Attestation verifizieren
gh attestation verify LivePhotoStudio-macOS-arm64.dmg --repo richhnvr/rich-inc-livephoto-studio
```

---

## Selbst bauen & testen (macOS)

```bash
# App bauen (SwiftPM LivePhotoCore + macOS App mit StrictConcurrency)
bash scripts/build_macos.sh

# Komplette Test-Suite (Swift Testing + Python KI-Tests + Clean-PATH App Self-Tests)
bash scripts/run_tests.sh

# Release-DMG + SHA-256 lokal testen (Ad-hoc Dry-Run; für Apple Notarisierung ohne --dry-run)
bash scripts/release_macos.sh --dry-run
```

### Apple Developer ID Signierung & Notarisierung (Trusted Release)
In GitHub Actions (`.github/workflows/release.yml`) genügt das Hinterlegen dieser Repository-Secrets für vollautomatisch signierte & notarisierte Releases bei jedem `v*`-Tag:
- `DEVELOPER_ID_CERTIFICATE_P12` (Base64-codierte `.p12`)
- `DEVELOPER_ID_CERTIFICATE_PASSWORD`
- `DEVELOPER_ID_APP` (z. B. `Developer ID Application: Richard Wessels (TEAMID)`)
- `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_SPECIFIC_PASSWORD`

### Mobile Companion (Xcode)
```bash
brew install xcodegen
xcodegen generate
open LivePhotoStudio.xcodeproj
```
Target **`LivePhotoStudio_Mobile`** (Universal iPhone 9:16 + iPadOS 4:3 mit `LivePhotoCore`) wählen.

---

## Lizenz & Drittanbieter

Dieses Projekt steht unter der **MIT-Lizenz** — siehe [LICENSE](LICENSE).  
Alle eingebundenen Open-Source-KI-Komponenten (`rife-ncnn-vulkan`, `Practical-RIFE`, `ncnn`, `Demucs`, `PyTorch`, `NumPy`, `SciPy`, `Pillow`) sind MIT-/BSD-/HPND-kompatibel und vollständig in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) aufgeführt. Hinweise zur Sicherheit finden sich in [SECURITY.md](SECURITY.md).
