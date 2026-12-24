#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

OUT_DMG="${1:-$HOME/Downloads/VPS-Pilot-macOS.dmg}"
STAGE="/tmp/vps_pilot_dmg_stage"
RW_DMG="/tmp/vps_pilot_rw.dmg"
VOL_NAME="VPS Pilot"

echo "==> Running unit tests..."
dart test test/core_logic_test.dart

echo "==> Building macOS Release app..."
flutter build macos --release

echo "==> Packaging DMG -> $OUT_DMG"
rm -rf "$STAGE" "$OUT_DMG" "$RW_DMG"
mkdir -p "$STAGE"
cp -R build/macos/Build/Products/Release/vps_pilot.app "$STAGE/VPS Pilot.app"
ln -s /Applications "$STAGE/Applications"

# Create a temporary read-write DMG so Finder window geometry & icon positions can be styled.
hdiutil create -volname "$VOL_NAME" -srcfolder "$STAGE" -ov -format UDRW "$RW_DMG" >/dev/null
MOUNT_DIR=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" | awk '/\/Volumes\//{for(i=3;i<=NF;i++) printf "%s%s", $i, (i<NF?" ":""); print ""}' | head -n 1)

if [ -n "${MOUNT_DIR:-}" ]; then
  osascript <<EOF || true
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {260, 180, 780, 500}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set position of item "VPS Pilot.app" of container window to {145, 145}
    set position of item "Applications" of container window to {375, 145}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
  sync
  hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
fi

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$OUT_DMG" >/dev/null
rm -rf "$STAGE" "$RW_DMG"

# Clean temporary .app bundles so macOS Spotlight doesn't show duplicate entries.
rm -rf build/macos/Build/Products/Debug/vps_pilot.app build/macos/Build/Products/Release/vps_pilot.app

echo "==> Done:"
ls -lh "$OUT_DMG"
