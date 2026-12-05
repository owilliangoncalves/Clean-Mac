# CleanMac

**Português** · [English](README.en.md)

Limpador de Mac nativo e de código aberto. Ele encontra o que está ocupando espaço, mostra o que é
seguro apagar e move tudo para a Lixeira: nada some sem você ver antes, e dá para desfazer.

O projeto tem duas partes:

- **`cmm`**, o motor e a linha de comando, escritos em Rust.
- **`CleanMac.app`**, uma interface em SwiftUI que usa o `cmm` por baixo.


## O problema

Com o tempo, um Mac vai enchendo de coisas que você nunca decidiu guardar:

- caches de aplicativos e logs de falhas antigos;
- `DerivedData`, simuladores e arquivos do Xcode;
- backups velhos de iPhone e iPad;
- anexos baixados pelo Mail e arquivos esquecidos em Downloads;
- arquivos enormes parados há meses;
- modelos de IA locais (Ollama, LM Studio, Hugging Face), que pesam muitos GB cada;
- restos de apps que você já apagou: preferências, caches e dados que ficam para trás.

Limpar isso na mão é arriscado e cansativo. Não é óbvio o que é seguro apagar, arrastar um app para a
Lixeira deixa a maior parte dos arquivos dele no disco, e um `rm` no lugar errado não tem volta. Muitos
limpadores prontos são pagos e de código fechado, então você também não consegue conferir o que eles
fazem com os seus arquivos.

## Como o CleanMac resolve

1. **Encontra.** Analisa locais conhecidos, agrupados em categorias com um nível de risco:
   *seguro*, *revisar* ou *cuidado*.
2. **Mostra antes de apagar.** Você vê a lista, os tamanhos e o motivo de cada item, escolhe item a item
   o que sai e confirma. Só o que é seguro vem marcado por padrão.
3. **Apaga com rede de proteção.** Os arquivos vão para a Lixeira pelo Finder, então o **Colocar de
   volta** funciona. Caminhos perigosos (a pasta pessoal, `/System`, `~/Documents` e outros) são
   recusados pelo motor, e itens de risco pedem uma confirmação a mais.
4. **Pede privilégios só quando precisa.** A senha de administrador é solicitada apenas para itens de
   sistema e tarefas de manutenção, nunca para a limpeza comum.
5. **Respeita a sua privacidade.** O motor não usa a rede, não pede conta nem licença, e o código é
   aberto para você auditar.

### O que o app faz

| Seção | Para que serve |
| --- | --- |
| **Resumo** | Disco, "Análise inteligente" e um painel de limpeza, aplicativos e modelos de IA. |
| **Limpeza** | Caches, logs, Xcode, lixo de apps de IA, Mail, Downloads antigos, Lixeira e itens do sistema. |
| **Revisar** | Arquivos grandes e antigos, backups de iPhone, idiomas não usados e apps com código duplicado. Nada vem marcado. |
| **Aplicativos** | Lista com busca e filtro de apps sem uso, desinstalação com os arquivos relacionados e sobras de apps já removidos. Aceita arrastar um `.app` para a janela. |
| **Modelos de IA** | Lista e remove modelos do Ollama, LM Studio e Hugging Face, sem apagar dados compartilhados com outros modelos. |
| **Manutenção** | Limpar cache de DNS, reindexar o Spotlight, liberar RAM e snapshots do APFS, entre outras. |
| **Proteção** | Procura adware conhecido, itens de login suspeitos e extensões de navegador quebradas. Não é um antivírus. |

Também há um ícone na barra de menus com o espaço livre do disco.

## Instalação

Há três caminhos, conforme o que você precisa:

