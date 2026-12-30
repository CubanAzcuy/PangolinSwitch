#!/bin/sh
# Builds "Pangolin Switch.app". With `install`, copies it to /Applications and opens it.
set -e
cd "$(dirname "$0")"

swift build -c release
APP="build/Pangolin Switch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/release/PangolinSwitch "$APP/Contents/MacOS/PangolinSwitch"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Pangolin Switch</string>
    <key>CFBundleIdentifier</key><string>local.pangolin-switch</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleExecutable</key><string>PangolinSwitch</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"
echo "Built $APP"

if [ "$1" = "install" ]; then
    # Wait for the old copy to go, or `open` fails with error -600.
    pkill -x PangolinSwitch 2>/dev/null && sleep 1 || true
    rm -rf "/Applications/Pangolin Switch.app"
    cp -R "$APP" /Applications/
    open "/Applications/Pangolin Switch.app"
    echo "Installed and opened /Applications/Pangolin Switch.app"
fi
