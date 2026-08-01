#!/bin/bash
# Builds FlowVoice release, assembles FlowVoice.app, installs to /Applications.
# Usage: scripts/package-app.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RELEASE="$ROOT/.build/release"
STAGE="$ROOT/.build/FlowVoice.app"
APP="/Applications/FlowVoice.app"
VERSION="2.0.0"

cd "$ROOT"
echo "==> Building release"
swift build -c release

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
for b in "$RELEASE"/*.bundle; do
  cp -R "$b" "$STAGE/Contents/Resources/"
done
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
	<string>2</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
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

echo "==> Installing to $APP"
pkill -x FlowVoice 2>/dev/null || true
sleep 1
rm -rf "$APP"
cp -R "$STAGE" "$APP"
touch "$APP"

echo "==> Done. Version ${VERSION} installed."
