#!/bin/zsh
# Builds Mashi.app next to this folder.   ./build.sh        app
#                                          ./build.sh test   run the self test
#  MASHI_TO=<folder> ./build.sh   puts the app somewhere else
set -e
here=${0:A:h}; cd "$here"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
app=(Before.swift Model.swift Letters.swift Engine.swift Texture.swift Canvas.swift Lasso.swift Pictures.swift Stylus.swift Snap.swift Board.swift Notes.swift Laser.swift Ruler.swift Tray.swift Turns.swift Session.swift Ring.swift HotKeys.swift Panels.swift Interface.swift SettingsView.swift Guests.swift Names.swift Pane.swift Start.swift App.swift)
flags=(-swift-version 5 -parse-as-library -target arm64-apple-macosx26.0 -O -wmo -num-threads 8)

if [[ $1 == test ]]; then
  swiftc $flags -D SELFTEST $PWD/${^app} SelfTest.swift NewTests.swift LongTests.swift MixTests.swift MoreTests.swift NextTests.swift StartTests.swift -o "$work/mashi-test"
  MASHI_OUT=${2:-$work} "$work/mashi-test"
  exit
fi

b="$work/Mashi.app/Contents"; mkdir -p "$b/MacOS" "$b/Resources" "$work/icon.iconset"
swiftc $flags $app -o "$b/MacOS/Mashi"
swiftc $flags Icon.swift -o "$work/icon"
"$work/icon" "$work/icon.iconset"
cp Fonts/BalooChettan2.ttc "$b/Resources/"; cp Fonts/README.txt "$b/Resources/Font licence.txt"
iconutil -c icns "$work/icon.iconset" -o "$b/Resources/Mashi.icns"
cat > "$b/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mashi</string>
<key>CFBundleIdentifier</key><string>io.github.notxnarayan.mashi</string>
<key>CFBundleExecutable</key><string>Mashi</string>
<key>CFBundleIconFile</key><string>Mashi</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.7.0</string>
<key>CFBundleVersion</key><string>12</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Mashi saves your drawings to the Desktop.</string>
</dict></plist>
P
codesign --force --sign - --identifier io.github.notxnarayan.mashi "$work/Mashi.app"
to=${MASHI_TO:-${here:h}}
rm -rf "$to/Mashi.app"
ditto --norsrc "$work/Mashi.app" "$to/Mashi.app"
echo "Built $to/Mashi.app"
