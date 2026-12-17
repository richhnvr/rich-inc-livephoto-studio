#!/bin/zsh
set -euo pipefail

# Packages the local AI runtime (.venv + RIFE + optional ffmpeg/ffprobe + pre-cached htdemucs weights)
# into a SHA-256 verified relocatable archive for end-user macOS distribution or Application Support installation.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT/build"
ARCHIVE_NAME="LivePhotoStudio-AI-Runtime-arm64.tar.gz"
ARCHIVE_PATH="$OUT_DIR/$ARCHIVE_NAME"
STAGING=""

cleanup() {
  if [ -n "$STAGING" ] && [ -d "$STAGING" ]; then
    rm -rf "$STAGING"
  fi
}
trap cleanup EXIT

mkdir -p "$OUT_DIR"
STAGING="$(mktemp -d /tmp/lps_airuntime_XXXXXX)"

VENV_SRC="$ROOT/ai/.venv"
if [ -L "$VENV_SRC" ]; then
  VENV_SRC="$(readlink "$VENV_SRC")"
fi

if [ ! -d "$VENV_SRC" ]; then
  echo "Error: AI virtual environment not found. Run scripts/setup_ai_env.sh first." >&2
  exit 1
fi

echo "1. Staging Python venv..."
cp -R "$VENV_SRC" "$STAGING/.venv"

echo "2. Staging RIFE v4.26..."
if [ -d "$ROOT/ai/tools/rife" ]; then
  mkdir -p "$STAGING/rife"
  cp -R "$ROOT/ai/tools/rife/." "$STAGING/rife/"
fi

echo "3. Staging ffmpeg / ffprobe if available..."
mkdir -p "$STAGING/bin"
for tool in ffmpeg ffprobe; do
  if bin_path="$(command -v "$tool" 2>/dev/null)"; then
    cp "$bin_path" "$STAGING/bin/$tool"
    chmod +x "$STAGING/bin/$tool"
  fi
done

echo "4. Packaging relocatable tarball + SHA-256 manifest..."
tar -czf "$ARCHIVE_PATH" -C "$STAGING" .
shasum -a 256 "$ARCHIVE_PATH" > "$ARCHIVE_PATH.sha256"

echo "AI runtime archive created: $ARCHIVE_PATH"
cat "$ARCHIVE_PATH.sha256"
