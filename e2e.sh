#!/bin/zsh
# End-to-end tests. Takes over the mouse for a few minutes; moving it aborts the run.
# Run from a terminal that has Accessibility access. "./e2e.sh build" only compiles,
# "./e2e.sh <text>" runs only the cases whose name contains the text.
# "./e2e.sh matrix" changes Dock and tiling settings and restores them; after a crash, "./e2e.sh restore".
set -e
cd "$(dirname "$0")"
OUT=build/e2e
RESTORE=.e2e-restore.sh

restore_settings() {
  [[ -f $RESTORE ]] || return 0
  zsh $RESTORE && rm $RESTORE && echo "Settings restored."
}
if [[ $1 == restore ]]; then restore_settings; exit; fi
# Left over from a run that was killed.
restore_settings

./build.sh dev
rm -rf $OUT && mkdir -p $OUT
swiftc -swift-version 5 -o $OUT/probe Tests/e2e/probe/main.swift
for name in ProbeA ProbeB ProbeA2; do
  APP=$OUT/$name.app
  mkdir -p $APP/Contents/MacOS
  cp $OUT/probe $APP/Contents/MacOS/probe
  cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.hoverfocus.probe.${name:l}</string>
<key>CFBundleExecutable</key><string>probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
  codesign --force --sign - $APP
done
swiftc -swift-version 5 -o $OUT/driver Tests/e2e/driver/*.swift
[[ $1 == build ]] && exit 0

echo "Taking over the mouse in 5 seconds, hands off please."
sleep 5

# Two hover apps would fight each other, so the installed one is closed for the run and reopened after.
reopen=
if pgrep -xq Expat; then
  reopen=1
  pkill -x Expat
fi
# Mos rewrites the same scroll events, so it is closed for the run too.
reopen_mos=
if pgrep -xq Mos; then
  reopen_mos=1
  pkill -x Mos
fi
trap 'restore_settings; [[ -n $reopen ]] && open /Applications/Expat.app; [[ -n $reopen_mos ]] && open -b com.caldis.Mos' EXIT

# Settings a run changes are written to the restore file first, and put back when the run ends, however it ends.
save() {
  local value
  if value=$(defaults read $1 $2 2>/dev/null); then
    case $(defaults read-type $1 $2) in
      *boolean) echo "defaults write $1 $2 -bool $([[ $value == 1 ]] && echo true || echo false)" ;;
      *) echo "defaults write $1 $2 -string '$value'" ;;
    esac
  else
    echo "defaults delete $1 $2 2>/dev/null || true"
  fi
}
if [[ $1 == matrix* ]]; then
  {
    for key in orientation autohide magnification; do save com.apple.dock $key; done
    save com.apple.WindowManager EnableTopTilingByEdgeDrag
    echo "killall Dock"
  } > $RESTORE
else
  # macOS's own edge tiling acts on the same drags as Window Snap, so the cases would test the two together.
  # It is switched off for the run.
  {
    for key in EnableTilingByEdgeDrag EnableTopTilingByEdgeDrag; do save com.apple.WindowManager $key; done
  } > $RESTORE
  # E2E_KEEP_TILING=1 leaves it as it is, to see Window Snap next to it as users have it.
  if [[ -z $E2E_KEEP_TILING ]]; then
    defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false
    defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false
  fi
fi
caffeinate -d $OUT/driver "$PWD" "$1"
