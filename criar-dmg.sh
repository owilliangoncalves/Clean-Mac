#!/bin/zsh
# Cria o instalador CleanMac.dmg a partir do código-fonte, neste Mac.
#
#   ./criar-dmg.sh                 verifica o ambiente, compila e gera dist/CleanMac-<versão>.dmg
#   ./criar-dmg.sh --verificar     só confere se o Mac tem o que é preciso, sem compilar
#   ./criar-dmg.sh --instalar      além do DMG, copia o app para /Applications
#
# Opções: --sim (responde "sim" a tudo), --nao-abrir, --so-esta-arquitetura, --verbose, --ajuda
set -euo pipefail
cd "$(dirname "$0")"
ROOT=$PWD

# --- Saída -------------------------------------------------------------------
if [[ -t 1 ]]; then
  NEGRITO=$'\e[1m'; VERMELHO=$'\e[31m'; VERDE=$'\e[32m'; AMARELO=$'\e[33m'; CINZA=$'\e[2m'; FIM=$'\e[0m'
else
  NEGRITO=''; VERMELHO=''; VERDE=''; AMARELO=''; CINZA=''; FIM=''
fi
ok()    { print -- "  ${VERDE}✓${FIM} $*"; }
aviso() { print -- "  ${AMARELO}!${FIM} $*"; }
info()  { print -- "  ${CINZA}$*${FIM}"; }
erro()  { print -u2 -- "\n${VERMELHO}${NEGRITO}Não deu certo:${FIM} $1"; shift; for l in "$@"; do print -u2 -- "  $l"; done; exit 1 }

# --- Opções ------------------------------------------------------------------
SOMENTE_VERIFICAR=0; INSTALAR=0; ASSUMIR_SIM=0; ABRIR=1; UNIVERSAL=1; VERBOSE=0
for arg in "$@"; do
  case $arg in
    --verificar) SOMENTE_VERIFICAR=1 ;;
    --instalar) INSTALAR=1 ;;
    --sim) ASSUMIR_SIM=1 ;;
    --nao-abrir) ABRIR=0 ;;
    --so-esta-arquitetura) UNIVERSAL=0 ;;
    --verbose) VERBOSE=1 ;;
    -h|--ajuda) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) erro "opção desconhecida: $arg" "Veja as opções com: ./criar-dmg.sh --ajuda" ;;
  esac
done

# Responde à pergunta: sim com --sim; sem terminal usa o padrão; senão pergunta de verdade.
perguntar() {   # perguntar "texto" s|n
  local padrao=${2:-s} resposta
  (( ASSUMIR_SIM )) && return 0
  [[ -t 0 ]] || { [[ $padrao == s ]]; return }
  read -r "resposta?  $1 $([[ $padrao == s ]] && print '[S/n]' || print '[s/N]') "
  [[ -z $resposta ]] && resposta=$padrao
  [[ $resposta == [sSyY]* ]]
}

# --- 1. Verificação do ambiente ----------------------------------------------
# Qual Xcode usar: o indicado em CLEANMAC_XCODE_APP, senão o já ativo (DEVELOPER_DIR ou xcode-select,
# o caso dos servidores do GitHub, onde ele é Xcode_26.x.app), senão /Applications/Xcode.app.
detectar_xcode() {
  [[ -n ${CLEANMAC_XCODE_APP:-} ]] && { print -- "$CLEANMAC_XCODE_APP"; return }
  local ativo=${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}
  [[ $ativo == *.app/Contents/Developer ]] && { print -- "${ativo%/Contents/Developer}"; return }
  print -- /Applications/Xcode.app
}
XCODE_APP=$(detectar_xcode)
ARQUITETURAS="só $(uname -m)"

