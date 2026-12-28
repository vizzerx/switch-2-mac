#!/bin/bash
# Prints the path of OpenJoystickDriver.app, downloaded once into .build/driver.
# To update it, change VERSION and SHA256 and try the game controller over Bluetooth.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=0.9.3
SHA256=1aeed9e96865eb0e1eeba0ae02c09a6864727e94037e4fe9af3dfa52c31e43ed
TEAM=9PQP6CDMQT
FOLDER="$PWD/.build/driver/$VERSION"
APP="$FOLDER/OpenJoystickDriver.app"

if [ ! -d "$APP" ]; then
    mkdir -p "$FOLDER/mount"
    IMAGE="$FOLDER/driver.dmg"
    [ -f "$IMAGE" ] || curl -fsSL -o "$IMAGE" \
        "https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver/-/releases/$VERSION/downloads/OpenJoystickDriver-$VERSION-macOS.dmg"
    echo "$SHA256  $IMAGE" | shasum -a 256 -c - >&2 || { rm -f "$IMAGE"; exit 1; }
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "$FOLDER/mount" "$IMAGE" </dev/null
    ditto "$FOLDER/mount/OpenJoystickDriver.app" "$APP.new"
    hdiutil detach -quiet "$FOLDER/mount"
    mv "$APP.new" "$APP"
fi
codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$APP" >&2
echo "$APP"
