#!/bin/zsh
# Creates a stable, self-signed code-signing identity for NBar.
#
# macOS ties NBar's Accessibility permission to its code signature. An
# ad-hoc signature changes with every build, so every rebuild or update loses
# the permission. Signing with one fixed certificate keeps it.
#
# The certificate lives in its own keychain, not your login keychain, and is
# trusted for nothing: it only gives NBar a stable identity. Run once:
#
#   scripts/setup-signing.sh            # set up local signing
#   scripts/setup-signing.sh --export   # also print the GitHub secrets for CI
#
# Afterwards `make app` and `make install` sign with it automatically.
set -euo pipefail

NAME="NBar Self-Signed"
DIR="$HOME/Library/Application Support/NBar Signing"
KEYCHAIN="$DIR/nbar-signing.keychain-db"
PASSWORD_FILE="$DIR/keychain-password"

mkdir -p "$DIR"
chmod 700 "$DIR"

if [[ -f "$KEYCHAIN" ]]; then
  echo "Signing keychain already exists: $KEYCHAIN"
else
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"' EXIT

  cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
  /usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
  P12_PASSWORD=$(uuidgen)
  /usr/bin/openssl pkcs12 -export -legacy -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -passout "pass:$P12_PASSWORD" -out "$DIR/nbar-signing.p12" 2>/dev/null \
    || /usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
      -passout "pass:$P12_PASSWORD" -out "$DIR/nbar-signing.p12"
  print -r -- "$P12_PASSWORD" > "$DIR/p12-password"
  chmod 600 "$DIR/nbar-signing.p12" "$DIR/p12-password"

  KEYCHAIN_PASSWORD=$(uuidgen)
  print -r -- "$KEYCHAIN_PASSWORD" > "$PASSWORD_FILE"
  chmod 600 "$PASSWORD_FILE"
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  security import "$DIR/nbar-signing.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
  echo "Created $NAME in $KEYCHAIN"
fi

if [[ "${1:-}" == "--export" ]]; then
  echo
  echo "Add these secrets so CI signs releases with the same identity:"
  echo "  base64 -i \"$DIR/nbar-signing.p12\" | gh secret set NBAR_SIGNING_P12_BASE64 --repo jackzhoumg/nbar"
  echo "  gh secret set NBAR_SIGNING_P12_PASSWORD --repo jackzhoumg/nbar < \"$DIR/p12-password\""
fi
