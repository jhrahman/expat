#!/bin/zsh
# Tests for rules that need no Accessibility access and no mouse.
set -e
setopt extended_glob
cd "$(dirname "$0")"
T=$(mktemp -d)
swiftc -swift-version 5 -o $T/unit Tests/unit/main.swift \
  Sources/Expat/Core/{AppSettings,Utility,ScreenGeometry,ReservedSpace,RecentFocus}.swift \
  Sources/Expat/Utilities/HoverFocus/HoverFocusSettings.swift Sources/Expat/Utilities/WindowSnap/{SnapRules,WindowSnapSettings}.swift \
  Sources/Expat/Utilities/DockClick/{DockRules,DockClickSettings}.swift \
  Sources/Expat/Utilities/Scrolling/{ScrollRules,ScrollSettings}.swift \
  Sources/Expat/Utilities/Taskbar/{TaskbarRules,TaskbarSettings}.swift
$T/unit

# The bar, drawn offscreen in every style. Needs no screen, mouse or permission; images land in build/render.
mkdir -p build/render
swiftc -swift-version 5 -o $T/render Tests/render/main.swift Sources/Expat/Utilities/Taskbar/{TaskbarRules,TaskbarBarView}.swift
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
