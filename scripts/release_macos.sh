#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LivePhoto Studio.app"
BUILD_APP="$ROOT/build/$APP_NAME"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/apps/macos/Resources/Info.plist")"
DMG_VERSIONED_NAME="LivePhotoStudio-${VERSION}-macOS-arm64.dmg"
DMG_LATEST_NAME="LivePhotoStudio-macOS-arm64.dmg"
DMG_PATH="$ROOT/build/$DMG_VERSIONED_NAME"
DMG_LATEST_PATH="$ROOT/build/$DMG_LATEST_NAME"
ENTITLEMENTS="$ROOT/apps/macos/Resources/LivePhotoStudio.entitlements"
PY_ENTITLEMENTS="$ROOT/apps/macos/Resources/PythonRuntime.entitlements"

STAGING=""
cleanup() {
  if [ -n "$STAGING" ] && [ -d "$STAGING" ]; then
    rm -rf "$STAGING"
  fi
}
trap cleanup EXIT

DRY_RUN=0
if [ "${1:-}" = "--dry-run" ]; then
  DRY_RUN=1
fi

echo "=== 1. Building & Running Test Suite ==="
COPY_TO_DESKTOP=0 bash "$ROOT/scripts/build_macos.sh"
bash "$ROOT/scripts/run_tests.sh"

echo "=== 2. Preparing Release Signing ==="
if [ "$DRY_RUN" = "1" ]; then
  echo "[Dry-Run] Using ad-hoc signing + strict Hardened Runtime entitlements check (no Apple Developer ID cert required)."
  if [ -d "$BUILD_APP/Contents/Resources/ai_venv" ] && [ -f "$PY_ENTITLEMENTS" ]; then
    find "$BUILD_APP/Contents/Resources/ai_venv" -type f \( -name "*.dylib" -o -name "*.so" -o -name "python*" \) -print0 | \
      xargs -0 -I{} codesign --force --entitlements "$PY_ENTITLEMENTS" --sign - "{}" 2>/dev/null || true
  fi
  if [ -f "$BUILD_APP/Contents/Resources/rife/rife-ncnn-vulkan" ]; then
    codesign --force --sign - "$BUILD_APP/Contents/Resources/rife/rife-ncnn-vulkan"
  fi
  codesign --force --entitlements "$ENTITLEMENTS" --sign - "$BUILD_APP"
else
  SIGN_ID="${DEVELOPER_ID_APP:?Set DEVELOPER_ID_APP (e.g. 'Developer ID Application: Name (TEAMID)')}"
  NOTARY_PROFILE="${NOTARY_KEYCHAIN_PROFILE:?Set NOTARY_KEYCHAIN_PROFILE for xcrun notarytool}"

  echo "Signing nested Mach-O binaries inside-out..."
  if [ -d "$BUILD_APP/Contents/Resources/ai_venv" ] && [ -f "$PY_ENTITLEMENTS" ]; then
    find "$BUILD_APP/Contents/Resources/ai_venv" -type f \( -name "*.dylib" -o -name "*.so" -o -name "python*" \) -print0 | \
      xargs -0 -I{} codesign --force --options runtime --timestamp --entitlements "$PY_ENTITLEMENTS" --sign "$SIGN_ID" "{}"
  fi
  find "$BUILD_APP/Contents/Resources/rife" -type f \( -name "*.dylib" -o -name "rife-ncnn-vulkan" \) -print0 2>/dev/null | \
    xargs -0 -I{} codesign --force --options runtime --timestamp --sign "$SIGN_ID" "{}" || true

  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_ID" "$BUILD_APP"
fi

echo "=== 3. Verifying Signature ==="
codesign --verify --deep --strict --verbose=2 "$BUILD_APP"

echo "=== 4. Building DMG Installer ==="
STAGING="$(mktemp -d /tmp/lps_dmg_XXXXXX)"
cp -R "$BUILD_APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG_PATH" "$DMG_PATH.sha256" "$DMG_LATEST_PATH" "$DMG_LATEST_PATH.sha256"
hdiutil create -volname "LivePhoto Studio" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"

if [ "$DRY_RUN" = "0" ]; then
  SIGN_ID="${DEVELOPER_ID_APP}"
  NOTARY_PROFILE="${NOTARY_KEYCHAIN_PROFILE}"
  echo "=== 5. Signing, Notarizing & Stapling DMG ==="
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG_PATH"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  spctl -a -vvv -t open --context context:primary-signature "$DMG_PATH"
else
  echo "[Dry-Run] Created ad-hoc signed DMG: $DMG_PATH"
fi

echo "=== 6. Generating Portable SHA-256 Checksums ==="
cp "$DMG_PATH" "$DMG_LATEST_PATH"
(
  cd "$ROOT/build"
  shasum -a 256 "$DMG_VERSIONED_NAME" > "${DMG_VERSIONED_NAME}.sha256"
  shasum -a 256 "$DMG_LATEST_NAME" > "${DMG_LATEST_NAME}.sha256"
  shasum -a 256 -c "${DMG_VERSIONED_NAME}.sha256"
  shasum -a 256 -c "${DMG_LATEST_NAME}.sha256"
)

echo "Release artifacts ready:"
echo "  - $DMG_PATH"
echo "  - $DMG_LATEST_PATH"
