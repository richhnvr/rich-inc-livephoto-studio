# 4K 60fps & Apple Live Photo – Entwicklungs-Roadmap

Dieser Ordner dokumentiert die schrittweise Verbesserung des Videos von der unveränderten 24-fps-Originalaufnahme bis zur wissenschaftlich entschärften, KI-interpolierten 4K-60fps-Version und dem korrigierten Apple-Live-Photo-Paket.

---

## Übersicht der Versionen

| Stufe | Datei / Ordner | Auflösung & FPS | Wichtigste Änderungen |
| :--- | :--- | :--- | :--- |
| **v0 (Original)** | `~/Downloads/15-11-26-1-1794773285_4503379.MOV` | `2160×3840`, 24 fps (136 Frames, 10-Bit HEVC, BT.709, `5,67 s`) | Rohdatei mit doppelten/gehaltenen Frames (`24 fps`-Container aus variabler Kadenz), 30→24-fps-Sprüngen am Ende sowie OIS-Linsenverwacklern in einzelnen Frames. |
| **v1 (Vor Deblur)** | `v1_4k_60fps_vor_deblur/video_4k_60fps_ai.mp4` | `2160×3840`, 60 fps (`340` Frames, H.264 CRF 15, `26 MB`) | VFR-Bereinigung auf **113 echte Bewegungs-Frames** (7 exakte Duplikate + 16 gehaltene/zitternde Frames entfernt, `30→24`-Kadenz am Ende geglättet) + lokale KI-Interpolation mit **RIFE v4.26 (`-u`)** auf Apple M1 GPU. |
| **v2 (Final: Deblur + Live Photo Fix)** | `v2_4k_60fps_deblurred/` | `2160×3840`, 60 fps (`340` Frames, H.264 CRF 15, `28 MB` + HEVC `.pvt` `16 MB`) | Wissenschaftliche Frame-für-Frame-OIS-Analyse, physikalische 2D-PSF-Schätzung, lineare RL-TV-Entschärfung, erneute 4K-60fps-RIFE-Interpolation und natives `.pvt`-Live-Photo + `PHAssetCreationRequest`-Importer. |

---

## Was in **v2** technisch & wissenschaftlich verändert wurde

### 1. Frame-für-Frame-Analyse der OIS-Linsenunschärfe (`blur_analysis_report.json`)
Alle **113** echten 4K-Frames wurden in voller 1:1-Auflösung über **3 statische Hochkontrast-ROIs** (linkes Rack, rechtes Rack, obere Klimmzugstange/Wand) sowie **1 Motiv-ROI** anhand von Laplace-Varianz, horizontaler/vertikaler Gradientenenergie ($E_x, E_y$) und radialer Hochfrequenz-FFT-Leistung gegen eine lokale gleitende Schärfe-Referenz (85. Perzentil) bewertet:
- **43 Frames (`SHARP`)**: unverändert übernommen (keine Überschärfung).
- **17 Frames (`MILD`)**, **20 Frames (`MODERATE`)**, **33 Frames (`SEVERE`)**: insgesamt **70 betroffene Frames** mit teils stark gerichteter OIS-Bewegungsunschärfe (z. B. vertikal bei `f003–f015` und `f080–f088` mit bis zu `28,6 px` Unschärfe, diagonal bei `f036–f037`, horizontal bei `f059–f069` mit bis zu `25,1 px` Unschärfe).

