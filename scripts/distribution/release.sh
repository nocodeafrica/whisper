#!/bin/bash
# Public distribution is separate from the developer installation in package-app.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${FLOWVOICE_DISTRIBUTION_DIR:-$PWD/.build/distribution}"
derived="$out/Xcode"
product="$derived/Build/Products/Release/FlowVoice.app"
app="$out/FlowVoice.app"
mkdir -p "$out"

build() {
  python3 scripts/prepare-fluid.py
  xcodebuild -project FlowVoice.xcodeproj -scheme FlowVoice -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" -jobs 6 \
    CODE_SIGNING_ALLOWED=NO ENABLE_HARDENED_RUNTIME=YES \
    ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build
}

# Verify the bundled model and its notices before signing.
stage() {
  test -x "$product/Contents/MacOS/FlowVoice"
  test -f "$product/Contents/Resources/Geist.ttf"
  test "$(lipo -archs "$product/Contents/MacOS/FlowVoice")" = arm64
  if [[ -e "$app" ]]; then
    mv "$app" "$(mktemp -d "$out/previous.XXXXXX")/FlowVoice.app"
  fi
  ditto "$product" "$app"
  python3 scripts/prepare-fluid.py --verify "$app/Contents/Resources/FluidSpeechMini"
  test -f "$app/Contents/Resources/GEIST-OFL.txt"
}

set_names() {
  version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  dmg="$out/FlowVoice-$version-arm64.dmg"
}

sign() {
  : "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a Developer ID Application identity or fingerprint}"
  local options=(--force --timestamp --sign "$SIGN_IDENTITY")
  if [[ -n "${SIGN_KEYCHAIN:-}" ]]; then options+=(--keychain "$SIGN_KEYCHAIN"); fi
  codesign "${options[@]}" "$@"
}

verify_app() {
  codesign --verify --deep --strict --verbose=2 "$1"
  local info
  info=$(codesign --display --verbose=4 "$1" 2>&1)
  grep -q '^Authority=Developer ID Application:' <<<"$info"
  grep -q '^Timestamp=' <<<"$info"
  grep -q 'flags=.*runtime' <<<"$info"
  grep -q '^Identifier=com.flowvoice.app$' <<<"$info"
  local microphone
  microphone=$(codesign --display --entitlements - --xml "$1" 2>/dev/null | plutil -extract 'com\.apple\.security\.device\.audio-input' raw -)
  test "$microphone" = true
}

notarize() {
  local archive="$1" target="$2" receipt="$3" args=()
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    args=(--keychain-profile "$NOTARY_PROFILE")
  else
    args=(--key "${NOTARY_KEY:?Provide a notary profile or API key file}" --key-id "${NOTARY_KEY_ID:?Missing API key ID}")
    if [[ -n "${NOTARY_ISSUER:-}" ]]; then args+=(--issuer "$NOTARY_ISSUER"); fi
  fi
  if [[ "${NOTARY_DIRECT_UPLOAD:-0}" == 1 ]]; then args+=(--no-s3-acceleration); fi
  xcrun notarytool submit "$archive" "${args[@]}" --wait --output-format json > "$receipt"
  cat "$receipt"
  test "$(plutil -extract status raw "$receipt")" = Accepted
  xcrun stapler staple "$target"
  xcrun stapler validate "$target"
}

sign_app() {
  sign --options runtime --entitlements Sources/FlowVoice/Resources/FlowVoice.entitlements "$app"
  verify_app "$app"
}

image() {
  verify_app "$app"
  swift scripts/distribution/background.swift "$out"
  "${DMGBUILD:-dmgbuild}" -s scripts/distribution/image.py -D "folder=$out" "FlowVoice" "$dmg"
  verify_contents "$dmg" staging
}

sign_image() {
  sign --identifier com.flowvoice.app.dmg "$dmg"
  codesign --verify --verbose=2 "$dmg"
  notarize_image
}

# Submit the outermost container once. Apple processes the signed app inside it.
notarize_image() {
  codesign --verify --strict --verbose=2 "$dmg"
  notarize "$dmg" "$dmg" "$out/dmg-notary.json"
}

verify_contents() (
  local image="$1" volume
  volume="$(mktemp -d "$out/verify.XXXXXX")"
  hdiutil verify "$image" >/dev/null
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$volume" "$image" >/dev/null
  trap 'hdiutil detach "$volume" >/dev/null && rmdir "$volume"' EXIT
  local mounted="$volume/FlowVoice.app"
  test "$(readlink "$volume/Applications")" = /Applications
  test -f "$volume/.DS_Store"
  verify_app "$mounted"
  python3 scripts/prepare-fluid.py --verify "$mounted/Contents/Resources/FluidSpeechMini"
  if [[ "${2:-public}" == public ]]; then
    spctl --assess --type execute -vv "$mounted"
  fi
  cmp "$mounted/Contents/MacOS/FlowVoice" "$app/Contents/MacOS/FlowVoice"
  hdiutil detach "$volume" >/dev/null
  trap - EXIT
  rmdir "$volume"
)

verify_image() (
  local image="$1"
  codesign --verify --strict --verbose=2 "$image"
  xcrun stapler validate "$image"
  spctl --assess --type open --context context:primary-signature -vv "$image"
  verify_contents "$image"
  (cd "$(dirname "$image")" && shasum -a 256 "$(basename "$image")" > "$(basename "$image").sha256")
  cat "$image.sha256"
)

case "${1:-all}" in
  build) build; stage ;;
  stage) stage ;;
  sign-app) sign_app ;;
  notarize-image) set_names; notarize_image ;;
  image) set_names; image ;;
  sign-image) set_names; sign_image ;;
  verify) set_names; verify_image "${2:-$dmg}" ;;
  all) build; stage; sign_app; set_names; image; sign_image; verify_image "$dmg" ;;
  *) echo 'Expected build, stage, sign-app, image, sign-image, notarize-image, verify or all' >&2; exit 2 ;;
esac
