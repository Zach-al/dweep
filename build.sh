#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUST_DIR="$ROOT_DIR/rust_core"
BUILD_DIR="$ROOT_DIR/build"
INSTALL_APP_DIR="$HOME/Applications/Dweep.app"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
APP_DIR="$STAGE_DIR/Dweep.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

CREATE_DMG=false
for arg in "$@"; do
  if [[ "$arg" == "--dmg" ]]; then
    CREATE_DMG=true
  fi
done

echo "[1/5] Running Rust unit tests..."
(cd "$RUST_DIR" && cargo test)

echo "[2/5] Building Rust release staticlib (libdweep_core.a)..."
(cd "$RUST_DIR" && cargo build --release)

echo "[3/5] Compiling Swift native macOS app & linking Rust core..."
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$BUILD_DIR" "$HOME/Applications"
if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

xcrun swiftc \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macosx14.0 \
  -O \
  -swift-version 5 \
  -import-objc-header "$ROOT_DIR/swift_app/DweepBridging.h" \
  "$ROOT_DIR/swift_app/Sources/"*.swift \
  "$RUST_DIR/target/release/libdweep_core.a" \
  -framework AppKit \
  -framework SwiftUI \
  -framework NaturalLanguage \
  -framework CoreImage \
  -framework PDFKit \
  -framework IOKit \
  -framework Carbon \
  -framework CoreAudio \
  -framework AudioToolbox \
  -framework ServiceManagement \
  -framework EventKit \
  -o "$MACOS_DIR/Dweep"

echo "[4/5] Generating AppIcon.icns & bundling Info.plist..."
xcrun swift -sdk "$SDK_PATH" "$ROOT_DIR/swift_app/Tools/make_icon.swift" "$RESOURCES_DIR/AppIcon.icns"
cp "$ROOT_DIR/swift_app/Info.plist" "$CONTENTS_DIR/Info.plist"
find "$APP_DIR" -name '._*' -delete
xattr -cr "$APP_DIR"

echo "[5/5] Ad-hoc code signing & installing to ~/Applications/Dweep.app..."
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

rm -rf "$INSTALL_APP_DIR"
ditto --noextattr --norsrc "$APP_DIR" "$INSTALL_APP_DIR"
codesign --verify --deep --strict "$INSTALL_APP_DIR"

cp "$MACOS_DIR/Dweep" "$BUILD_DIR/dweep-bin"

if [[ "$CREATE_DMG" == "true" ]]; then
  DMG_STAGE="$STAGE_DIR/dmg_root"
  mkdir -p "$DMG_STAGE"
  ditto --noextattr --norsrc "$APP_DIR" "$DMG_STAGE/Dweep.app"
  ln -s /Applications "$DMG_STAGE/Applications"
  DMG_OUT="$BUILD_DIR/Dweep-macOS-arm64.dmg"
  hdiutil create -volname "Dweep" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT" >/dev/null
  echo "DMG: $DMG_OUT"
fi

echo "DONE: $INSTALL_APP_DIR"
