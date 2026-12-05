#!/bin/zsh
# Desenha o ícone e o converte para AppIcon.icns (rode só quando o desenho mudar).
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SET=$(mktemp -d)/AppIcon.iconset
swift make-icon.swift "$SET"
iconutil -c icns "$SET" -o AppIcon.icns
echo "Pronto: $PWD/AppIcon.icns"
