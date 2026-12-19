#!/bin/bash
# DanVPN build — run on macOS. Requires Xcode Command Line Tools (swift).
set -e
cd "$(dirname "$0")/DanVPN"
swift build -c release
APP="$HOME/Documents/DanVPN/DanVPN.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DanVPN "$APP/Contents/MacOS/DanVPN"
cat > "$APP/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DanVPN</string>
<key>CFBundleExecutable</key><string>DanVPN</string>
<key>CFBundleIdentifier</key><string>org.example.danvpn</string>
<key>CFBundleVersion</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
echo "Built: $APP — double-click to launch, shield icon appears in menu bar."
# --- app icon ---
if [ -f ../icon-source.webp ]; then
  mkdir -p DanVPN.iconset
  sips -s format png ../icon-source.webp --out /tmp/danvpn-icon.png >/dev/null
  for sz in 16 32 64 128 256 512; do
    sips -z $sz $sz /tmp/danvpn-icon.png --out DanVPN.iconset/icon_${sz}x${sz}.png >/dev/null
    sips -z $((sz*2)) $((sz*2)) /tmp/danvpn-icon.png --out DanVPN.iconset/icon_${sz}x${sz}@2x.png >/dev/null
  done
  mkdir -p "$APP/Contents/Resources"
  iconutil -c icns DanVPN.iconset -o "$APP/Contents/Resources/DanVPN.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string DanVPN" "$APP/Contents/Info.plist" 2>/dev/null || true
  echo "Icon installed."
fi
