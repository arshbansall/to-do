#!/bin/bash
# Builds build/ToDo.app. Pass --install to also copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product ToDo
APP=build/ToDo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/ToDo.iconset
cp "$(swift build -c release --show-bin-path)/ToDo" "$APP/Contents/MacOS/ToDo"
swiftc scripts/make-icon.swift -o build/make-icon
build/make-icon build/ToDo.iconset
iconutil -c icns build/ToDo.iconset -o "$APP/Contents/Resources/ToDo.icns"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ToDo</string>
<key>CFBundleIdentifier</key><string>local.todo.mac</string>
<key>CFBundleName</key><string>To Do</string>
<key>CFBundleIconFile</key><string>ToDo</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSDesktopFolderUsageDescription</key><string>To read the files and folders you attach to tasks.</string>
<key>NSDocumentsFolderUsageDescription</key><string>To read the files and folders you attach to tasks.</string>
<key>NSDownloadsFolderUsageDescription</key><string>To read the files and folders you attach to tasks.</string>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/ToDo.app
  cp -R "$APP" /Applications/ToDo.app
  echo "Installed /Applications/ToDo.app"
fi
