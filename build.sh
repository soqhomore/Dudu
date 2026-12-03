#!/bin/zsh
# Builds Dudu.app with swiftc directly. SwiftPM is broken on this CommandLineTools
# install, and the overlay hides a duplicate SwiftBridging modulemap that breaks Foundation.
set -euo pipefail
cd "${0:A:h}"

APP=build/Dudu.app
OVERLAY=toolchain-fix/overlay.yaml
mkdir -p toolchain-fix
: > toolchain-fix/empty.modulemap
cat > "$OVERLAY" <<JSON
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "file",
  "name": "/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap",
  "external-contents": "$PWD/toolchain-fix/empty.modulemap" } ] }
JSON
FLAGS=(-O -target arm64-apple-macosx14.0 -vfsoverlay "$OVERLAY" -Xcc -ivfsoverlay -Xcc "$OVERLAY")

mkdir -p build
swiftc "${FLAGS[@]}" -module-name CoreChecks Sources/DuduCore/*.swift Sources/CoreChecks/main.swift -o build/corechecks
./build/corechecks | tail -1

# Vendor the pinned Mole release from Homebrew (GPL-3.0; source: github.com/tw93/Mole).
MOLE_VERSION=$(<MOLE_VERSION)
MOLE_SRC=$(brew --prefix)/Cellar/mole/$MOLE_VERSION/libexec
if [[ ! -d vendor/mole ]] || [[ "$(<vendor/mole/.version 2>/dev/null)" != "$MOLE_VERSION" ]]; then
  if [[ ! -d "$MOLE_SRC" ]]; then
    echo "Mole $MOLE_VERSION not found at $MOLE_SRC (installed: $(ls "$(brew --prefix)/Cellar/mole" 2>/dev/null | tr '\n' ' '))" >&2
    echo "Install that version, or update MOLE_VERSION after checking the parsers still pass." >&2
    exit 1
  fi
  rm -rf vendor/mole
  mkdir -p vendor
  cp -R "$MOLE_SRC" vendor/mole
  cp "$MOLE_SRC/../LICENSE" vendor/mole/LICENSE
  echo "$MOLE_VERSION" > vendor/mole/.version
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R vendor/mole "$APP/Contents/Resources/mole"
rm -f "$APP/Contents/Resources/mole/.version"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp Resources/Credits.html Resources/AppIcon.icns "$APP/Contents/Resources/"
# One-color mole mark used inside the UI (template image: 18pt @1x/@2x, plus a large master).
cp Resources/AppIcon/Mole-MenuBar-18.png "$APP/Contents/Resources/MoleGlyph.png"
cp Resources/AppIcon/Mole-MenuBar-36.png "$APP/Contents/Resources/MoleGlyph@2x.png"
cp Resources/AppIcon/Mole-MenuBar-512.png "$APP/Contents/Resources/MoleGlyphLarge.png"
swiftc "${FLAGS[@]}" -parse-as-library -module-name Dudu \
  Sources/DuduCore/*.swift Sources/Dudu/*.swift -o "$APP/Contents/MacOS/Dudu"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Dudu</string>
  <key>CFBundleDisplayName</key><string>Dudu</string>
  <key>CFBundleIdentifier</key><string>io.github.soqhomore.dudu</string>
  <key>CFBundleExecutable</key><string>Dudu</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.5</string>
  <key>CFBundleVersion</key><string>6</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>ko</string>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>io.github.soqhomore.dudu</string>
    <key>CFBundleURLSchemes</key><array><string>dudu</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Application</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>None</string>
    <key>LSItemContentTypes</key><array><string>com.apple.application-bundle</string></array>
  </dict></array>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 soqhomore. GPL-3.0 라이선스.</string>
</dict></plist>
PLIST
# Background helper, started at login through SMAppService.loginItem.
HELPER="$APP/Contents/Library/LoginItems/DuduHelper.app"
mkdir -p "$HELPER/Contents/MacOS" "$HELPER/Contents/Resources"
swiftc "${FLAGS[@]}" -module-name DuduHelper \
  Sources/DuduCore/*.swift Sources/DuduHelper/main.swift -o "$HELPER/Contents/MacOS/DuduHelper"
cp Resources/AppIcon.icns "$HELPER/Contents/Resources/"
cat > "$HELPER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>두두 도우미</string>
  <key>CFBundleDisplayName</key><string>두두 도우미</string>
  <key>CFBundleIdentifier</key><string>io.github.soqhomore.dudu.helper</string>
  <key>CFBundleExecutable</key><string>DuduHelper</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")</string>
  <key>CFBundleVersion</key><string>$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$HELPER"

# Korean systems show the app as 두두 in Finder, the Dock and the menu bar; others see Dudu.
for lang in ko en; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; done
printf 'CFBundleName = "두두";\nCFBundleDisplayName = "두두";\n' > "$APP/Contents/Resources/ko.lproj/InfoPlist.strings"
printf 'CFBundleName = "Dudu";\nCFBundleDisplayName = "Dudu";\n' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"

codesign --force --deep --sign - "$APP"
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Dudu.app /Applications/DiskTidy.app  # DiskTidy is this app's name before 1.2
  cp -R "$APP" /Applications/
  echo "installed /Applications/Dudu.app"
fi

# Zip for sharing; ditto keeps the bundle's symlinks and signature intact.
rm -f build/Dudu.zip
ditto -c -k --keepParent "$APP" build/Dudu.zip
echo "packaged build/Dudu.zip"
