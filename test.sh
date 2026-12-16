#!/bin/zsh
# Tests for rules that need no Accessibility access and no mouse.
set -e
setopt extended_glob
cd "$(dirname "$0")"
T=$(mktemp -d)
./Tools/gen_search.sh
swiftc -swift-version 5 -o $T/unit Tests/unit/*.swift build/gen/SearchIndex.swift \
  Sources/Expat/DesignSystem/{SearchRules,SearchModel}.swift Sources/Expat/App/{SearchExtras,SettingsSearch,SettingsTransferRules}.swift \
  Sources/Expat/Core/{AppSettings,Utility,ScreenGeometry,ReservedSpace,RecentFocus}.swift \
  Sources/Expat/App/Updates/UpdateRules.swift Sources/Expat/DesignSystem/{Theme,Graphs,MenuBarReadout,ReadoutFont,ReadoutBackground,Components,SizeClass}.swift Sources/Expat/Core/SettingsRouter.swift \
  Sources/Expat/Utilities/QuitOnClose/{QuitRules,QuitSettings}.swift \
  Sources/Expat/Utilities/NetworkMonitor/{NetworkRules,NetworkSettings,NetworkUsage,SpeedTest}.swift \
  Sources/Expat/Utilities/SystemMonitor/{SystemRules,SystemSettings}.swift Sources/Expat/Utilities/Uninstaller/UninstallRules.swift \
  Sources/Expat/Core/AppBundle.swift Sources/Expat/Utilities/ColorPicker/ColorRules.swift \
  Sources/Expat/Utilities/KeepAwake/{KeepAwakeRules,KeepAwakeSettings}.swift \
  Sources/Expat/Utilities/Cleaner/{CleanerRules,CleanerSettings}.swift \
  Sources/Expat/Core/AudioDSP.swift Sources/Expat/Utilities/VolumeMixer/{MixerRules,MixerSettings}.swift \
  Sources/Expat/Utilities/Displays/{DisplayRules,DisplaySettings}.swift \
  Sources/Expat/Utilities/HoverFocus/HoverFocusSettings.swift Sources/Expat/Utilities/WindowSnap/{SnapRules,SnapLayout,WindowSnapSettings}.swift Sources/Expat/Utilities/WindowSwitcher/{SwitcherRules,SwitcherSettings}.swift Sources/Expat/Utilities/Keys/{KeysRules,KeysSettings}.swift \
  Sources/Expat/Utilities/DockClick/{DockRules,DockClickSettings}.swift \
  Sources/Expat/Utilities/Scrolling/{ScrollRules,ScrollSettings}.swift \
  Sources/Expat/Utilities/Taskbar/{TaskbarRules,TaskbarSettings}.swift
$T/unit

# The bar, drawn offscreen in every style. Needs no screen, mouse or permission; images land in build/render.
mkdir -p build/render
swiftc -swift-version 5 -o $T/render Tests/render/*.swift Sources/Expat/Utilities/Taskbar/{TaskbarRules,TaskbarBarView}.swift Sources/Expat/Utilities/WindowSwitcher/SwitcherPanel.swift \
  Sources/Expat/Core/{Utility,SettingsRouter,AppBundle}.swift Sources/Expat/DesignSystem/{Theme,Graphs,MenuBarReadout,ReadoutFont,ReadoutBackground,Components,SizeClass}.swift \
  Sources/Expat/Utilities/NetworkMonitor/{NetworkRules,NetworkSettings,NetworkBarImage,NetworkUsage,SpeedTest}.swift \
  Sources/Expat/Utilities/SystemMonitor/{SystemRules,SystemSettings,SystemBarImage}.swift
$T/render build/render

# Utilities are independent: each must compile with only Core and DesignSystem, never another utility.
# The registry is left out, being the one place that names them all.
for utility in Sources/Expat/Utilities/*(/); do
  if swiftc -typecheck -swift-version 5 -target $(uname -m)-apple-macos13.0 \
       Sources/Expat/{Core,DesignSystem}/*.swift~*/Registry.swift $utility/*.swift; then
    echo "PASS  ${utility:t} builds without the other utilities"
  else
    echo "FAIL  ${utility:t} depends on code outside Core and DesignSystem"; exit 1
  fi
done
