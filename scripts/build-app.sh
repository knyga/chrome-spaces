#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift build -c release --product ChromeSpaces
DESTINATION="${CHROME_SPACES_APP_OUTPUT:-$PWD/dist/Chrome Spaces.app}"
mkdir -p "${DESTINATION:h}"
STAGING=$(mktemp -d "${DESTINATION:h}/.chrome-spaces-build.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/Chrome Spaces.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ChromeSpaces "$APP/Contents/MacOS/ChromeSpaces"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ChromeSpaces</string>
<key>CFBundleIdentifier</key><string>dev.chromespaces.app</string>
<key>CFBundleName</key><string>Chrome Spaces</string>
<key>CFBundleDisplayName</key><string>Chrome Spaces</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>dev.chromespaces.profile</string>
<key>CFBundleURLSchemes</key><array><string>chromespaces</string></array>
</dict></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
if [[ -e "$DESTINATION" ]]; then
    mv "$DESTINATION" "$STAGING/Previous.app"
fi
mv "$APP" "$DESTINATION"
print "Built $DESTINATION"
