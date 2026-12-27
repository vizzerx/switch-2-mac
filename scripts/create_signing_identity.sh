#!/bin/bash
# Makes a self-signed certificate, "Switch 2 Mac Signing", in the login keychain.
#
# macOS ties the Accessibility permission to the app's signature. Ad hoc
# signatures change with every build, so users would have to grant it again after
# each update. One certificate for all releases avoids that. It does not replace
# notarization: Gatekeeper still warns on the first launch of a download.
#
# Run it once, then export the identity from Keychain Access as a backup. A new
# certificate means every user has to grant the permission again.
#   KEYCHAIN=path  another keychain to use, for testing
set -euo pipefail
NAME="Switch 2 Mac Signing"
KEYCHAIN="${KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" already exists."
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
password="$(uuidgen)"
# The openssl of macOS writes a PKCS #12 file that the keychain can read
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -subj "/CN=$NAME" \
    -keyout "$work/key.pem" -out "$work/cert.pem" -config <(cat <<CONFIG
[req]
distinguished_name = dn
x509_extensions = ext
[dn]
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG
) 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/identity.p12" -passout "pass:$password"
security import "$work/identity.p12" -k "$KEYCHAIN" -P "$password" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\"."
