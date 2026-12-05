#!/bin/zsh
# Gera CleanMac.app (SwiftUI) com o motor `cmm` embutido.
set -euo pipefail
cd "$(dirname "$0")"

# O SwiftUI atual usa macros (@State) que só vêm no Xcode completo, não nas Command Line Tools.
if [[ -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

(cd .. && cargo build --release)
swift build -c release

APP=build/CleanMac.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/CleanMac" "$APP/Contents/MacOS/CleanMac"
cp ../target/release/cmm "$APP/Contents/Resources/cmm"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>CleanMac</string>
  <key>CFBundleDisplayName</key><string>CleanMac</string>
  <key>CFBundleIdentifier</key><string>com.local.cleanmac</string>
  <key>CFBundleExecutable</key><string>CleanMac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>O CleanMac usa o Finder para enviar itens à Lixeira, assim você pode usar "Colocar de volta".</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Pronto: $PWD/$APP"
