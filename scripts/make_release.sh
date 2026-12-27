#!/bin/bash
# Builds the files of a GitHub release into dist/release: the zipped app and the
# appcast that installed copies check for updates. Publishes nothing.
#   scripts/make_release.sh 1.1.0
#   ED_KEY_FILE=path  Sparkle's private key (default: the one in the keychain)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: make_release.sh VERSION}"
FOLDER="${OUTPUT:-dist}/release"
REPOSITORY="https://github.com/vizzerx/switch-2-mac"

VERSION="$VERSION" ARCHS="${ARCHS:-arm64 x86_64}" ./scripts/build_app.sh
rm -rf "$FOLDER"
mkdir -p "$FOLDER"
ditto -c -k --keepParent "${OUTPUT:-dist}/Switch 2 Mac.app" "$FOLDER/Switch-2-Mac-$VERSION.zip"

KEY=()
if [ -n "${ED_KEY_FILE:-}" ]; then KEY=(--ed-key-file "$ED_KEY_FILE"); fi
.build/artifacts/sparkle/Sparkle/bin/generate_appcast ${KEY[@]+"${KEY[@]}"} \
    --download-url-prefix "${DOWNLOAD_PREFIX:-$REPOSITORY/releases/download/v$VERSION/}" \
    --link "$REPOSITORY" "$FOLDER"
grep -q "sparkle:edSignature" "$FOLDER/appcast.xml"

echo "Ready in $FOLDER. To publish:"
echo "  gh release create v$VERSION -R vizzerx/switch-2-mac $FOLDER/*.zip $FOLDER/appcast.xml"
