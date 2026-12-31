#!/usr/bin/env bash
# Create a local self-signed code signing certificate named "snipr-dev" in the login keychain.
# Run once; bundle.sh will pick it up automatically afterwards.
set -euo pipefail
NAME="snipr-dev"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "Certificate $NAME already exists"; exit 0
fi
umask 077
TMP="$(mktemp -d)"
PASSWORD="$(openssl rand -hex 32)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.conf" <<CONF
[req]
distinguished_name = dn
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CONF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -config "$TMP/cert.conf" -extensions ext
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/cert.p12" -passout "pass:$PASSWORD" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/cert.p12" -passout "pass:$PASSWORD"
security import "$TMP/cert.p12" -k ~/Library/Keychains/login.keychain-db \
  -P "$PASSWORD" -T /usr/bin/codesign
echo "Imported $NAME into the login keychain."
