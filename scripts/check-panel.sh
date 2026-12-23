#!/bin/zsh
# Render the real AppKit controls offscreen using synthetic profiles.
set -euo pipefail
cd "${0:A:h:h}"
swift build --product ChromeSpaces
bin=$(swift build --show-bin-path)
swiftc -I "$bin/Modules" Tests/PanelChecks/main.swift Sources/ChromeSpaces/Overlay.swift \
    "$bin"/ChromeSpacesCore.build/*.swift.o -o "$bin/PanelChecks"
"$bin/PanelChecks"
