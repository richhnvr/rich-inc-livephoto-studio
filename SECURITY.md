# Security Policy

## Downloads verifizieren

Jedes offizielle Release von **LivePhoto Studio** wird transparent über GitHub Actions aus diesem öffentlichen Repository gebaut.

1. **SHA-256 Prüfsumme prüfen:**
   ```bash
   shasum -a 256 -c LivePhotoStudio-macOS-arm64.dmg.sha256
   ```
2. **GitHub Build-Provenance Attestation prüfen (optional, erfordert GitHub CLI):**
   ```bash
   gh attestation verify LivePhotoStudio-macOS-arm64.dmg --repo richhnvr/rich-inc-livephoto-studio
   ```
3. **macOS Code-Signatur & Gatekeeper prüfen:**
   ```bash
   codesign --verify --deep --strict "/Applications/LivePhoto Studio.app"
   spctl -a -vvv "/Applications/LivePhoto Studio.app"
   ```

## Integrierte Updates

Der integrierte Update-Mechanismus (`Nach Updates suchen…`) lädt Updates ausschließlich über HTTPS von vertrauenswürdigen GitHub-Hosts dieses Repositories und prüft vor der Installation **Fail-Closed**:
1. **Kryptografische Ed25519-Signatur (`release-manifest.json` + `release-manifest.json.sig`):** Prüft das offline signierte Release-Manifest gegen die fest in der App verankerten öffentlichen Ed25519-Schlüssel (`2026-main` / `2026-backup`), bindet Tag, Dateiname, exakte Dateigröße & SHA-256 kryptografisch und blockiert unzulässige Versions-Downgrades.
2. **SHA-256-Prüfsumme & Bundle-Integrität:** Validiert `.sha256`, exakten App-Namen (`LivePhoto Studio.app`), `CFBundleIdentifier` sowie `codesign --verify --deep --strict` im privaten `0700`-Staging-Ordner und ersetzt das App-Bundle atomar mit Rollback-Schutz.

*(Hinweis zur Migration: Bereits installierte `v2.4.0`-Versionen prüfen noch über SHA-256; ab dem nächsten Release werden sowohl `.sha256` als auch das Ed25519-signierte Manifest ausgeliefert, sodass bestehende Installationen nahtlos auf die signierte Verifikation migrieren.)*

## Sicherheitslücken melden

Bitte melde mögliche Sicherheitsprobleme verantwortungsvoll und nicht öffentlich in Issues:
- **E-Mail:** richardwessels09@icloud.com
- **GitHub Security Advisories:** Über den Tab *Security → Report a vulnerability* im Repository.
