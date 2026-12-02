#!/bin/zsh
# Builds DiskTidy.app with swiftc directly. SwiftPM is broken on this CommandLineTools
# install, and the overlay hides a duplicate SwiftBridging modulemap that breaks Foundation.
set -euo pipefail
cd "${0:A:h}"

APP=build/DiskTidy.app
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
swiftc "${FLAGS[@]}" -module-name CoreChecks Sources/DiskTidyCore/*.swift Sources/CoreChecks/main.swift -o build/corechecks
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
cp Resources/Credits.html "$APP/Contents/Resources/"
swiftc "${FLAGS[@]}" -parse-as-library -module-name DiskTidy \
  Sources/DiskTidyCore/*.swift Sources/DiskTidy/*.swift -o "$APP/Contents/MacOS/DiskTidy"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>DiskTidy</string>
  <key>CFBundleDisplayName</key><string>DiskTidy</string>
  <key>CFBundleIdentifier</key><string>local.sqmr.disktidy</string>
  <key>CFBundleExecutable</key><string>DiskTidy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>ko</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 soqhomore. GPL-3.0 라이선스.</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/DiskTidy.app
  cp -R "$APP" /Applications/
  echo "installed /Applications/DiskTidy.app"
fi

# Zip for sharing; ditto keeps the bundle's symlinks and signature intact.
rm -f build/DiskTidy.zip
ditto -c -k --keepParent "$APP" build/DiskTidy.zip
echo "packaged build/DiskTidy.zip"
