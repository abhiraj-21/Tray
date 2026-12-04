#!/bin/bash
#
# Builds Tray with SwiftPM, assembles a clickable Tray.app bundle and packages Tray.dmg.
# No Xcode required — only the Xcode Command Line Tools (`xcode-select --install`).
#
# Usage:
#   ./build_app.sh                 # build Tray.app and Tray.dmg
#   ./build_app.sh --no-dmg        # build Tray.app only
#   VERSION=1.2.0 ./build_app.sh   # set the version shown in Finder / About
#   UNIVERSAL=1 ./build_app.sh     # build for Apple silicon + Intel (needs a full toolchain)
#
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Tray"
VERSION="${VERSION:-1.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
MAKE_DMG=1
[[ "${1:-}" == "--no-dmg" ]] && MAKE_DMG=0

APP_DIR="$APP_NAME.app"
DMG_PATH="$APP_NAME.dmg"

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# Pick an SDK that compiles without Xcode-only SwiftUI macro plugins (no-op when Xcode is installed).
# shellcheck disable=SC1091
. Scripts/use_compatible_sdk.sh

# --- 1. Compile ---------------------------------------------------------------------------------
BUILD_ARGS=(-c release)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

say "Compiling ($APP_NAME $VERSION, release)…"
swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
BINARY="$BIN_DIR/$APP_NAME"
[[ -x "$BINARY" ]] || { echo "error: built binary not found at $BINARY" >&2; exit 1; }

# --- 2. Assemble the .app bundle ------------------------------------------------------------------
say "Assembling ${APP_DIR}…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BINARY" "$APP_DIR/Contents/MacOS/$APP_NAME"

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" \
    Resources/Info.plist > "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

# App icon (optional: skipped quietly if icon generation fails).
ICONSET="$(mktemp -d)/AppIcon.iconset"
if swift Scripts/make_icon.swift "$ICONSET" >/dev/null 2>&1 && iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns" 2>/dev/null; then
    say "Generated app icon."
else
    echo "note: could not generate an app icon; continuing without one." >&2
fi

# --- 3. Ad-hoc sign -------------------------------------------------------------------------------
# Ad-hoc signing (no Developer ID) gives the bundle a stable identity so macOS privacy permissions stick.
say "Signing (ad-hoc)…"
codesign --force --deep --sign - --timestamp=none "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR" && echo "    signature OK"

# --- 4. Package the DMG ---------------------------------------------------------------------------
if [[ "$MAKE_DMG" == "1" ]]; then
    say "Creating ${DMG_PATH}…"
    STAGING="$(mktemp -d)/$APP_NAME"
    mkdir -p "$STAGING"
    cp -R "$APP_DIR" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    rm -f "$DMG_PATH"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO -fs HFS+ "$DMG_PATH" >/dev/null
    rm -rf "$(dirname "$STAGING")"
    echo "    $(du -h "$DMG_PATH" | cut -f1)  $DMG_PATH"
fi

say "Done."
echo "    App: $PWD/$APP_DIR   (open it with:  open $APP_DIR)"
[[ "$MAKE_DMG" == "1" ]] && echo "    DMG: $PWD/$DMG_PATH"
exit 0
