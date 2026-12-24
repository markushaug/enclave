#!/bin/bash
# Build universal Enclave + enclavectl, assemble build/Enclave.app, and code-sign
# both binaries cleanly (with Hardened Runtime + secure timestamp when using Developer ID).
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Enclave"
APP_DIR="$ROOT/build/$APP_NAME.app"
INSTALL_APP="${INSTALL_TO_APPLICATIONS:-0}"

echo "==> swift build ($CONFIG, universal arm64 + x86_64)"
swift build -c "$CONFIG" --arch arm64 --arch x86_64 --package-path "$ROOT"

BIN_PATH="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --package-path "$ROOT" --show-bin-path)"

# Ensure AppIcon.icns and enclave-logo.png exist
ICNS_PATH="$ROOT/Resources/AppIcon.icns"
LOGO_PATH="$ROOT/Resources/enclave-logo.png"
if [ ! -f "$ICNS_PATH" ] || [ ! -f "$LOGO_PATH" ]; then
  echo "==> generating AppIcon.icns and enclave-logo.png"
  swift "$ROOT/scripts/generate-icon.swift"
fi

echo "==> assembling $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BIN_PATH/Enclave" "$APP_DIR/Contents/MacOS/Enclave"
cp "$BIN_PATH/enclavectl" "$APP_DIR/Contents/MacOS/enclavectl"
cp "$ROOT/Resources/Enclave-Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ICNS_PATH" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$LOGO_PATH" "$APP_DIR/Contents/Resources/enclave-logo.png"

# Pick the best available code-signing identity from Keychain.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -m1 'Developer ID Application:' \
    | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -m1 'Apple Development:' \
    | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="-"
fi

echo "==> code signing with: $SIGN_IDENTITY"
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - "$APP_DIR/Contents/MacOS/enclavectl"
  codesign --force --sign - \
    --identifier "com.mhds.enclave.app" \
    "$APP_DIR"
elif [[ "$SIGN_IDENTITY" == Developer\ ID\ Application:* ]] || [ "${HARDENED_RUNTIME:-0}" = "1" ]; then
  # Sign nested auxiliary CLI binary FIRST with Hardened Runtime + secure timestamp (required by Apple notarytool)
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
    --identifier "com.mhds.enclave.cli" \
    "$APP_DIR/Contents/MacOS/enclavectl"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
    --identifier "com.mhds.enclave.app" \
    "$APP_DIR"
else
  codesign --force --sign "$SIGN_IDENTITY" --timestamp=none \
    --identifier "com.mhds.enclave.cli" \
    "$APP_DIR/Contents/MacOS/enclavectl"
  codesign --force --sign "$SIGN_IDENTITY" --timestamp=none \
    --identifier "com.mhds.enclave.app" \
    "$APP_DIR"
fi

if [ "$INSTALL_APP" = "1" ]; then
  echo "==> installing to /Applications/$APP_NAME.app"
  mkdir -p "/Applications/$APP_NAME.app"
  rm -rf "/Applications/$APP_NAME.app/Contents"
  ditto "$APP_DIR" "/Applications/$APP_NAME.app"
  touch "/Applications/$APP_NAME.app"
fi

echo "==> done: $APP_DIR"
