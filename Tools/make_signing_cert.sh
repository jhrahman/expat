#!/bin/zsh
# Creates the self-signed "Expat Release" code signing certificate, once. It goes into its own keychain in
# .signing/ (ignored by git), with a random password kept beside it, the way build servers sign: nothing
# asks for a password, and your login keychain is not used.
# macOS ties the Accessibility grant to this certificate, so it survives updates signed with it, and
# the updater refuses an app signed with anything else.
# Back up the .signing folder somewhere private. If it is lost, everyone has to grant Accessibility again once.
set -e
cd "$(dirname "$0")/.."
NAME="Expat Release"
KEYCHAIN=$PWD/.signing/release.keychain-db
if [[ -f $KEYCHAIN ]]; then
  echo "$KEYCHAIN already exists, nothing to do."
  exit 0
fi

umask 077
mkdir -p .signing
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
# /usr/bin/openssl writes a PKCS#12 that `security` can read.
pass=$(uuidgen)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config $T/cert.conf -keyout $T/key.pem -out $T/cert.pem 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey $T/key.pem -in $T/cert.pem -name "$NAME" -out $T/identity.p12 -passout pass:$pass
echo -n $pass > .signing/password
security create-keychain -p $pass $KEYCHAIN
security import $T/identity.p12 -k $KEYCHAIN -P $pass -T /usr/bin/codesign
# Lets codesign use the key without a prompt.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $pass $KEYCHAIN >/dev/null
echo "Created \"$NAME\" in .signing/. ./build.sh now signs releases with it. Back that folder up."
