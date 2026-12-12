#!/bin/zsh
# Creates a local, project-only keychain holding a self-signed code-signing
# identity ("ClaudeSnap Local Dev"). Signing every build with the same identity
# keeps macOS privacy grants (Screen Recording) valid across rebuilds, which an
# ad-hoc signature does not.
#
# The keychain lives in .signing/ (git-ignored). It is NOT added to the user's
# keychain search list; build-app.sh passes it to codesign explicitly.
set -euo pipefail

ROOT="${0:A:h:h}"
SIGNING_DIR="$ROOT/.signing"
KEYCHAIN="$SIGNING_DIR/claudesnap-dev.keychain-db"
PASSWORD_FILE="$SIGNING_DIR/keychain-password"
IDENTITY="ClaudeSnap Local Dev"
OPENSSL="${OPENSSL:-$(command -v openssl)}"

if [[ -f "$KEYCHAIN" && "${1:-}" != "--force" ]]; then
  echo "Keychain already exists: $KEYCHAIN (use --force to recreate)"
  exit 0
fi

mkdir -p "$SIGNING_DIR"
chmod 700 "$SIGNING_DIR"
rm -f "$KEYCHAIN"

# Random password for the throwaway keychain, kept only in the git-ignored folder.
umask 077
"$OPENSSL" rand -hex 24 > "$PASSWORD_FILE"
PASSWORD="$(<"$PASSWORD_FILE")"

WORK="$(mktemp -d "$SIGNING_DIR/tmp.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = $IDENTITY
O = ClaudeSnap Local Development
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null

"$OPENSSL" pkcs12 -export -out "$WORK/identity.p12" \
  -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$IDENTITY" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 \
  -passout "pass:$PASSWORD"

security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"            # no auto-lock timeout
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/security >/dev/null
# Let codesign use the key without an interactive "allow" dialog.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
  -k "$PASSWORD" "$KEYCHAIN" >/dev/null

echo "Created $KEYCHAIN"
security find-certificate -c "$IDENTITY" -Z "$KEYCHAIN" | grep -E "SHA-1|labl"
