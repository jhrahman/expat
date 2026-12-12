#!/bin/zsh
# Live checks of the Displays tool on the real external monitor. The screen may flicker or go black for a
# few seconds. Runs only while the Mac has been idle for a while ("--now" skips that wait). Every setting
# is recorded first and put back after, also after a crash; BetterDisplay is quit for the run and reopened.
# The built-in screen is never written to.
set -e
setopt extended_glob
cd "$(dirname "$0")"
OUT=$PWD/build/displays-live
D=Sources/Expat/Utilities/Displays
mkdir -p $OUT

cp Tools/display_guard.swift $OUT/main.swift
swiftc -swift-version 5 -o $OUT/guard $OUT/main.swift $D/{DisplayRules,DisplayHardware,SystemDisplays}.swift
rm $OUT/main.swift
cp Tests/displays-live/main.swift $OUT/main.swift
swiftc -D DEV -swift-version 5 -o $OUT/live $OUT/main.swift Tests/headless/Harness.swift \
  Sources/Expat/{Core,DesignSystem}/*.swift~*/Registry.swift $D/*.swift
rm $OUT/main.swift

idle=$($OUT/guard idle - 2>/dev/null || echo 0)
if [[ $1 != --now ]] && (( idle < 45 )); then echo "The Mac is in use (idle ${idle} s); try again when it is quiet."; exit 2; fi

STATE=$OUT/before.json
# Left over from a run that was killed.
[[ -f $OUT/unrestored ]] && { $OUT/guard restore $STATE; $OUT/guard open-bd $STATE; rm $OUT/unrestored; }
$OUT/guard save $STATE
grep -q '"betterDisplay" : true' $STATE && bd=1 || bd=
touch $OUT/unrestored
finish() {
  [[ -f $OUT/unrestored ]] || return 0
  rm $OUT/unrestored
  kill $watchdog 2>/dev/null || true
  $OUT/guard restore $STATE
  [[ -n $bd ]] && $OUT/guard open-bd $STATE
  sleep 8
  $OUT/guard verify $STATE > /dev/null || $OUT/guard restore $STATE
  $OUT/guard verify $STATE && echo "Screens are as they were." || echo "SCREENS DIFFER from before: see the lines above."
}
trap finish EXIT INT TERM
[[ -n $bd ]] && $OUT/guard quit-bd $STATE
sleep 3
# Whatever happens to the test, the screens are put back after three minutes.
(sleep 180; pkill -f $OUT/live; $OUT/guard restore $STATE) &
watchdog=$!
$OUT/live $OUT
