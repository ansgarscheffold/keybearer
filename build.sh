#!/bin/bash
# Builds Keybearer.app without Xcode (Command Line Tools + SwiftPM).
#   ./build.sh            → build/Keybearer.app
#   ./build.sh install    → additionally copies it to /Applications
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="${TMPDIR:-/tmp}/keybearer-build"
APP="$ROOT/build/Keybearer.app"

# SwiftPM breaks on ':' in paths (this folder has one) → build through a colon-free symlink.
mkdir -p "$WORK"
ln -sfn "$ROOT" "$WORK/src"

# The macOS 27 SDK's SwiftUI macros need full Xcode; prefer the 26.x SDK if present.
SDK26="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | tail -n1 || true)"
[ -n "$SDK26" ] && export SDKROOT="$SDK26"

echo "▸ Kompiliere (release)…"
(cd "$WORK/src" && swift build -c release --scratch-path "$WORK/.build" 2>&1 | grep -E "error|warning: |Compiling|Build complete" || true)
BIN="$WORK/.build/release/Keybearer"
[ -x "$BIN" ] || { echo "Build fehlgeschlagen"; exit 1; }

if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
  echo "▸ Erzeuge Icon…"
  swift "$ROOT/Scripts/make_icon.swift" "$WORK/AppIcon.iconset" >/dev/null
  iconutil -c icns "$WORK/AppIcon.iconset" -o "$ROOT/Resources/AppIcon.icns"
fi

echo "▸ Baue App-Bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Keybearer"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT/Resources/ServiceIcons" "$APP/Contents/Resources/ServiceIcons"
[ -d "$ROOT/Resources/ServiceLogos" ] && cp -R "$ROOT/Resources/ServiceLogos" "$APP/Contents/Resources/ServiceLogos"
[ -d "$ROOT/Resources/ServiceFavicons" ] && cp -R "$ROOT/Resources/ServiceFavicons" "$APP/Contents/Resources/ServiceFavicons"
codesign --force --sign - --identifier app.keybearer.Keybearer "$APP" >/dev/null 2>&1

echo "✓ $APP"
if [ "${1:-}" = "install" ]; then
  rm -rf /Applications/Keybearer.app
  cp -R "$APP" /Applications/
  echo "✓ installiert in /Applications/Keybearer.app"
fi
