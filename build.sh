#!/bin/zsh
# Builds a Universal (arm64 + x86_64) Expat.app and a drag-to-Applications DMG into ./build,
# and keeps a versioned copy (.app, .dmg, .zip) in "App Versions/Expat vX.Y.Z".
# "./build.sh dev" only builds build/dev/Expat Dev.app for testing.
set -e
cd "$(dirname "$0")"
VERSION=0.4.1
RELEASE="Expat v$VERSION"
SOURCES=(Sources/**/*.swift)

# The dev build has its own name, bundle ID and settings, so it never disturbs the installed app.
if [[ $1 == dev ]]; then
  APP="build/dev/Expat Dev.app"; NAME="Expat Dev"; ID=com.hoverfocus.app.dev; EXE=ExpatDev
  ARCHS=($(uname -m)); FLAGS=(-D DEV)
  rm -rf build/dev
else
  # The bundle ID is still the HoverFocus one, so settings carry over from 0.1.0.
  APP=build/Expat.app; NAME=Expat; ID=com.hoverfocus.app; EXE=Expat
  ARCHS=(arm64 x86_64); FLAGS=()
  rm -rf build/Expat.app build/Expat.dmg build/HoverFocus.dmg build/obj build/dmg
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj
for arch in $ARCHS; do
  swiftc -Osize -swift-version 5 $FLAGS -target $arch-apple-macos13.0 -o build/obj/$arch $SOURCES
done
lipo -create build/obj/${^ARCHS} -output "$APP/Contents/MacOS/$EXE"
rm -rf build/obj
strip -x "$APP/Contents/MacOS/$EXE"
cp Resources/AppIcon.icns Sources/**/*.(png|svg) "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>$EXE</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAudioCaptureUsageDescription</key><string>Expat plays an app's sound back at the volume you choose. Nothing is recorded.</string>
</dict></plist>
PL
# A certificate that stays the same keeps the Accessibility grant across updates. It lives in its own keychain
# in .signing/ (see Tools/make_signing_cert.sh), so signing never asks for a password.
# Without it, and for dev builds, the signature is ad-hoc.
KEYCHAIN=$PWD/.signing/release.keychain-db
if [[ $1 != dev && -f $KEYCHAIN ]]; then
  security unlock-keychain -p "$(<.signing/password)" $KEYCHAIN
  # codesign only finds identities in listed keychains, so this one is listed just while signing.
  listed=("${(@f)$(security list-keychains -d user | sed 's/^ *"//; s/"$//')}")
  [[ -n $listed[1] ]] || { echo "error: could not read the keychain list"; exit 1; }
  trap 'security list-keychains -d user -s "${listed[@]}"' EXIT INT TERM
  security list-keychains -d user -s "${listed[@]}" $KEYCHAIN
  # By fingerprint: a certificate of the same name elsewhere would make the name ambiguous.
  HASH=$(security find-certificate -c "Expat Release" -Z $KEYCHAIN | awk '/SHA-1/ { print $NF }')
  codesign --force --sign $HASH --keychain $KEYCHAIN "$APP"
  security list-keychains -d user -s "${listed[@]}"
  trap - EXIT INT TERM
else
  [[ $1 == dev ]] || echo "warning: no release certificate in .signing/, signing ad-hoc. Updates will drop the Accessibility grant."
  codesign --force --sign - "$APP"
fi
if [[ $1 == dev ]]; then echo "Built $APP"; exit 0; fi
mkdir build/dmg && cp -R $APP build/dmg/ && ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname Expat -srcfolder build/dmg -ov -format UDZO build/Expat.dmg
rm -rf build/dmg
# Download links from HoverFocus 0.1.0 ask for this name, so releases carry both.
cp build/Expat.dmg build/HoverFocus.dmg
lipo -archs $APP/Contents/MacOS/Expat

# Only this version's files are replaced; other versions are left alone.
# The app inside the DMG and ZIP keeps its unversioned name, so installing replaces the old copy.
OUT="App Versions/$RELEASE"
mkdir -p "$OUT"
rm -rf "$OUT/$RELEASE.app"
cp -R $APP "$OUT/$RELEASE.app"
cp build/Expat.dmg "$OUT/$RELEASE.dmg"
ditto -c -k --keepParent $APP "$OUT/$RELEASE.zip"
echo "Built $APP, build/Expat.dmg and build/HoverFocus.dmg"
echo "Saved $OUT"
