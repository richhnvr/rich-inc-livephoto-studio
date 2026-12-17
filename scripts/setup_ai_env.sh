#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENV_DIR="$ROOT/ai/.venv"

echo "Setting up local Python AI environment in $VENV_DIR..."
if [ -L "$VENV_DIR" ] && [ ! -e "$VENV_DIR" ]; then
  rm -f "$VENV_DIR"
fi

if [ ! -d "$VENV_DIR" ]; then
  python3 -m venv "$VENV_DIR"
fi

"$VENV_DIR/bin/python" -m pip install --upgrade pip
"$VENV_DIR/bin/pip" install -r "$ROOT/ai/requirements.txt"

echo "Verifying AI scripts..."
"$VENV_DIR/bin/python" "$ROOT/ai/scripts/ai_pipeline.py" --check || true
"$VENV_DIR/bin/python" "$ROOT/ai/scripts/stem_splitter.py" --check || true
