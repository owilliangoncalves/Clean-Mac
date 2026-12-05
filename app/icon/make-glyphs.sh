#!/bin/zsh
# Gera os ícones internos em gravura (PNG 1x/2x/3x) e uma folha de contato para conferir o estilo.
#   ./make-glyphs.sh [pasta-de-saída]   (padrão: icon/glyphs)
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
OUT=${1:-glyphs}
BIN=$(mktemp -d)/tool
swiftc -O -o "$BIN" tool/*.swift
"$BIN" glyphs "$OUT" "$OUT/_folha.png"
echo "Pronto: $(cd "$OUT" && pwd) (folha de contato em _folha.png)"