verificar_ambiente() {
  [[ $(uname) == Darwin ]] || erro "este script só funciona no macOS." "O CleanMac é um app para Mac."

  local versao=$(sw_vers -productVersion) maior
  maior=${versao%%.*}
  (( maior >= 14 )) || erro "o macOS $versao é antigo demais." "O CleanMac precisa do macOS 14 (Sonoma) ou mais novo."
  ok "macOS $versao"

  [[ -d $XCODE_APP ]] || erro "o Xcode não está instalado em $XCODE_APP." \
    "Instale o Xcode pela App Store (é gratuito). As \"Command Line Tools\" sozinhas não bastam:" \
    "a interface usa recursos do SwiftUI que só vêm no Xcode completo." \
    "Depois de instalar, abra o Xcode uma vez para ele terminar a configuração e rode este script de novo."
  export DEVELOPER_DIR=$XCODE_APP/Contents/Developer
  local saida
  saida=$(xcrun swift --version 2>&1) || erro "o Xcode está instalado, mas não conseguiu rodar." \
    "${saida%%$'\n'*}" \
    "Se for sobre a licença, aceite-a com: sudo xcodebuild -license accept"
  ok "Xcode ($(print -- $saida | grep -o 'Apple Swift version [0-9.]*' | head -1))"

  command -v cargo >/dev/null 2>&1 || erro "o Rust não está instalado (o motor do CleanMac é escrito em Rust)." \
    "Instale em https://rustup.rs (um comando, sem precisar de senha de administrador)." \
    "Feche e abra o Terminal depois, para o comando 'cargo' ser encontrado, e rode este script de novo."
  ok "Rust ($(cargo --version | cut -d' ' -f2))"

  # App universal (Apple Silicon + Intel) quando os dois alvos do Rust existem.
  if (( UNIVERSAL )) && command -v rustup >/dev/null 2>&1; then
    local alvos=$(rustup target list --installed 2>/dev/null)
    if [[ $alvos == *aarch64-apple-darwin* && $alvos == *x86_64-apple-darwin* ]]; then
      ARQUITETURAS="universal (Apple Silicon + Intel)"
    else
      aviso "O alvo Intel do Rust não está instalado: o app serviria só para este Mac ($(uname -m))."
      if perguntar "Instalar o alvo que falta, para o app funcionar também em Macs Intel?" s; then
        local alvo
        for alvo in aarch64-apple-darwin x86_64-apple-darwin; do rustup target add $alvo >/dev/null 2>&1 || true; done
        alvos=$(rustup target list --installed 2>/dev/null)
        if [[ $alvos == *aarch64-apple-darwin* && $alvos == *x86_64-apple-darwin* ]]; then
          ARQUITETURAS="universal (Apple Silicon + Intel)"; ok "Alvo Intel instalado"
        else
          aviso "Não consegui instalar o alvo Intel; seguindo só com $(uname -m)."
        fi
      fi
    fi
  fi
  ok "Arquitetura do app: $ARQUITETURAS"
}

print -- "${NEGRITO}CleanMac — criar o instalador${FIM}\n"
print -- "${NEGRITO}[1] Verificando o seu Mac${FIM}"
verificar_ambiente

if (( SOMENTE_VERIFICAR )); then
  print -- "\n${VERDE}${NEGRITO}Tudo certo.${FIM} Para criar o instalador, rode: ./criar-dmg.sh"
  exit 0
fi

# --- 2. Compilação e DMG ------------------------------------------------------
mkdir -p dist
LOG=$ROOT/dist/compilacao.log
print -- "\n${NEGRITO}[2] Compilando o app e criando o DMG${FIM}"
info "Na primeira vez leva alguns minutos (o Rust e o Swift compilam do zero). O registro fica em dist/compilacao.log."

if (( VERBOSE )); then
  ./app/build-dmg.sh 2>&1 | tee "$LOG" || FALHOU=1
else
  ./app/build-dmg.sh > "$LOG" 2>&1 || FALHOU=1
