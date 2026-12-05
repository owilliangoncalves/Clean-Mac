#!/bin/zsh
# Gera CleanMac.dmg a partir do CleanMac.app (compila o app antes).
set -euo pipefail
cd "$(dirname "$0")"

./build-app.sh

APP=build/CleanMac.app
DMG=build/CleanMac.dmg
STAGE=build/dmg-stage

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "CleanMac" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
echo "Pronto: $PWD/$DMG"