### 2. Physikalische 2D-PSF-Schätzung & RL-TV-Dekonvolution
- **PSF-Schätzung:** Für jeden betroffenen Frame wurde (im linearen Licht $I^{2.2}$ und in der skaleninvarianten Gradienten-Domäne nach *Cho & Lee*) nach Subpixel-Phasenkorrelations-Ausrichtung zum nächsten scharfen Referenz-Frame eine nicht-negative, normierte $25\times 25$-Punktspreizfunktion (**2D-PSF**) per **FISTA** geschätzt (Modellgüte bis $R^2_{\text{grad}} = 0{,}84$). Wo keine nahe Referenz vorlag, wurde ein gerichtetes Gauß-Bewegungsmodell aus dem gemessenen $E_x/E_y$-Abfall genutzt.
- **Dekonvolution:** Rückrechnung der Luminanz im **linearen Licht** mittels **Total-Variation-regularisierter Richardson-Lucy-Dekonvolution (RL-TV, Dey et al.)** mit 28 px Spiegel-Padding (gegen Rand-Ringing), angepasster Iterationszahl nach Schweregrad (`7 / 11 / 15` Iterationen) sowie einem Glattflächen-Schutz gegen Rauschverstärkung.
- **Gemessene Schärfegewinne auf Schlüssel-Frames** (1:1 Rack-ROI Laplace-Varianz, dokumentiert in `before_after_deblur_comparison.jpg`):
  - `f005` (vertikal): `4,6 → 10,3` (**2,22×**)
  - `f036` (diagonal): `7,0 → 16,8` (**2,41×**)
  - `f059` (horizontal): `4,3 → 5,9` (**1,38×**)
  - `f065` (horizontal): `5,2 → 9,1` (**1,73×**)
  - `f080` (vertikal): `7,7 → 19,1` (**2,47×**)
  - `f124` (vertikal): `8,1 → 18,5` (**2,29×**)

### 3. Warum das Live Photo in v1 nicht erkannt wurde – und der Fix in v2
1. **Einzeldateien vs. Apple-Bundle:** Lose `.HEIC`- und `.MOV`-Dateien werden beim Ziehen oder AirDrop häufig als getrennte Dateien behandelt. In **v2** liegt ein offizielles **`LivePhoto_4K_60fps_v2.pvt`**-Paket (`com.apple.private.live-photo-bundle` mit `metadata.plist`) vor – Finder/macOS/AirDrop behandeln es als **eine einzige Live-Photo-Datei**.
2. **Reine Apple-CoreMedia-Struktur statt FFmpeg-Mux:** Das `.MOV` wurde in v2 komplett nativ über macOS **`AVAssetWriter`** (Hardware-HEVC `hvc1`, `2160×3840`, `60 fps`, `5,667 s`, `~15 MB`, BT.709, AAC-Tonspur) erzeugt – **ohne** `FFMP`/`Lavc`-Tags, mit `com.apple.quicktime.content.identifier`, `com.apple.quicktime.creationdate`, `com.apple.quicktime.live-photo.auto = 1` sowie der essenziellen **`cdsc` (`metadataReferent`) Track-Verknüpfung** für `com.apple.quicktime.still-image-time` (bei `3,00 s`).
3. **1-Klick-PhotoKit-Importer:** Zusätzlich liegt `Import_to_Apple_Photos.command` bei, das das Paar über Apples offizielles `PHAssetCreationRequest` (`.photo` + `.pairedVideo`) direkt als verifiziertes Live Photo in deine Mac-Fotos-Mediathek importiert.

---

## Nutzung für iPhone & TikTok-Slideshows (Bildershows)
1. **In Apple Fotos importieren:** Entweder `LivePhoto_4K_60fps_v2.pvt` per Doppelklick / Drag & Drop in **Apple Fotos** öffnen **oder** `Import_to_Apple_Photos.command` per Doppelklick ausführen (sofort mit **LIVE**-Badge in Fotos).
2. **Auf das iPhone übertragen:** Über **iCloud-Fotos** synchronisieren lassen oder **direkt aus der Fotos-App per AirDrop** ans iPhone senden *(nicht die losen Einzeldateien aus dem Finder per AirDrop schicken)*.
3. **In TikTok einfügen:** TikTok → `+` → **Hochladen** → **Mehrere auswählen** → das Live Photo (plus weitere Bilder) wählen → **Fotomodus** aktivieren.
