#!/bin/zsh
# Redesenha a camada de arte do ícone do app (rode só quando o desenho mudar). O build compila o
# pacote AppIcon.icon (Icon Composer) com o actool; a cor de fundo está em AppIcon.icon/icon.json.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
BIN=$(mktemp -d)/tool
swiftc -O -o "$BIN" tool/*.swift
"$BIN" layer AppIcon.icon/Assets/broom.png
echo "Pronto: $PWD/AppIcon.icon/Assets/broom.png"
