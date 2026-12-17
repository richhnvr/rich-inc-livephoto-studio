#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LivePhoto Studio.app"
BUILD_DIR="$ROOT/build"
BUILD_APP="$BUILD_DIR/$APP_NAME"
MOD_DIR="$BUILD_DIR/obj"
DESKTOP_APP="$HOME/Desktop/$APP_NAME"
ICONSET_DIR="$ROOT/apps/macos/Resources/AppIcon.iconset"
XCASSET_DIR="$ROOT/apps/shared/Assets/AppIcon.xcassets/AppIcon.appiconset"
ICNS_PATH="$ROOT/apps/macos/Resources/AppIcon.icns"

echo "1. Generating AppIcon.icns and AppIcon.xcassets slots..."
cd "$ROOT"
swift "$ROOT/scripts/make_icon.swift" "$ICONSET_DIR" "$XCASSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"
rm -rf "$ICONSET_DIR"

echo "2. Creating .app bundle skeleton..."
rm -rf "$BUILD_APP" "$BUILD_APP.dSYM" "$MOD_DIR"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources/rife" "$MOD_DIR"

echo "3. Compiling LivePhotoCore module (arm64 macOS, StrictConcurrency)..."
CORE_SOURCES=(
  "$ROOT"/Packages/LivePhotoCore/Sources/LivePhotoCore/*.swift
)
swiftc \
  -swift-version 5 \
  -strict-concurrency=complete \
  -O -g \
  -target arm64-apple-macosx14.0 \
  -module-name LivePhotoCore \
  -emit-module -emit-module-path "$MOD_DIR/LivePhotoCore.swiftmodule" \
  -emit-library -static \
  -parse-as-library \
  "${CORE_SOURCES[@]}" \
  -o "$MOD_DIR/libLivePhotoCore.a"

echo "4. Compiling macOS app sources (StrictConcurrency)..."
SWIFT_SOURCES=(
  "$ROOT"/apps/macos/Sources/Models/*.swift
  "$ROOT"/apps/macos/Sources/Services/*.swift
  "$ROOT"/apps/macos/Sources/Engine/*.swift
  "$ROOT"/apps/macos/Sources/ViewModels/*.swift
  "$ROOT"/apps/macos/Sources/Views/*.swift
  "$ROOT"/apps/macos/Sources/App/*.swift
)

swiftc \
  -swift-version 5 \
  -strict-concurrency=complete \
  -O -g \
  -target arm64-apple-macosx14.0 \
  -I "$MOD_DIR" \
  -L "$MOD_DIR" \
  -lLivePhotoCore \
  "${SWIFT_SOURCES[@]}" \
  -o "$BUILD_APP/Contents/MacOS/LivePhotoStudio"

echo "5. Generating dSYM bundle..."
dsymutil "$BUILD_APP/Contents/MacOS/LivePhotoStudio" -o "$BUILD_APP.dSYM"

echo "6. Copying Info.plist, PrivacyInfo & Resources (including RIFE)..."
cp "$ROOT/apps/macos/Resources/Info.plist" "$BUILD_APP/Contents/Info.plist"
cp "$ICNS_PATH" "$BUILD_APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/apps/shared/Resources/PrivacyInfo.xcprivacy" "$BUILD_APP/Contents/Resources/PrivacyInfo.xcprivacy"
cp "$ROOT/ai/scripts/ai_pipeline.py" "$BUILD_APP/Contents/Resources/ai_pipeline.py"
cp "$ROOT/ai/scripts/stem_splitter.py" "$BUILD_APP/Contents/Resources/stem_splitter.py"
chmod +x "$BUILD_APP/Contents/Resources/ai_pipeline.py" "$BUILD_APP/Contents/Resources/stem_splitter.py"

if [ -d "$ROOT/ai/tools/rife" ]; then
  cp -R "$ROOT/ai/tools/rife/." "$BUILD_APP/Contents/Resources/rife/"
  chmod +x "$BUILD_APP/Contents/Resources/rife/rife-ncnn-vulkan" 2>/dev/null || true
fi

echo "7. Signing bundle inside-out (ad-hoc dev build)..."
if [ -f "$BUILD_APP/Contents/Resources/rife/rife-ncnn-vulkan" ]; then
  codesign --force --sign - "$BUILD_APP/Contents/Resources/rife/rife-ncnn-vulkan"
fi
codesign --force --sign - "$BUILD_APP"

if [ "${COPY_TO_DESKTOP:-1}" = "1" ] && [ -d "$HOME/Desktop" ]; then
  rm -rf "$DESKTOP_APP"
  cp -R "$BUILD_APP" "$DESKTOP_APP"
  echo "Installed to Desktop: $DESKTOP_APP"
fi

echo "Done: $BUILD_APP"
