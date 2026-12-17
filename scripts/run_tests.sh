#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP_DIR=""
cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

echo "=== 1. Running Swift Testing (LivePhotoCoreTests) ==="
PLUGIN_FLAG=()
if [ -d "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing" ]; then
  PLUGIN_FLAG=(-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing)
fi
swift test --enable-swift-testing --disable-xctest "${PLUGIN_FLAG[@]}"

echo "=== 2. Running Python AI Pipeline Tests ==="
PY_BIN="$ROOT/ai/.venv/bin/python"
if [ ! -x "$PY_BIN" ]; then
  PY_BIN="$(command -v python3)"
fi
"$PY_BIN" -m unittest discover -s "$ROOT/ai/tests" -v

APP_BIN="$ROOT/build/LivePhoto Studio.app/Contents/MacOS/LivePhotoStudio"
if [ -x "$APP_BIN" ]; then
  if { [ -x "$ROOT/build/LivePhoto Studio.app/Contents/Resources/rife/rife-ncnn-vulkan" ] || [ -x "$ROOT/ai/tools/rife/rife-ncnn-vulkan" ]; } && command -v ffmpeg >/dev/null 2>&1; then
    echo "=== 3. Running Clean-PATH App AI Self-Check ==="
    env -i HOME="$HOME" PATH="/usr/bin:/bin:/usr/sbin:/sbin" LIVEPHOTO_STUDIO_ROOT="$ROOT" "$APP_BIN" --self-test-ai-check
  else
    echo "=== 3. Skipping Clean-PATH App AI Self-Check (optional ffmpeg/rife runtime not present) ==="
  fi

  echo "=== 4. Running Frames Live Photo Export Self-Test ==="
  TMP_DIR="$(mktemp -d /tmp/lps_test_XXXXXX)"
  mkdir -p "$TMP_DIR/frames"
  "$PY_BIN" -c "
from PIL import Image
Image.new('RGB', (320, 480), (220, 90, 40)).save('$TMP_DIR/frames/01.png')
Image.new('RGB', (480, 320), (40, 140, 220)).save('$TMP_DIR/frames/02.png')
"
  "$APP_BIN" --self-test-frames "$TMP_DIR/frames" "$TMP_DIR/out.pvt"
fi

echo "=== ALL TESTS PASSED ==="
