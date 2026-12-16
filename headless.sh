#!/bin/zsh
# End-to-end checks that stay out of the way: the pointer, keyboard and focus are never touched.
# Runs the real services against fixtures and probe apps, renders the UI offscreen, then starts the dev
# build hidden to see that it stays up and idle. "./headless.sh <suite>" runs one suite only.
# Quit on Close needs a terminal with Accessibility access.
set -e
setopt extended_glob
cd "$(dirname "$0")"
OUT=$PWD/build/headless

./build.sh dev > /dev/null
rm -rf $OUT && mkdir -p $OUT

swiftc -swift-version 5 -o $OUT/probe Tests/headless/probe/main.swift
for name in ProbeQuitA ProbeQuitB; do
  APP=$OUT/$name.app
  mkdir -p $APP/Contents/MacOS
  cp $OUT/probe $APP/Contents/MacOS/probe
  cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.hoverfocus.probe.${${name#Probe}:l}</string>
<key>CFBundleExecutable</key><string>probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PL
  codesign --force --sign - $APP 2>/dev/null
done

swiftc -D DEV -swift-version 5 -target $(uname -m)-apple-macos13.0 -o $OUT/harness Tests/headless/*.swift \
  Sources/Expat/{Core,DesignSystem}/*.swift~*/Registry.swift \
  Sources/Expat/App/Updates/{UpdateRules,UpdateInstaller,UpdateDownload,Updater}.swift \
  Sources/Expat/Utilities/{QuitOnClose,NetworkMonitor,SystemMonitor,Uninstaller,ColorPicker,KeepAwake,Cleaner,VolumeMixer,Displays}/*.swift
$OUT/harness $OUT "$1"
[[ -z $1 ]] || exit 0

APP="build/dev/Expat Dev.app/Contents/MacOS/ExpatDev"
"$APP" --render $OUT/render
echo "PASS  settings and panel rendered offscreen ($(ls $OUT/render | wc -l | tr -d ' ') images in build/headless/render)"

# The whole app, started hidden with the mouse utilities off so it cannot act on anything.
echo "-- Whole app"
crashes() { find ~/Library/Logs/DiagnosticReports -maxdepth 1 -name 'ExpatDev-*' 2>/dev/null | wc -l | tr -d ' '; }
before=$(crashes)
"$APP" --hidden -enabled NO -windowSnap.enabled NO -dockClick.enabled NO -scrolling.enabled NO \
  -taskbar.enabled NO -quitOnClose.enabled YES -keepAwake.enabled NO -mixer.enabled YES -displays.enabled YES &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
sleep 8
if ! kill -0 $pid 2>/dev/null; then echo "FAIL  the app stays running"; exit 1; fi
echo "PASS  the app stays running"
cpu() { ps -o time= -p $pid | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
start=$(cpu); sleep 20; end=$(cpu)
echo "INFO  processor time over 20 idle seconds: $(( end - start )) s"
echo "INFO  memory: $(footprint $pid 2>/dev/null | grep -m1 -oE 'Footprint: [0-9.]+ [KMG]B' || echo "rss $(ps -o rss= -p $pid | tr -d ' ') KB")"
if (( end - start > 0.5 )); then echo "FAIL  idle app uses the processor"; exit 1; fi
if [[ $(crashes) != $before ]]; then echo "FAIL  a crash report appeared"; exit 1; fi
echo "PASS  idle, with no crash report"

# The same, with both menu bar items showing: what they cost.
kill $pid; wait $pid 2>/dev/null || true
"$APP" --hidden -enabled NO -windowSnap.enabled NO -dockClick.enabled NO -scrolling.enabled NO -taskbar.enabled NO \
  -network.enabled YES -system.enabled YES -network.barShown YES -system.barShown YES \
  -network.layout graphValues -system.layout graph &
pid=$!
sleep 8
start=$(cpu); sleep 20; end=$(cpu)
if ! kill -0 $pid 2>/dev/null; then echo "FAIL  the app stays running with menu bar items"; exit 1; fi
echo "INFO  with both menu bar items, redrawn every 2 s: $(( end - start )) s of processor time in 20 s"
echo "INFO  memory: $(footprint $pid 2>/dev/null | grep -m1 -oE 'Footprint: [0-9.]+ [KMG]B')"
if (( end - start > 1.5 )); then echo "FAIL  the menu bar items cost too much"; exit 1; fi
echo "PASS  menu bar items run cheaply"
