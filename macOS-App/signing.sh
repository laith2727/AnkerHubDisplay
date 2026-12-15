#!/bin/sh
# Creates a private code-signing identity once, in its own keychain (the login keychain is not touched).
# With a stable signature macOS keeps the permissions (calendar, reminders, screen recording)
# across rebuilds; an ad-hoc signature changes with every build and macOS forgets them.
# Remove it again with: security delete-keychain ~/Library/Keychains/AnkerHubDisplay-signing.keychain-db
set -e
KC="$HOME/Library/Keychains/AnkerHubDisplay-signing.keychain-db"
NAME="AnkerHubDisplay Local"
[ -f "$KC" ] && security find-identity -p codesigning "$KC" | grep -q "$NAME" && exit 0
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/ext.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
# /usr/bin/openssl on purpose: the Homebrew one writes a .p12 that `security import` cannot read
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/k.pem" -out "$TMP/c.pem" -days 3650 -config "$TMP/ext.cnf" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/k.pem" -in "$TMP/c.pem" -out "$TMP/id.p12" -passout pass:tmp
security delete-keychain "$KC" 2>/dev/null || true
security create-keychain -p "" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "" "$KC"
security import "$TMP/id.p12" -k "$KC" -P tmp -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$KC" >/dev/null
# create-keychain adds it to the search list; codesign gets the path explicitly instead
security list-keychains -d user -s $(security list-keychains -d user | sed 's/"//g' | grep -v AnkerHubDisplay-signing)
