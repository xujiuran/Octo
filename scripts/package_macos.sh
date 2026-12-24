#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

OUT_DMG="${1:-$HOME/Downloads/VPS-Pilot-macOS.dmg}"
STAGE="/tmp/vps_pilot_dmg_stage"

echo "==> Running unit tests..."
dart test test/core_logic_test.dart

echo "==> Building macOS Release app..."
flutter build macos --release

echo "==> Packaging DMG -> $OUT_DMG"
rm -rf "$STAGE" "$OUT_DMG"
mkdir -p "$STAGE"
cp -R build/macos/Build/Products/Release/vps_pilot.app "$STAGE/VPS Pilot.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "VPS Pilot" -srcfolder "$STAGE" -ov -format UDZO "$OUT_DMG"
rm -rf "$STAGE"

# Clean temporary .app bundles so macOS Spotlight doesn't show duplicate entries.
rm -rf build/macos/Build/Products/Debug/vps_pilot.app build/macos/Build/Products/Release/vps_pilot.app

echo "==> Done:"
ls -lh "$OUT_DMG"