fi
if (( ${FALHOU:-0} )); then
  print -u2 -- "\n${VERMELHO}${NEGRITO}A compilação falhou.${FIM} O que o compilador reclamou:\n"
  # Só as linhas de erro, curtas e sem o caminho longo; o resto fica no registro completo.
  MOTIVOS=$(grep -E '(^|[[:space:]])error(\[E[0-9]+\])?:' "$LOG" | grep -v 'Command line' | grep -v 'SwiftDriver' \
            | sed "s|$ROOT/||g" | cut -c1-200 | awk '!visto[$0]++' | head -n 8)
  [[ -n $MOTIVOS ]] || MOTIVOS=$(grep -v 'ld: warning' "$LOG" | tail -n 8 | cut -c1-200)
  print -- "$MOTIVOS" | sed 's/^/  /' >&2
  erro "veja o registro completo em dist/compilacao.log" \
    "Se a mensagem acima não for clara, envie esse arquivo a quem mantém o projeto."
fi

VERSAO=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
DMG=$ROOT/dist/CleanMac-${VERSAO:-dev}.dmg
cp -f app/build/CleanMac.dmg "$DMG"
ok "DMG criado"

# --- 3. Conferência -----------------------------------------------------------
print -- "\n${NEGRITO}[3] Conferindo o instalador${FIM}"
hdiutil verify -quiet "$DMG" >/dev/null 2>&1 || erro "o DMG gerado está corrompido." "Rode o script de novo; se repetir, envie dist/compilacao.log."
ok "Imagem de disco íntegra"
ARQS_APP=$(lipo -archs app/build/CleanMac.app/Contents/MacOS/CleanMac 2>/dev/null || print desconhecida)
codesign --verify --deep app/build/CleanMac.app >/dev/null 2>&1 && ok "Assinatura do app válida (local, sem conta de desenvolvedor)" \
  || aviso "A assinatura do app não pôde ser verificada."
ok "Arquiteturas no app: $ARQS_APP"
TAMANHO=$(du -h "$DMG" | cut -f1 | tr -d ' ')

# --- 4. Instalação opcional ---------------------------------------------------
DESTINO=${CLEANMAC_DESTINO:-/Applications}
if (( INSTALAR )); then
  print -- "\n${NEGRITO}[4] Instalando em $DESTINO${FIM}"
  if pgrep -x CleanMac >/dev/null 2>&1; then
    perguntar "O CleanMac está aberto. Fechá-lo para instalar a nova versão?" s \
      || erro "feche o CleanMac e rode de novo com --instalar."
    pkill -x CleanMac || true; sleep 1
  fi
  [[ -d $DESTINO ]] || erro "a pasta de destino não existe: $DESTINO"
  rm -rf "$DESTINO/CleanMac.app"
  ditto app/build/CleanMac.app "$DESTINO/CleanMac.app" || erro "não consegui copiar para $DESTINO." "Se for permissão, copie o app do DMG arrastando-o para a pasta Aplicativos."
  ok "Instalado em $DESTINO/CleanMac.app"
fi

# --- Final --------------------------------------------------------------------
print -- "\n${VERDE}${NEGRITO}Pronto!${FIM} O instalador está em:\n\n  ${NEGRITO}${DMG#$ROOT/}${FIM}  ($TAMANHO)\n"
print -- "${NEGRITO}Como instalar${FIM}"
if (( INSTALAR )); then
  print -- "  O app já foi copiado para $DESTINO. Abra o CleanMac pelo Launchpad ou pelo Spotlight."
else
  print -- "  1. Abra o arquivo .dmg (dois cliques)."
  print -- "  2. Arraste o CleanMac para a pasta Aplicativos."
fi
print -- "\n${NEGRITO}Sobre o aviso de segurança do macOS${FIM}"
print -- "  Como o app foi compilado neste Mac, ele abre normalmente aqui, sem aviso."
print -- "  Se você levar o .dmg para ${NEGRITO}outro${FIM} Mac, o macOS vai bloquear a primeira abertura (o app não é"
print -- "  notarizado pela Apple). Lá: clique com o botão direito no app > Abrir, ou rode:"
print -- "    xattr -cr /Applications/CleanMac.app"
print -- "  O arquivo Leia-me.txt dentro do DMG repete isso."

if (( ABRIR )) && [[ -t 1 ]] && ! (( INSTALAR )); then
  perguntar "Abrir o DMG agora para instalar?" s && open "$DMG"
fi
