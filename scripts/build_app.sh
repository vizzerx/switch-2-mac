#!/bin/bash
# Builds "dist/Switch 2 Mac.app". Needs Xcode 26 or later.
#   ARCHS="arm64 x86_64"  architectures to build (default: this Mac's)
#   VERSION=1.2.3         overrides the version in App/Info.plist
#   SIGN_IDENTITY="…"     signing identity (default: the one made by
#                         create_signing_identity.sh, else ad hoc)
#   OUTPUT=dist           folder to build into
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS="${ARCHS:-$(uname -m)}"
OUTPUT="${OUTPUT:-dist}"
APP="$OUTPUT/Switch 2 Mac.app"
CONTENTS="$APP/Contents"
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    if security find-identity -p codesigning | grep -q '"Switch 2 Mac Signing"'; then
        SIGN_IDENTITY="Switch 2 Mac Signing"
    fi
fi
ARCH_FLAGS=()
for arch in $ARCHS; do ARCH_FLAGS+=(--arch "$arch"); done

swift build -c release --product Switch2Mac "${ARCH_FLAGS[@]}"
BINARIES="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
RESOURCES="$(cd "$CONTENTS/Resources" && pwd)"
cp "$BINARIES/Switch2Mac" "$CONTENTS/MacOS/"
# SwiftPM records the minimum macOS as the SDK version. macOS picks the window
# design by that number, so without this the app gets the look of macOS 14.
xcrun vtool -set-build-version macos 14.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace \
    -output "$CONTENTS/MacOS/Switch2Mac" "$CONTENTS/MacOS/Switch2Mac" 2>/dev/null

cp App/Info.plist "$CONTENTS/"
plist() { /usr/libexec/PlistBuddy -c "$1" "$CONTENTS/Info.plist"; }
VERSION="${VERSION:-$(plist "Print CFBundleShortVersionString")}"
plist "Set CFBundleShortVersionString $VERSION"
plist "Set CFBundleVersion $VERSION"  # what Sparkle compares

cp -R App/*.lproj "$CONTENTS/Resources/"
cp LICENSE "$CONTENTS/Resources/LICENSE"
for component in Sparkle SettingsKit; do
    cp ".build/checkouts/$component/LICENSE" "$CONTENTS/Resources/$component-LICENSE"
done

ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework \
    "$CONTENTS/Frameworks/Sparkle.framework"
SPARKLE="$CONTENTS/Frameworks/Sparkle.framework"
# Only sandboxed apps use the XPC services
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"

# Creates the game controller that games see. Only its own signature has Apple's
# permission for that, so it goes in as it was released.
DRIVER="$(./scripts/fetch_driver.sh)"
mkdir -p "$CONTENTS/Helpers"
ditto "$DRIVER" "$CONTENTS/Helpers/OpenJoystickDriver.app"
cp App/OpenJoystickDriver-LICENSE "$CONTENTS/Resources/"

# Absolute paths: actool works through a daemon that keeps another folder as its own.
# Writes Assets.car for macOS 26 and later and AppIcon.icns for older versions
xcrun actool "$PWD/App/AppIcon.icon" --compile "$RESOURCES" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 --target-device mac \
    --output-partial-info-plist "$(mktemp)" --errors --warnings >/dev/null
test -f "$CONTENTS/Resources/AppIcon.icns"

SIGN=(codesign --force --sign "$SIGN_IDENTITY")
# The hardened runtime refuses frameworks unless a developer team signed them
case "$SIGN_IDENTITY" in "Developer ID"*) SIGN+=(--options runtime --timestamp) ;; esac
for item in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE" "$APP"; do
    "${SIGN[@]}" "$item" 2>/dev/null
done
codesign --verify --deep --strict "$APP"

echo "Built $APP $VERSION ($ARCHS), signed with: $SIGN_IDENTITY"
if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "Ad hoc signed: macOS will ask for Accessibility again after every update."
fi
