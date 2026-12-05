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
cat > "$STAGE/Leia-me.txt" <<'TXT'
CleanMac

Para instalar: arraste o CleanMac para a pasta Aplicativos.

Se o macOS bloquear a primeira abertura (acontece quando o app vem de outro Mac, porque ele
não é notarizado pela Apple):
  - clique com o botão direito no CleanMac > Abrir > Abrir; ou
  - no Terminal: xattr -cr /Applications/CleanMac.app

O CleanMac move os arquivos para a Lixeira, então dá para desfazer. Itens que pedem a senha de
administrador só são tocados depois de você confirmar.
TXT

hdiutil create -volname "CleanMac" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
echo "Pronto: $PWD/$DMG"
