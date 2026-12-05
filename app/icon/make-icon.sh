#!/bin/zsh
# Redesenha a camada de arte do ícone (rode só quando o desenho mudar). O build compila o
# pacote AppIcon.icon (Icon Composer) com o actool; a cor de fundo está em AppIcon.icon/icon.json.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift make-icon.swift AppIcon.icon/Assets/broom.png
echo "Pronto: $PWD/AppIcon.icon/Assets/broom.png"
