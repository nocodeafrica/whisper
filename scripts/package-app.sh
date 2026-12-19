#!/bin/bash
# Builds FlowVoice release, assembles FlowVoice.app, installs to /Applications.
# Usage: scripts/package-app.sh [--stage-only | --install-staged]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RELEASE="$ROOT/.build/fluid-swift/release"
STAGE="$ROOT/.build/FlowVoice.app"
APP="/Applications/FlowVoice.app"
VERSION="3.3.0"
MODE="${1:-build-and-install}"
case "$MODE" in
  --stage-only|--install-staged|build-and-install) ;;
  *) echo "Unknown mode: $MODE" >&2; exit 2 ;;
esac

cd "$ROOT"
build_stage() {
  echo "==> Building release"
  python3 scripts/prepare-fluid.py
  swift build --scratch-path .build/fluid-swift -c release -j 6

  echo "==> Rendering icon"
  ICON_PNG="$ROOT/.build/AppIcon-1024.png"
  swift "$ROOT/scripts/render-icon.swift" "$ICON_PNG"

  ICONSET="$ROOT/.build/AppIcon.iconset"
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z $d $d "$ICON_PNG" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$ROOT/.build/AppIcon.icns"

  echo "==> Assembling bundle"
  rm -rf "$STAGE"
  mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
  cp "$RELEASE/FlowVoice" "$STAGE/Contents/MacOS/FlowVoice"
  cp "$ROOT/.build/AppIcon.icns" "$STAGE/Contents/Resources/AppIcon.icns"
  cp -R "$RELEASE/FlowVoice_FlowVoice.bundle" "$STAGE/Contents/Resources/"
  printf 'APPL????' > "$STAGE/Contents/PkgInfo"

  cat > "$STAGE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>FlowVoice</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>com.flowvoice.app</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>FlowVoice</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>7</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.0</string>
	<key>LSUIElement</key>
	<false/>
	<key>NSMicrophoneUsageDescription</key>
	<string>FlowVoice needs microphone access to transcribe your speech using on-device AI.</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSSupportsAutomaticTermination</key>
	<false/>
	<key>NSSupportsSuddenTermination</key>
	<false/>
</dict>
</plist>
PLIST

  # Stable identity keeps the TCC Accessibility grant valid across rebuilds;
  # ad-hoc signing changes the code hash every build and silently revokes it.
  if security find-identity -v -p codesigning | grep -q '"FlowVoice Dev"'; then
    SIGN_ID="FlowVoice Dev"
  else
    SIGN_ID="-"
  fi
  echo "==> Signing (identity: $SIGN_ID)"
  codesign --force --deep --sign "$SIGN_ID" \
    --entitlements "$ROOT/Sources/FlowVoice/Resources/FlowVoice.entitlements" "$STAGE"
}

if [[ "$MODE" != "--install-staged" ]]; then
  build_stage
fi

codesign --verify --strict --deep "$STAGE"
plutil -lint "$STAGE/Contents/Info.plist"
# SwiftPM generates structured resource bundles on recent Apple toolchains.
BUNDLE="$STAGE/Contents/Resources/FlowVoice_FlowVoice.bundle"
if [[ -d "$BUNDLE/Contents/Resources" ]]; then BUNDLE="$BUNDLE/Contents/Resources"; fi
test -f "$BUNDLE/Geist.ttf"
python3 scripts/prepare-fluid.py --verify "$BUNDLE/FluidSpeechMini"
if [[ "$MODE" == "--stage-only" ]]; then
  echo "==> Verified $STAGE"
  exit 0
fi

echo "==> Installing to $APP"
TEMP="$(mktemp -d /Applications/.FlowVoice-install.XXXXXX)"
ditto "$STAGE" "$TEMP/FlowVoice.app"
codesign --verify --deep --strict "$TEMP/FlowVoice.app"

if [[ -d "$APP" ]]; then
  BACKUP_DIR="${FLOWVOICE_BACKUP_DIR:-$ROOT/.build/backups}"
  mkdir -p "$BACKUP_DIR"
  BACKUP="$BACKUP_DIR/FlowVoice-$(date +%Y%m%d-%H%M%S).zip"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$BACKUP"
  unzip -tq "$BACKUP"
  ditto -x -k "$BACKUP" "$TEMP/restore-check"
  codesign --verify --strict --deep "$TEMP/restore-check/FlowVoice.app"
  cmp "$APP/Contents/MacOS/FlowVoice" "$TEMP/restore-check/FlowVoice.app/Contents/MacOS/FlowVoice"
  echo "==> Verified restored backup $BACKUP"
  rm -rf "$TEMP/restore-check"
  # Quit just the installed copy, and stop the update if it cannot close cleanly.
  swift -e '
    import AppKit
    let existing = NSRunningApplication.runningApplications(withBundleIdentifier:"com.flowvoice.app")
        .filter { $0.bundleURL?.path == "/Applications/FlowVoice.app" }
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] ?? []
    for app in existing {
        for row in windows where (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier {
            guard let bounds = row[kCGWindowBounds as String] as? [String:Any],
                  let w = bounds["Width"] as? Int, let h = bounds["Height"] as? Int else { continue }
            if (w == 300 && h == 150) || (w == 272 && h == 78) || (w == 262 && h == 64) {
                print("FlowVoice is recording or processing. Finish dictation before installing.")
                exit(1)
            }
        }
        guard app.terminate() else { exit(1) }
    }
    let deadline = Date().addingTimeInterval(10)
    while existing.contains(where:{ !$0.isTerminated }) && Date() < deadline {
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    }
    if existing.contains(where:{ !$0.isTerminated }) { exit(1) }
  '
  mv "$APP" "$TEMP/previous.app"
fi
if ! mv "$TEMP/FlowVoice.app" "$APP" || ! codesign --verify --deep --strict "$APP"; then
  [[ ! -d "$APP" ]] || mv "$APP" "$TEMP/failed.app"
  [[ ! -d "$TEMP/previous.app" ]] || mv "$TEMP/previous.app" "$APP"
  echo "Installation failed. Staging files retained in $TEMP." >&2
  exit 1
fi
if [[ -d "$TEMP/previous.app" ]]; then
  # The signed original is already archived and verified above.
  rm -rf "$TEMP/previous.app"
fi
rmdir "$TEMP"
touch "$APP"
echo "==> Done. Version ${VERSION} installed."