| Caminho | O que precisa ter instalado | Para quem |
| --- | --- | --- |
| [1. Baixar o `.dmg`](#1-baixar-o-dmg) | Nada | Quem só quer usar o app |
| [2. Compilar o `.dmg` no seu Mac](#2-compilar-o-dmg-no-seu-mac) | Xcode e Rust | Quem quer compilar ou auditar o app |
| [3. Só os comandos Rust](#3-só-os-comandos-rust-sem-o-app) | Rust | Quem prefere o terminal ou quer usar em scripts |

O app exige o macOS 14 (Sonoma) ou mais novo. A linha de comando foi testada com Rust 1.100 no macOS 27
(Apple Silicon).

### 1. Baixar o `.dmg`

1. Abra a página de [Releases](https://github.com/owilliangoncalves/Clean-Mac/releases) e baixe o
   `CleanMac-<versão>.dmg` da versão mais recente.
2. Abra o arquivo (dois cliques) e arraste o **CleanMac** para a pasta **Aplicativos**.
3. Na primeira abertura, o macOS bloqueia o app, porque ele **não é notarizado pela Apple** (isso exige
   uma conta de desenvolvedor paga). Clique com o botão direito no CleanMac, escolha **Abrir** e confirme
   em **Abrir**. Se preferir o Terminal:

   ```sh
   xattr -cr /Applications/CleanMac.app
   ```


O app é universal (Apple Silicon e Intel), mas a versão Intel ainda **não foi testada em um Mac Intel de
verdade**.

### 2. Compilar o `.dmg` no seu Mac

Você precisa do macOS 14+, do **Xcode completo** (pela App Store; as Command Line Tools sozinhas não
bastam, porque a interface usa macros do SwiftUI) e do **Rust** (<https://rustup.rs>). O script confere
tudo isso antes de começar e diz, em português, o que falta e como resolver.

```sh
./criar-dmg.sh              # verifica o Mac, compila e gera dist/CleanMac-<versão>.dmg
./criar-dmg.sh --verificar  # só confere o ambiente, sem compilar
./criar-dmg.sh --instalar   # além do DMG, copia o app para /Applications
```

Outras opções: `--sim` (responde "sim" a tudo), `--nao-abrir`, `--so-esta-arquitetura`, `--verbose` e
`--ajuda`. Se o alvo Intel do Rust faltar e o `rustup` existir, o script oferece instalá-lo, para o app
também funcionar em Macs Intel. Se a compilação falhar, ele mostra só as linhas de erro e guarda o
registro completo em `dist/compilacao.log`.

O app compilado no próprio Mac não tem o atributo de quarentena e **abre sem o aviso do Gatekeeper**
nessa máquina. Se você levar o `.dmg` para outro Mac, valem os passos do caminho 1.

Na primeira vez a compilação leva alguns minutos.

### 3. Só os comandos Rust (sem o app)

Você precisa do Rust (<https://rustup.rs>) e das Command Line Tools do macOS (`xcode-select --install`),
que fornecem o linker. Não precisa do Xcode.

```sh
cargo install --path . --locked     # instala o `cmm` em ~/.cargo/bin
cmm --version
```

Se preferir escolher onde fica o binário:

```sh
cargo build --release
install -m 755 target/release/cmm ~/.local/bin/cmm          # se ~/.local/bin estiver no PATH
sudo install -m 755 target/release/cmm /usr/local/bin/cmm   # ou para todo o sistema
```

Primeiros passos:

```sh
cmm status                 # espaço em disco e locais comuns de limpeza
cmm scan                   # categorias seguras por padrão; nada é alterado
cmm clean --dry-run        # mostra exatamente o que uma limpeza padrão faria
cmm clean                  # pergunta e então move a seleção padrão para a Lixeira
```

A limpeza padrão inclui a categoria `trash`, então confira a lista antes de confirmar. Para não esvaziar
a Lixeira, cite as categorias, por exemplo `cmm clean cache logs ai downloads mail`.

Uma passada mais ampla, que inclui caches e logs do sistema e backups de iOS:

```sh
cmm scan all
cmm clean all --yes                              # pula os itens que exigem sudo, com um aviso
sudo ./target/release/cmm clean system --yes     # limpa esses itens à parte
```

O `sudo` só é necessário para locais do sistema. O `cmm` descobre a pasta do usuário real por
`SUDO_USER`, então continua limpando `/Users/<você>` e não `/var/root`.

## Permissões do macOS

- **Acesso Total ao Disco.** Sem ele, a Lixeira, o Mail e alguns contêineres parecem vazios e a análise
  volta sem nada, mesmo havendo dados. O app avisa e leva você aos Ajustes do Sistema. Se usar o `cmm`
  no terminal, dê a permissão ao terminal. Depois de ativar, abra o app de novo.
- **Controlar o Finder.** É por ele que os itens vão para a Lixeira com o **Colocar de volta**. O macOS
  pergunta uma vez. Se você negar, os itens ainda vão para a Lixeira, mas sem o "Colocar de volta".
- **Senha de administrador.** Pedida só para itens de sistema (`system`, `languages`) e para as tarefas de
  manutenção.

## Referência da linha de comando

| Comando | Para que serve |
| --- | --- |
| `cmm scan [categorias]` | Analisa e lista o que pode ser liberado. Não altera nada. |
| `cmm clean [categorias]` | Analisa, confirma e remove. Move para a Lixeira por padrão. |
| `cmm status` | Uso do disco, locais comuns de limpeza e tamanho dos modelos. |
| `cmm large` | Acha arquivos grandes e antigos na sua pasta pessoal (ou em `--path`). |
| `cmm apps` | Lista os aplicativos instalados e seus tamanhos. |
| `cmm uninstall <app>` | Remove um app e seus caches, preferências, contêineres e auxiliares. |
| `cmm leftovers` | Acha arquivos cujo app dono não está mais instalado. |
| `cmm models [list]` | Lista os modelos de IA locais (Ollama, LM Studio, Hugging Face). |
| `cmm models remove <busca>` | Remove um modelo, preservando blobs usados por outros. |
| `cmm maintenance [tarefa]` | Roda tarefas de DNS, Spotlight, scripts periódicos, permissões, snapshots ou RAM. |
| `cmm protect` | Verificação heurística de adware, itens de login e extensões de navegador. |

Opções globais: `--json`, `--no-color`, `--help`, `--version`.

### Opções de `scan` e `clean`

```sh
cmm scan [CATEGORIA ...] [--all] [--downloads-older-days 30]
         [--downloads-min-size 10MB] [--large-min-size 500MB]
         [--large-older-days 180] [--large-limit 50] [--path DIR]
         [--xcode-archives] [--include-latest] [--include-simulators]
         [--keep-language IDIOMA ...]

cmm clean [CATEGORIA ...] [--yes] [--permanent] [--dry-run] [--force] [--only CAMINHO ...]
```

- `--yes` pula a confirmação. Sem ele, uma sessão não interativa é recusada.
- `--dry-run` analisa e mostra a seleção, sem alterar nada.
- `--permanent` apaga de vez, em vez de mover para a Lixeira.
- `--force` é exigido para itens de nível `caution` (arquivos e simuladores do Xcode, idiomas).
- `--only CAMINHO` (repetível) limpa só os caminhos listados pela análise. Qualquer caminho que a análise
  não listou é ignorado, então não dá para remover algo fora do que foi mostrado.
- `--include-latest` inclui o backup de iOS mais recente de cada aparelho; sem ele, esse backup é mantido.
- `--xcode-archives` e `--include-simulators` liberam dados do Xcode de maior risco.

Há dois usos de "all": a **opção** `--all` mostra todas as linhas em vez das 12 primeiras por grupo, e a
**categoria** `all` seleciona as categorias padrão mais `system` e `backups`. Para ver tudo,
use os dois: `cmm scan all --all`.

Atalhos de categoria:

| Atalho | Equivale a |
| --- | --- |
| *(nenhum)* | Seleção padrão: cache, logs, xcode, ai, mail, trash, downloads, quarantine, broken |
| `all` | Seleção padrão + system + backups |
| `everything` | Todas as categorias de análise, inclusive models, large, languages, binaries |
| `junk` | cache, logs, xcode, backups, quarantine, broken |

`cmm clean everything` é aceito, mas **pula modelos locais e binários universais**, com um aviso. Modelos
se limpam com `cmm models remove`; binários universais são só listagem. Idiomas ainda exigem `--force`.

### Categorias

| Categoria | O que analisa | Padrão | Risco |
| --- | --- | --- | --- |
| `cache` | Filhos de `~/Library/Caches`, exceto CloudKit/CloudDocs/bird/iconservices/HomeKit/FamilyCircle | sim | seguro |
| `logs` | `~/Library/Logs`, `DiagnosticReports`, `CrashReporter` | sim | seguro |
| `system` | `/Library/Caches`, `/Library/Logs` e arquivos de `/private/var/log` com mais de 7 dias | com `all` | seguro, **apagado de vez**, root |
| `xcode` | DerivedData, DeviceSupport, DocumentationCache, Previews, caches do CoreSimulator | sim | seguro |
| `backups` | Backups de dispositivos iOS; o mais recente de cada um é mantido | com `all` | revisar |
| `ai` | Caches e logs de Electron/navegador de Claude, Codex, Cursor, Gemini, Antigravity; versões antigas das CLIs | sim | seguro/revisar |
| `models` | Pastas de modelos do Ollama, LM Studio e Hugging Face | só análise | revisar |
| `mail` | `~/Library/Containers/com.apple.mail/.../Mail Downloads` | sim | revisar |
| `trash` | `~/.Trash`, Lixeira de volumes montados, Lixeira do iCloud Drive | sim | **permanente** |
| `downloads` | Arquivos com ≥ 10 MB e ≥ 30 dias, agrupados em instaladores/compactados/outros | sim | revisar |
| `large` | Arquivos com ≥ 500 MB e ≥ 180 dias; também por `cmm large` | `everything` | revisar |
| `quarantine` | `com.apple.LaunchServices.QuarantineEventsV2` (histórico de downloads do Gatekeeper) | sim | seguro |
| `broken` | Plists de inicialização que apontam para programas inexistentes; preferências ilegíveis | sim | revisar/cuidado |
| `languages` | Arquivos `.lproj` de idiomas não usados dentro de apps em `/Applications` | opcional | **cuidado**, root |
| `binaries` | Executáveis universais (arm64 + x86_64) | só listagem | **cuidado** |
| `leftovers` | Entradas com formato de bundle ID em Caches, Application Support, Preferences e Containers sem app instalado | só quando pedida (`cmm scan leftovers` ou `cmm leftovers`) | revisar |

Observações:

- Itens que já estão numa Lixeira são apagados de vez, mesmo sem `--permanent`: é a única forma de
  recuperar o espaço deles.
- Os itens de `system` são apagados de vez. São caches e logs do root que o macOS recria, e na sua Lixeira
  só sairiam com senha e não liberariam espaço.
- Remover idiomas e afinar binários universais mexem em apps assinados e podem quebrar a assinatura. O
  `cmm` só *lista* os binários universais, porque remover o executável inteiro quebraria o app.
- Caches e logs do sistema se regeneram, mas o primeiro uso depois da limpeza pode ficar mais lento.

### Arquivos grandes e antigos

```sh
cmm large                                  # ≥ 500 MB, ≥ 180 dias, pasta pessoal
cmm large --min-size 1GB --older-than 365
cmm large --path ~/Movies --min-size 200MB --older-than 30
cmm large --path ~/Downloads --min-size 1GB --clean --dry-run
cmm large --path ~/Downloads --min-size 1GB --clean --yes
```

O `large` lista todos os resultados (até `--limit`, padrão 50) e aceita as mesmas opções de limpeza.

### Aplicativos e desinstalação

```sh
cmm apps
cmm apps --unused --unused-days 180
cmm apps --system
cmm uninstall "Algum App" --dry-run
cmm uninstall com.exemplo.algumapp --yes
cmm uninstall "Algum App" --yes --quit --keep-leftovers
cmm uninstall "Algum App" --yes --only "/Applications/Algum App.app" --only "$HOME/Library/Caches/com.exemplo.algumapp"
```

O `uninstall` encontra o app por nome, bundle identifier ou caminho e procura arquivos relacionados em
Application Support, Caches, Preferences, Saved Application State, Cookies, Containers, HTTPStorages,
WebKit, logs, relatórios de falha, Launch Agents/Daemons, Group Containers, auxiliares privilegiados e
pastas de plug-ins de áudio. Apps do sistema são recusados. Com `--only`, só os caminhos listados saem.

`--quit` encerra o app antes, mas só se ele estiver rodando: um app fechado não é aberto de propósito.

O `leftovers` é uma busca heurística de órfãos. Revise antes de limpar: auxiliares e apps instalados fora
de `/Applications` podem gerar falsos positivos.

```sh
cmm leftovers
cmm leftovers --clean --dry-run
cmm leftovers --clean --yes
```

### Modelos de IA locais

```sh
cmm models
cmm models remove llama3 --yes
cmm models remove "gemma"                 # pede confirmação
cmm models remove --all --yes             # remove todas as pastas de modelos
```

Pastas analisadas:

- `~/.ollama/models`: manifestos e blobs endereçados por conteúdo;
- `~/.lmstudio/models`, `~/.cache/lm-studio`: pesos GGUF/safetensors/ONNX com ≥ 50 MB;
- `~/.cache/huggingface/hub`: diretórios `models--*` com blobs compartilhados por links simbólicos.

A remoção entende o formato de cada pasta:

- Ollama: remove o manifesto e só os blobs que nenhum outro modelo usa.
- Hugging Face: remove a pasta do modelo e depois só os blobs que nenhum outro modelo em cache usa.
- LM Studio: remove o arquivo de pesos encontrado.
- Se a busca for um caminho exato listado por `cmm models`, ele vale mais do que nomes parecidos (por
  exemplo `models--x--foo` e `models--x--foo-bar`).
- `--all` remove as pastas de armazenamento inteiras: é o martelo maior.
- Os modelos vão para a Lixeira, salvo com `--permanent`; para usá-los de novo é preciso baixá-los.

`clean models` e `clean everything` nunca apagam modelos sem você pedir.

### Manutenção

```sh
cmm maintenance                           # lista as tarefas
cmm maintenance dns --yes
cmm maintenance spotlight --yes
cmm maintenance periodic --yes
cmm maintenance permissions --yes
cmm maintenance purgeable --size 5GB --yes
cmm maintenance ram --yes
cmm maintenance weekly --yes
```

| Tarefa | O que executa |
| --- | --- |
| `dns` | `dscacheutil -flushcache` + HUP no `mDNSResponder` (sudo) |
| `spotlight` | `mdutil -E /` (sudo, reindexa o volume) |
| `periodic` | scripts diários, semanais e mensais do macOS (sudo) |
| `permissions` | `diskutil resetUserPermissions / <uid>` (sudo), para o usuário que chamou |
| `purgeable` | lista os snapshots locais do APFS e roda `tmutil thinlocalsnapshots` (sudo) |
| `ram` | `purge` (sudo) |
| `weekly` | scripts periódicos + limpeza de DNS |

As tarefas chamam as ferramentas do sistema pelo nome, pelo `PATH`, nunca por um shell, e nunca baixam
código. Com `--json`, `cmm --json maintenance` lista as tarefas e `cmm --json maintenance <tarefa> --yes`
devolve o resultado de cada passo; os passos que exigem root, quando o `cmm` não é root, vêm marcados como
ignorados em vez de pedir senha.

### Verificação de proteção

```sh
cmm protect
cmm protect --deep
```

Isto **não** é um antivírus. Ele relata:

- nomes de apps que batem com uma lista de famílias de adware/PUP conhecidas;
- itens de inicialização com nomes típicos de adware, definições vazias, programas inexistentes ou
  programas rodando de `/tmp`, `~/Downloads` ou `/Users/Shared`;
- manifestos de mensagens nativas de Chrome/Chromium/Edge/Firefox cujo executável não existe ou cujo JSON
  é inválido;
- com `--deep`, apps que o `codesign` não consegue validar ou que têm assinatura ad-hoc.

Não usa Moonlock, YARA nem nenhuma base de assinaturas, e um relatório limpo não prova que o Mac está livre
de malware. Ele relata; não remove.

## Modelo de segurança

1. **Nada acontece sem uma seleção e uma confirmação.** `scan` só lê. `clean` pergunta, a menos que se use
   `--yes`, e recusa execuções não interativas sem ele.
2. **Lixeira primeiro.** Os itens vão para a Lixeira pelo Finder, em lotes, para o **Colocar de volta**
   funcionar. Se o Finder recusar, ou se o `cmm` rodar como root, usa-se `rename` para `~/.Trash` (ou
   `/Volumes/<volume>/.Trashes/<uid>` em outro volume), e a ação aparece como "Put Back unavailable".
   `--permanent` usa `remove_file`/`remove_dir_all`.
3. **Guardas de caminho.** A remoção exige um caminho absoluto com pelo menos três componentes, rejeita
   `..`, resolve um pai que seja link simbólico e recusa raízes exatas como `/`, `/System`, `/usr`,
   `/private/var`, a pasta pessoal, `~/Documents`, `~/Downloads` e `~/Library`, além de prefixos do
   sistema como `/System/`, `/usr/`, `/private/var/db/`, `/private/var/vm/` e `/private/var/folders/`.
   Raízes de volumes montados também são recusadas. As guardas rodam antes de qualquer chamada ao Finder.
4. **Portões de risco.** Itens `caution` exigem `--force`; o backup de iOS mais recente de cada aparelho é
   protegido, a menos que se use `--include-latest`.
5. **O conteúdo da Lixeira é permanente.** Limpar a categoria `trash` apaga o que já está nela, apesar do
   padrão de "Lixeira primeiro".
6. **Dados compartilhados de modelos são preservados.** Blobs do Ollama e do Hugging Face que outro modelo
   usa ficam onde estão.
7. **Sem remoção implícita de modelos ou binários.** `clean models` é recusado; binários universais são só
   listagem; `clean everything` pula os dois, com um aviso.
8. **Root só onde é preciso.** Locais do sistema são marcados como `root` e exigem `sudo`; todo o resto roda
   como o usuário que chamou.
9. **Sem rede.** O binário não tem cliente HTTP e não fala com nenhum serviço.

Códigos de saída: `0` em caso de sucesso e `1` em caso de erro ou se alguma remoção falhar.

## Saída JSON

`--json` vale globalmente (antes ou depois do subcomando):

```sh
cmm --json status
cmm --json scan cache
cmm scan ai --json
cmm --json clean cache --dry-run
cmm --json models
cmm --json uninstall "Algum App" --yes
cmm --json maintenance
```

O JSON de análise traz `generated_at`, `total_size`, `items` (group, path, size, risk, needs_root, note) e
`warnings`. Os comandos que analisam e limpam (`large --clean`, `leftovers --clean`, `uninstall`) emitem um
objeto com as chaves `scan` e `clean`; já o `clean` emite só o objeto de limpeza. Esse objeto traz
`freed`, `skipped_latest`, `skipped_root` e `results` por item; uma simulação (`--dry-run`) devolve
resultados com `"action": "would remove"` e `freed: 0`.

Execuções destrutivas em JSON exigem `--yes`: o `cmm` não pergunta no meio de um fluxo JSON.

## Variáveis de ambiente

| Variável | Efeito |
| --- | --- |
| `CMM_TRASH_DIR` | Troca o destino da Lixeira. Serve para testes e execuções isoladas; as guardas de caminho continuam valendo. Com ela definida, o Finder não é usado. |
| `CMM_NO_FINDER` | Desliga o uso do Finder: os itens vão para a Lixeira por `rename`. |
| `SUDO_USER` / `SUDO_UID` | Usadas automaticamente sob `sudo` para achar a pasta e o uid do usuário real. |
| `HOME` | Pasta pessoal de reserva quando `SUDO_USER` não existe. |

## Limitações

- **Só macOS.** Caminhos, plists, `codesign`, `mdutil`, `tmutil` e a semântica do APFS são específicos da
  plataforma.
- **App não notarizado.** Sem uma conta de desenvolvedor, o `.dmg` baixado pede a abertura pelo botão
  direito e a elevação de administrador usa o diálogo de senha, não um helper assinado.
- **Intel não testado.** O app é universal, mas nunca foi aberto num Mac Intel de verdade.
- **TCC / Acesso Total ao Disco.** `~/.Trash`, os contêineres do Mail e alguns contêineres de apps são
  protegidos; sem a permissão, essas análises podem voltar vazias mesmo havendo dados.
- **Sem limpeza de nuvem.** Não há módulos para Dropbox, Google Drive, Gmail ou Outlook; o `cmm` só olha
  arquivos locais e os downloads do Mail.
- **Sobras de apps são heurísticas.** A correspondência por bundle identifier pode perder auxiliares ou
  marcar dados de apps instalados em outro lugar.
- **Sem remoção de malware nem base de assinaturas.** `protect` é um relatório de triagem.
- **Pacotes assinados.** Remover idiomas pode quebrar assinaturas; binários universais não são alterados.
- **Sem agendador, notificações, extensão do Finder ou atualizador.**
- **Moves entre volumes** para a Lixeira podem falhar com `EXDEV`; rode de novo com `--permanent` para
  arquivos em outro volume quando não houver um diretório `.Trashes`.

## Desenvolvimento

```
src/                  motor e CLI (Rust): scanners, limpeza, apps, modelos, manutenção, proteção
app/Sources/CleanMac/ interface (SwiftUI) que chama o `cmm` com `--json`
app/Tests/            testes do app
app/icon/             ícone do app (AppIcon.icon) e o gerador dos ícones internos (tool/)
criar-dmg.sh          cria o instalador no seu Mac
.github/workflows/    automação que gera o DMG e a Release
```

### Testes

```sh
cargo test --release                                  # motor (Rust)

./app/icon/make-glyphs.sh                             # uma vez, num clone novo (gera os ícones internos)
cd app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test    # app (Swift)
```

Os testes do motor cobrem a rejeição de caminhos perigosos, caminhos filhos seguros, remoção permanente e
mover para a Lixeira (usando `CMM_TRASH_DIR`, então a Lixeira de verdade nunca é tocada). Sem os ícones
gerados, os testes de ícones são pulados e o app usa símbolos do sistema.

Uma verificação ao vivo, inteira dentro do projeto:

```sh
mkdir -p target/cmm-live/data target/cmm-live/trash
dd if=/dev/zero of=target/cmm-live/data/sample.bin bs=1m count=3
CMM_TRASH_DIR="$PWD/target/cmm-live/trash" \
  ./target/release/cmm large --path target/cmm-live/data \
  --min-size 1MB --older-than 0 --clean --yes
```

### Compilar o app à mão

```sh
./app/build-app.sh   # compila o cmm e o app (universal se o alvo x86_64 do Rust estiver instalado)
./app/build-dmg.sh   # idem, e empacota build/CleanMac.dmg
rustup target add x86_64-apple-darwin   # uma vez, para a fatia Intel
```

O ícone do app é um pacote do Icon Composer, `app/icon/AppIcon.icon` (fundo azul chapado e uma vassoura em
gravura, desenhada por `app/icon/make-icon.sh`). O `build-app.sh` o compila com o `actool`; o macOS
recente exige esse formato, senão encolhe o ícone dentro de uma placa cinza. Os 90 ícones internos
(`app/icon/glyphs`) são **gerados, não versionados**: o `build-app.sh` os gera quando faltam ou quando o
gerador (`app/icon/tool`) muda.

### Publicar uma versão

Ajuste `version` no `Cargo.toml` e envie uma tag que bata com ela:

```sh
git tag vX.Y.Z && git push origin vX.Y.Z
```

O workflow **Gerar DMG** (`.github/workflows/dmg.yml`, num servidor `macos-26` do GitHub) roda os testes de
Rust e de Swift, gera o DMG universal e cria um **rascunho** de Release com o DMG e a soma SHA-256. Você
revisa o rascunho no GitHub e clica em **Publish**. Se a tag não bater com o `Cargo.toml`, a execução
falha. Pull requests que mexem nos scripts de build ou no workflow, e execuções manuais, só geram o DMG
como artefato: nada é publicado.
