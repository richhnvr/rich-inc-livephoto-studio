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

Der integrierte Update-Mechanismus (`Nach Updates suchen…`) lädt Updates ausschließlich von GitHub Releases dieses Repositories, prüft vor der Installation die **SHA-256-Prüfsumme**, validiert `CFBundleIdentifier` sowie die macOS-Code-Signatur (`codesign --verify --deep --strict`) und ersetzt das App-Bundle atomar mit Rollback-Schutz.

## Sicherheitslücken melden

Bitte melde mögliche Sicherheitsprobleme verantwortungsvoll und nicht öffentlich in Issues:
- **E-Mail:** richardwessels09@icloud.com
- **GitHub Security Advisories:** Über den Tab *Security → Report a vulnerability* im Repository.
