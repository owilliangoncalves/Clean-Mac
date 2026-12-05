## CleanMac @VERSAO@

Limpador de Mac nativo: move os arquivos para a Lixeira (dá para desfazer), não usa a rede e não
precisa de conta de nenhum tipo.

### Instalar
1. Baixe o arquivo **CleanMac-@VERSAO@.dmg** abaixo e abra-o (dois cliques).
2. Arraste o **CleanMac** para a pasta **Aplicativos**.
3. **Primeira abertura:** o app não é notarizado pela Apple, então o macOS bloqueia a primeira vez.
   Clique com o botão direito no CleanMac > **Abrir** > **Abrir**. Se preferir o Terminal:
   `xattr -cr /Applications/CleanMac.app`

Precisa do macOS 14 (Sonoma) ou mais novo e não exige instalar mais nada. O app é universal (Apple
Silicon e Intel), mas **a versão Intel ainda não foi testada em um Mac Intel de verdade**; se você usar
um, relate o que acontecer.

### Conferir o download (opcional)
```
shasum -a 256 -c CleanMac-@VERSAO@.dmg.sha256
```
Soma esperada: `@SHA@`

### De onde vem
Compilado automaticamente pelo GitHub Actions a partir do commit `@COMMIT@`, com o motor `cmm` e o
app SwiftUI. Para compilar você mesmo, use `./criar-dmg.sh` (veja o README).
