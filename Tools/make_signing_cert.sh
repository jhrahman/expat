#!/bin/zsh
# Creates the self-signed "Expat Release" code signing certificate in your login keychain, once.
# macOS ties the Accessibility grant to this certificate, so it survives updates signed with it, and
# the updater refuses an app signed with anything else.
# Keep a backup: Keychain Access, "My Certificates", Expat Release, File > Export Items (.p12), stored
# outside this folder. If it is lost, everyone has to grant Accessibility again once.
set -e
NAME="Expat Release"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "\"$NAME\" already exists, nothing to do."
  exit 0
fi

T=$(mktemp -d)
trap 'rm -rf $T' EXIT
cat > $T/cert.conf <<CONF
[req]
distinguished_name = name
x509_extensions = ext
prompt = no
[name]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
# /usr/bin/openssl writes a PKCS#12 that `security` can read. The password only covers this temporary file.
pass=$(uuidgen)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config $T/cert.conf -keyout $T/key.pem -out $T/cert.pem 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey $T/key.pem -in $T/cert.pem -name "$NAME" -out $T/identity.p12 -passout pass:$pass
security import $T/identity.p12 -k "$HOME/Library/Keychains/login.keychain-db" -P $pass -T /usr/bin/codesign

# Prove it signs before build.sh relies on it. macOS may ask once for access to the key: choose Always Allow.
cp /usr/bin/true $T/check
codesign --force --sign "$NAME" $T/check
codesign --verify --strict $T/check
echo "Created \"$NAME\". ./build.sh now signs releases with it."
