#!/bin/bash
# Creates a stable self-signed code-signing certificate in the login keychain.
# Signing DockNotify with a *stable* identity (instead of ad-hoc) keeps its
# Accessibility grant valid across rebuilds — grant once, never again.
#
# Idempotent: if the identity already exists, it does nothing.
set -euo pipefail

CERT_NAME="DockNotify Self-Signed"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -q "$CERT_NAME"; then
  echo "Signing identity \"$CERT_NAME\" already exists — nothing to do."
  exit 0
fi

echo "Creating self-signed code-signing certificate \"$CERT_NAME\"…"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions    = v3
prompt             = no
[ dn ]
CN = $CERT_NAME
[ v3 ]
basicConstraints   = critical,CA:false
keyUsage           = critical,digitalSignature
extendedKeyUsage   = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf"

# Use legacy PBE/MAC algorithms so macOS's Security framework can read the p12
# (OpenSSL 3's modern defaults fail keychain import with "MAC verification failed").
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$CERT_NAME" -out "$TMP/cert.p12" -passout pass:docknotify \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1

# Import cert + private key; authorise codesign to use the key.
security import "$TMP/cert.p12" -k "$KEYCHAIN" -P docknotify -T /usr/bin/codesign

# Trust the cert for code signing in the user's trust settings.
security add-trusted-cert -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem" 2>/dev/null || true

echo
echo "Done. Verify with:  security find-identity -v -p codesigning"
echo "The first signing may pop a keychain dialog — click \"Always Allow\"."
