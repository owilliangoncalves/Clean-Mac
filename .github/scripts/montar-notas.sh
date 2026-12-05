#!/usr/bin/env bash
# Monta as notas da Release a partir de .github/release-notes.md e confere que o DMG e a soma existem.
# Rode na raiz do repositório, com o artefato do DMG já baixado em dist/.
#   .github/scripts/montar-notas.sh [arquivo-de-saida]     (padrão: notas.md)
# Usado pelo workflow dmg.yml, em todo PR (para testar o caminho de download) e na criação da Release.
set -euo pipefail

SAIDA=${1:-notas.md}
MODELO=${NOTAS_MODELO:-.github/release-notes.md}

VERSAO=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
[[ -n $VERSAO ]] || { echo "Não achei a versão no Cargo.toml" >&2; exit 1; }

DMG="dist/CleanMac-${VERSAO}.dmg"
SOMA="${DMG}.sha256"
[[ -f $DMG ]]  || { echo "Falta o instalador: $DMG" >&2; exit 1; }
[[ -f $SOMA ]] || { echo "Falta a soma de verificação: $SOMA" >&2; exit 1; }

# A soma registrada tem de bater com o arquivo baixado (prova que o artefato chegou íntegro).
if command -v sha256sum >/dev/null 2>&1; then
  (cd dist && sha256sum -c "CleanMac-${VERSAO}.dmg.sha256" >/dev/null)
else
  (cd dist && shasum -a 256 -c "CleanMac-${VERSAO}.dmg.sha256" >/dev/null)
fi

SHA=$(cut -d' ' -f1 "$SOMA")
[[ $SHA =~ ^[0-9a-f]{64}$ ]] || { echo "Soma inválida em $SOMA" >&2; exit 1; }
COMMIT=$(git rev-parse --short HEAD)

sed -e "s/@VERSAO@/${VERSAO}/g" -e "s/@SHA@/${SHA}/g" -e "s/@COMMIT@/${COMMIT}/g" "$MODELO" > "$SAIDA"

if grep -q '@[A-Z]*@' "$SAIDA"; then
  echo "Sobrou um marcador sem substituir em $SAIDA:" >&2
  grep -n '@[A-Z]*@' "$SAIDA" >&2
  exit 1
fi
echo "Notas da versão ${VERSAO} geradas em ${SAIDA}"
