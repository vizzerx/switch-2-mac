#!/bin/bash
# Builds the files of a GitHub release into dist/release: the zipped app and the
# appcast that installed copies check for updates. Stops if a test fails or a
# translation is missing. Publishes nothing.
#   scripts/make_release.sh 1.1.0
# Needs docs/releases/VERSION.md, what is new, which the update window shows.
#   ED_KEY_FILE=path  Sparkle's private key (default: the one in the keychain)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: make_release.sh VERSION}"
FOLDER="${OUTPUT:-dist}/release"
REPOSITORY="https://github.com/vizzerx/switch-2-mac"
# The tags v1.0.0 to v1.5.0-beta.1 are the Python app's
TAG="mac-v$VERSION"
NOTES="docs/releases/$VERSION.md"
[ -s "$NOTES" ] || { echo "Write $NOTES first."; exit 1; }

swift test
./scripts/check_translations.sh

VERSION="$VERSION" ARCHS="${ARCHS:-arm64 x86_64}" ./scripts/build_app.sh
rm -rf "$FOLDER"
mkdir -p "$FOLDER"
ditto -c -k --keepParent "${OUTPUT:-dist}/Switch 2 Mac.app" "$FOLDER/Switch-2-Mac-$VERSION.zip"

# The same name as the zip is what ties the notes to it
cp "$NOTES" "$FOLDER/Switch-2-Mac-$VERSION.md"
cat "$NOTES" docs/releases/install.md > "$FOLDER/github.txt"

KEY=()
if [ -n "${ED_KEY_FILE:-}" ]; then KEY=(--ed-key-file "$ED_KEY_FILE"); fi
.build/artifacts/sparkle/Sparkle/bin/generate_appcast ${KEY[@]+"${KEY[@]}"} \
    --download-url-prefix "${DOWNLOAD_PREFIX:-$REPOSITORY/releases/download/$TAG/}" \
    --embed-release-notes --link "$REPOSITORY" "$FOLDER"
rm "$FOLDER/Switch-2-Mac-$VERSION.md"
grep -q "sparkle:edSignature" "$FOLDER/appcast.xml"
grep -q "<description" "$FOLDER/appcast.xml"

echo "Ready in $FOLDER. To publish:"
echo "  gh release create $TAG -R vizzerx/switch-2-mac --target $(git rev-parse HEAD) --title \"Switch 2 Mac $VERSION\" --notes-file $FOLDER/github.txt $FOLDER/*.zip $FOLDER/appcast.xml"
