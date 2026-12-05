#!/bin/zsh
# Gera CleanMac.app (SwiftUI) com o motor `cmm` embutido.
set -euo pipefail
cd "$(dirname "$0")"

# O SwiftUI atual usa macros (@State) que só vêm no Xcode completo, não nas Command Line Tools.
if [[ -z ${DEVELOPER_DIR:-} && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# A versão do app é a do Cargo.toml (a mesma da tag de release).
VERSAO=$(sed -n 's/^version *= *"\(.*\)"/\1/p' ../Cargo.toml | head -1)

# Binário nativo: usado em desenvolvimento e nos testes (target/release/cmm).
(cd .. && cargo build --release)

# Universal (Apple Silicon + Intel) quando os dois alvos do Rust estão instalados.
# Para instalar o que falta: rustup target add x86_64-apple-darwin
ARCHES=(arm64)
SWIFT_ARCH_FLAGS=()
CMM_BIN=../target/release/cmm
if rustup target list --installed 2>/dev/null | grep -q '^aarch64-apple-darwin$' &&
   rustup target list --installed 2>/dev/null | grep -q '^x86_64-apple-darwin$'; then
  ARCHES=(arm64 x86_64)
  SWIFT_ARCH_FLAGS=(--arch arm64 --arch x86_64)
  (cd .. && cargo build --release --target aarch64-apple-darwin && cargo build --release --target x86_64-apple-darwin)
  mkdir -p build
  lipo -create ../target/aarch64-apple-darwin/release/cmm ../target/x86_64-apple-darwin/release/cmm -output build/cmm-universal
  CMM_BIN=build/cmm-universal
else
  echo "aviso: alvo x86_64 do Rust ausente; gerando só para $(uname -m)." >&2
fi

swift build -c release "${SWIFT_ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${SWIFT_ARCH_FLAGS[@]}" --show-bin-path)"

APP=build/CleanMac.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/CleanMac" "$APP/Contents/MacOS/CleanMac"
cp "$CMM_BIN" "$APP/Contents/Resources/cmm"

# Ícone: o pacote .icon (Icon Composer) vira Assets.car, que o macOS recente usa sem a "placa
# cinza" dos ícones antigos, mais um AppIcon.icns de reserva para versões anteriores.
# (o actool resolve caminhos relativos a partir da pasta do .icon, então usa caminhos absolutos)
ICON_OUT="$PWD/build/icon"
rm -rf "$ICON_OUT" && mkdir -p "$ICON_OUT"
xcrun actool "$PWD/icon/AppIcon.icon" --compile "$ICON_OUT" --output-format human-readable-text \
  --notices --warnings --errors --output-partial-info-plist "$ICON_OUT/partial.plist" \
  --app-icon AppIcon --include-all-app-icons --enable-on-demand-resources NO \
  --development-region en --target-device mac --minimum-deployment-target 14.0 \
  --platform macosx > /dev/null
cp "$ICON_OUT/Assets.car" "$ICON_OUT/AppIcon.icns" "$APP/Contents/Resources/"

# Ícones internos em gravura: gerados, não versionados. Regera só se faltarem ou se o
# gerador (icon/tool) mudou desde a última vez.
GLYPHS=icon/glyphs
if [[ ! -f "$GLYPHS/.gerado" ]] || [[ -n "$(find icon/tool -name '*.swift' -newer "$GLYPHS/.gerado")" ]]; then
  # (o make-glyphs.sh entra na própria pasta, então recebe um caminho absoluto)
  ./icon/make-glyphs.sh "$PWD/$GLYPHS" > /dev/null
  touch "$GLYPHS/.gerado"
fi
mkdir -p "$APP/Contents/Resources/Glyphs"
cp "$GLYPHS"/*-[0-9]*.png "$APP/Contents/Resources/Glyphs/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>CleanMac</string>
  <key>CFBundleDisplayName</key><string>CleanMac</string>
  <key>CFBundleIdentifier</key><string>com.local.cleanmac</string>
  <key>CFBundleExecutable</key><string>CleanMac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSAO:-0.0.0}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>O CleanMac usa o Finder para enviar itens à Lixeira, assim você pode usar "Colocar de volta".</string>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Pronto: $PWD/$APP (${ARCHES[*]})"
