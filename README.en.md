# CleanMac

[Português](README.md) · **English**

A native, open-source cleaner for macOS. It finds what is taking up space, shows you what is safe to
delete, and moves everything to the Trash: nothing disappears without you seeing it first, and you can
undo it.

The project has two parts:

- **`cmm`**, the engine and command line, written in Rust.
- **`CleanMac.app`**, a SwiftUI interface that drives `cmm` under the hood.

> The app's interface and the messages of `criar-dmg.sh` are currently in **Portuguese**. The engine
> (`cmm`) and this documentation use English terms for commands, flags and categories.

## The problem

Over time a Mac fills up with things you never decided to keep:

- app caches and old crash logs;
- Xcode `DerivedData`, simulators and archives;
- old iPhone and iPad backups;
- attachments downloaded by Mail and forgotten files in Downloads;
- huge files that have sat untouched for months;
- local AI models (Ollama, LM Studio, Hugging Face), each weighing many GB;
- leftovers of apps you already deleted: preferences, caches and data that stay behind.

Cleaning this by hand is risky and tiring. It is not obvious what is safe to delete, dragging an app to
the Trash leaves most of its files on disk, and an `rm` in the wrong place cannot be undone. Many
ready-made cleaners are paid and closed source, so you also cannot check what they do with your files.

## How CleanMac solves it

1. **It finds.** It scans known locations, grouped into categories with a risk level: *safe*, *review*
   or *caution*.
2. **It shows before deleting.** You see the list, the sizes and the reason for each item, choose item by
   item what goes, and confirm. Only what is safe comes pre-selected.
3. **It deletes with a safety net.** Files go to the Trash through Finder, so **Put Back** works.
   Dangerous paths (your home folder, `/System`, `~/Documents` and others) are refused by the engine, and
   risky items ask for an extra confirmation.
4. **It asks for privileges only when needed.** The administrator password is requested only for system
   items and maintenance tasks, never for ordinary cleaning.
5. **It respects your privacy.** The engine uses no network, asks for no account or license, and the
   code is open for you to audit.

### What the app does

| Section | What it is for |
| --- | --- |
| **Resumo** (Overview) | Disk usage, "smart scan" and a dashboard of cleanup, apps and AI models. |
| **Limpeza** (Cleanup) | Caches, logs, Xcode, AI-app junk, Mail, old Downloads, Trash and system items. |
| **Revisar** (Review) | Large old files, iPhone backups, unused languages and apps with duplicated code. Nothing is pre-selected. |
| **Aplicativos** (Apps) | A searchable list with an "unused apps" filter, uninstall with related files, and leftovers of apps already removed. Drag a `.app` onto the window to uninstall it. |
| **Modelos de IA** (AI models) | Lists and removes Ollama, LM Studio and Hugging Face models, without deleting data shared with other models. |
| **Manutenção** (Maintenance) | Flush the DNS cache, reindex Spotlight, free RAM and APFS snapshots, among others. |
| **Proteção** (Protection) | Looks for known adware, suspicious login items and broken browser extensions. It is not an antivirus. |

There is also a menu bar item showing the free disk space.

## Installation

There are three paths, depending on what you need:

| Path | What must be installed | For whom |
| --- | --- | --- |
| [1. Download the `.dmg`](#1-download-the-dmg) | Nothing | Anyone who just wants to use the app |
| [2. Build the `.dmg` on your Mac](#2-build-the-dmg-on-your-mac) | Xcode and Rust | Anyone who wants to build or audit the app |
| [3. Rust commands only](#3-rust-commands-only-no-app) | Rust | Anyone who prefers the terminal or wants scripting |

The app requires macOS 14 (Sonoma) or newer. The command line was tested with Rust 1.100 on macOS 27
(Apple Silicon).

### 1. Download the `.dmg`

1. Open the [Releases](https://github.com/owilliangoncalves/Clean-Mac/releases) page and download
   `CleanMac-<version>.dmg` from the latest version.
2. Open the file (double-click) and drag **CleanMac** to the **Applications** folder.
3. On first launch macOS blocks the app, because it is **not notarized by Apple** (that requires a paid
   developer account). Right-click CleanMac, choose **Open** and confirm with **Open**. If you prefer
   the Terminal:

   ```sh
   xattr -cr /Applications/CleanMac.app
   ```

The app is universal (Apple Silicon and Intel), but the Intel version has **not been tested on a real
Intel Mac**.

### 2. Build the `.dmg` on your Mac

You need macOS 14+, the **full Xcode** (from the App Store; the Command Line Tools alone are not enough,
because the interface uses SwiftUI macros) and **Rust** (<https://rustup.rs>). The script checks all of
this before starting and tells you, in plain language, what is missing and how to get it.

```sh
./criar-dmg.sh              # checks the Mac, builds and writes dist/CleanMac-<version>.dmg
./criar-dmg.sh --verificar  # only checks the environment, builds nothing
./criar-dmg.sh --instalar   # besides the DMG, copies the app to /Applications
```

Other options: `--sim` (answer "yes" to everything), `--nao-abrir` (do not open the DMG),
`--so-esta-arquitetura` (this Mac's architecture only), `--verbose` and `--ajuda` (help). If the Intel
Rust target is missing and `rustup` exists, the script offers to install it so the app also runs on Intel
Macs. If the build fails it shows only the error lines and keeps the full log in `dist/compilacao.log`.

An app built on your own Mac has no quarantine attribute and **opens without the Gatekeeper warning** on
that machine. If you carry the `.dmg` to another Mac, the steps of path 1 apply.

The first build takes a few minutes. The in-app icons are generated in this step and are only
regenerated if they are missing or the generator changes.

### 3. Rust commands only (no app)

You need Rust (<https://rustup.rs>) and the macOS Command Line Tools (`xcode-select --install`), which
provide the linker. You do not need Xcode.

```sh
cargo install --path . --locked     # installs `cmm` into ~/.cargo/bin
cmm --version
```

If you would rather choose where the binary goes:

```sh
cargo build --release
install -m 755 target/release/cmm ~/.local/bin/cmm          # if ~/.local/bin is on your PATH
sudo install -m 755 target/release/cmm /usr/local/bin/cmm   # or system-wide
```

First steps:

```sh
cmm status                 # disk space and common cleanup locations
cmm scan                   # safe categories by default; nothing is changed
cmm clean --dry-run        # shows exactly what a default clean would do
cmm clean                  # asks, then moves the default selection to the Trash
```

The default clean includes the `trash` category, so review the list before confirming. To avoid emptying
the Trash, name the categories, for example `cmm clean cache logs ai downloads mail`.

A broader pass that also includes system caches/logs and iOS backups:

```sh
cmm scan all
cmm clean all --yes                              # skips sudo-only items, with a notice
sudo ./target/release/cmm clean system --yes     # clean those separately
```

`sudo` is only needed for system locations. `cmm` resolves the real user's home from `SUDO_USER`, so it
still cleans `/Users/<you>` rather than `/var/root`.

## macOS permissions

- **Full Disk Access.** Without it the Trash, Mail and some containers look empty, and a scan comes back
  with nothing even when data exists. The app warns you and takes you to System Settings. If you use `cmm`
  in a terminal, grant the permission to the terminal. After enabling it, reopen the app.
- **Controlling Finder.** This is how items reach the Trash with **Put Back**. macOS asks once. If you
  deny it, items still go to the Trash, just without "Put Back".
- **Administrator password.** Requested only for system items (`system`, `languages`) and for the
  maintenance tasks.

## Command line reference

| Command | What it is for |
| --- | --- |
| `cmm scan [categories]` | Scan and list what can be reclaimed. Changes nothing. |
| `cmm clean [categories]` | Scan, confirm, then remove. Moves to the Trash by default. |
| `cmm status` | Disk usage, common cleanup locations and the size of model stores. |
| `cmm large` | Find large and old files under your home (or `--path`). |
| `cmm apps` | List installed applications and their sizes. |
| `cmm uninstall <app>` | Remove an app plus its caches, preferences, containers and helpers. |
| `cmm leftovers` | Find files whose owning app is no longer installed. |
| `cmm models [list]` | List local AI models (Ollama, LM Studio, Hugging Face). |
| `cmm models remove <query>` | Remove a model, preserving blobs used by others. |
| `cmm maintenance [task]` | Run DNS, Spotlight, periodic scripts, permissions, snapshot or RAM tasks. |
| `cmm protect` | Heuristic check for adware, login items and browser extensions. |

Global flags: `--json`, `--no-color`, `--help`, `--version`.

### `scan` and `clean` flags

```sh
cmm scan [CATEGORY ...] [--all] [--downloads-older-days 30]
         [--downloads-min-size 10MB] [--large-min-size 500MB]
         [--large-older-days 180] [--large-limit 50] [--path DIR]
         [--xcode-archives] [--include-latest] [--include-simulators]
         [--keep-language LANG ...]

cmm clean [CATEGORY ...] [--yes] [--permanent] [--dry-run] [--force] [--only PATH ...]
```

- `--yes` skips the confirmation prompt. Without it, a non-interactive session is refused.
- `--dry-run` scans and prints the selection, but changes nothing.
- `--permanent` deletes instead of moving to the Trash.
- `--force` is required for `caution`-level items (Xcode archives, simulators, language files).
- `--only PATH` (repeatable) cleans only the paths the scan listed. Any path the scan did not list is
  ignored, so it is impossible to remove something outside what was shown.
- `--include-latest` includes the newest iOS backup of each device; otherwise it is kept.
- `--xcode-archives` and `--include-simulators` opt into higher-risk Xcode data.

There are two uses of "all": the **flag** `--all` shows every item row instead of the first 12 per group,
and the **category** `all` selects the default categories plus `system` and `backups`. To see everything
use both: `cmm scan all --all`.

Category shortcuts:

| Shortcut | Expands to |
| --- | --- |
| *(none)* | Default selection: cache, logs, xcode, ai, mail, trash, downloads, quarantine, broken |
| `all` | Default selection + system + backups |
| `everything` | Every scan category, including models, large, languages, binaries |
| `junk` | cache, logs, xcode, backups, quarantine, broken |

`cmm clean everything` is accepted but **skips local models and universal binaries**, with a notice.
Models are cleaned with `cmm models remove`; universal binaries are listing-only. Languages still require
`--force`.

### Categories

| Category | What it scans | Default | Risk |
| --- | --- | --- | --- |
| `cache` | Children of `~/Library/Caches`, excluding CloudKit/CloudDocs/bird/iconservices/HomeKit/FamilyCircle | yes | safe |
| `logs` | `~/Library/Logs`, `DiagnosticReports`, `CrashReporter` | yes | safe |
| `system` | `/Library/Caches`, `/Library/Logs` and `/private/var/log` files older than 7 days | with `all` | safe, **deleted permanently**, root |
| `xcode` | DerivedData, DeviceSupport, DocumentationCache, Previews, CoreSimulator caches | yes | safe |
| `backups` | iOS device backups; the newest per device is kept | with `all` | review |
| `ai` | Electron/browser caches and logs of Claude, Codex, Cursor, Gemini, Antigravity; stale CLI versions | yes | safe/review |
| `models` | Ollama, LM Studio and Hugging Face model stores | scan only | review |
| `mail` | `~/Library/Containers/com.apple.mail/.../Mail Downloads` | yes | review |
| `trash` | `~/.Trash`, mounted-volume Trash, iCloud Drive Trash | yes | **permanent** |
| `downloads` | Files ≥ 10 MB and ≥ 30 days old, grouped as installers/archives/other | yes | review |
| `large` | Files ≥ 500 MB and ≥ 180 days old; also via `cmm large` | `everything` | review |
| `quarantine` | `com.apple.LaunchServices.QuarantineEventsV2` (Gatekeeper download history) | yes | safe |
| `broken` | Launch plists pointing at missing programs; unreadable preference plists | yes | review/caution |
| `languages` | Non-current `.lproj` files inside `/Applications` bundles | opt-in | **caution**, root |
| `binaries` | Universal (arm64 + x86_64) app executables | listing only | **caution** |
| `leftovers` | Bundle-identifier-shaped entries in Caches, Application Support, Preferences and Containers with no installed app | only when asked (`cmm scan leftovers` or `cmm leftovers`) | review |

Notes:

- Items already inside a Trash bin are deleted permanently even without `--permanent`. This is the only
  way to reclaim their space.
- `system` items are deleted permanently. They are root-owned caches and logs that macOS recreates, and
  in your Trash they would only be removable with a password and would not free the space.
- Language removal and universal-binary thinning modify signed app bundles and can break code signatures.
  `cmm` only *lists* universal binaries, because removing the whole executable would break the app.
- System caches and logs are regenerable, but the first use after cleaning may be slower.

### Large and old files

```sh
cmm large                                  # ≥ 500 MB, ≥ 180 days, home directory
cmm large --min-size 1GB --older-than 365
cmm large --path ~/Movies --min-size 200MB --older-than 30
cmm large --path ~/Downloads --min-size 1GB --clean --dry-run
cmm large --path ~/Downloads --min-size 1GB --clean --yes
```

`large` prints every match (up to `--limit`, default 50) and supports the same clean flags.

### Applications and uninstall

```sh
cmm apps
cmm apps --unused --unused-days 180
cmm apps --system
cmm uninstall "Some App" --dry-run
cmm uninstall com.example.someapp --yes
cmm uninstall "Some App" --yes --quit --keep-leftovers
cmm uninstall "Some App" --yes --only "/Applications/Some App.app" --only "$HOME/Library/Caches/com.example.someapp"
```

`uninstall` resolves an app by name, bundle identifier or path, then looks for related files in
Application Support, Caches, Preferences, Saved Application State, Cookies, Containers, HTTPStorages,
WebKit, logs, crash reports, Launch Agents/Daemons, Group Containers, privileged helpers and audio
plug-in folders. System applications are refused. With `--only`, just the listed paths go.

`--quit` quits the app first, but only if it is running: a closed app is not launched on purpose.

`leftovers` is a heuristic orphan scan. Review before cleaning: helpers and apps installed outside
`/Applications` can produce false positives.

```sh
cmm leftovers
cmm leftovers --clean --dry-run
cmm leftovers --clean --yes
```

### Local AI models

```sh
cmm models
cmm models remove llama3 --yes
cmm models remove "gemma"                 # prompts for confirmation
cmm models remove --all --yes             # removes every model store
```

Supported stores:

- `~/.ollama/models`: manifests plus content-addressed blobs;
- `~/.lmstudio/models`, `~/.cache/lm-studio`: GGUF/safetensors/ONNX weights ≥ 50 MB;
- `~/.cache/huggingface/hub`: `models--*` directories with symlinked shared blobs.

Removal is model-aware:

- Ollama: removes the manifest and only the blobs no other model references.
- Hugging Face: removes the model directory, then only the blobs no other cached model references.
- LM Studio: removes the matched weight file.
- If the query is an exact path listed by `cmm models`, it wins over similar names (for example
  `models--x--foo` and `models--x--foo-bar`).
- `--all` removes the entire store directories: the largest hammer.
- Models are moved to the Trash unless `--permanent` is given; re-downloading is required to use them.

`clean models` and `clean everything` never delete models implicitly.

### Maintenance

```sh
cmm maintenance                           # list tasks
cmm maintenance dns --yes
cmm maintenance spotlight --yes
cmm maintenance periodic --yes
cmm maintenance permissions --yes
cmm maintenance purgeable --size 5GB --yes
cmm maintenance ram --yes
cmm maintenance weekly --yes
```

| Task | Runs |
| --- | --- |
| `dns` | `dscacheutil -flushcache` + HUP `mDNSResponder` (sudo) |
| `spotlight` | `mdutil -E /` (sudo, reindexes the volume) |
| `periodic` | macOS daily/weekly/monthly scripts (sudo) |
| `permissions` | `diskutil resetUserPermissions / <uid>` (sudo), for the user who invoked it |
| `purgeable` | lists local APFS snapshots, then `tmutil thinlocalsnapshots` (sudo) |
| `ram` | `purge` (sudo) |
| `weekly` | periodic scripts + DNS flush |

Tasks call system tools by name through `PATH` (never through a shell) and never fetch code. With
`--json`, `cmm --json maintenance` lists the tasks and `cmm --json maintenance <task> --yes` returns the
result of each step; steps that need root, when `cmm` is not root, come back marked as skipped instead of
prompting for a password.

### Protection check

```sh
cmm protect
cmm protect --deep
```

This is **not** a malware scanner. It reports:

- app names matching a list of known adware/PUP families;
- launch items with adware-like names, empty definitions, missing programs, or programs running from
  `/tmp`, `~/Downloads` or `/Users/Shared`;
- Chrome/Chromium/Edge/Firefox native-messaging manifests whose host executable is missing or whose JSON
  is invalid;
- with `--deep`, apps that `codesign` cannot validate or that are ad-hoc signed.

It does not use Moonlock, YARA or any signature database, and a clean report does not prove a Mac is
malware-free. It reports; it does not remove.

## Safety model

1. **Nothing happens without a selection and confirmation.** `scan` is read-only; `clean` prompts unless
   `--yes` is given and refuses non-interactive runs otherwise.
2. **Trash first.** Items go to the Trash through Finder, in batches, so **Put Back** works. If Finder
   refuses, or if `cmm` runs as root, `rename` into `~/.Trash` (or `/Volumes/<volume>/.Trashes/<uid>` for
   another volume) is used, and the action is reported as "Put Back unavailable". `--permanent` opts into
   `remove_file`/`remove_dir_all`.
3. **Path guards.** Removal requires an absolute path at least three components deep, rejects `..`,
   canonicalizes a symlinked parent, and refuses exact roots such as `/`, `/System`, `/usr`,
   `/private/var`, the home folder, `~/Documents`, `~/Downloads` and `~/Library`, plus system prefixes
   including `/System/`, `/usr/`, `/private/var/db/`, `/private/var/vm/` and `/private/var/folders/`.
   Mounted volume roots are refused. The guards run before any call to Finder.
4. **Risk gates.** `caution` items require `--force`; the newest iOS backup per device is protected unless
   `--include-latest` is used.
5. **Trash contents are permanent.** Cleaning the `trash` category deletes what is already in the Trash,
   regardless of the Trash-first default.
6. **Shared model data is preserved.** Ollama/Hugging Face blobs referenced by another model are left in
   place.
7. **No implicit model or binary deletion.** `clean models` is rejected; universal binaries are
   listing-only; `clean everything` skips both with a notice.
8. **Root only where required.** System locations are marked `root` and need `sudo`; all other operations
   run as the invoking user.
9. **No network.** The binary has no HTTP client and does not contact any service.

Exit codes: `0` on success, `1` on error or if any removal failed.

## JSON output

`--json` works globally (before or after the subcommand):

```sh
cmm --json status
cmm --json scan cache
cmm scan ai --json
cmm --json clean cache --dry-run
cmm --json models
cmm --json uninstall "Some App" --yes
cmm --json maintenance
```

Scan JSON contains `generated_at`, `total_size`, `items` (group, path, size, risk, needs_root, note) and
`warnings`. Commands that both scan and clean (`large --clean`, `leftovers --clean`, `uninstall`) emit one
object with `scan` and `clean` keys, while `clean` emits just the clean object. That object contains
`freed`, `skipped_latest`, `skipped_root` and per-item `results`; a dry run reports preview results with
`"action": "would remove"` and `freed: 0`.

Destructive JSON runs require `--yes`: `cmm` refuses to prompt into a JSON stream.

## Environment

| Variable | Effect |
| --- | --- |
| `CMM_TRASH_DIR` | Override the Trash destination. Intended for tests and isolated runs; path guards still apply. When set, Finder is not used. |
| `CMM_NO_FINDER` | Turn off the use of Finder: items go to the Trash by `rename`. |
| `SUDO_USER` / `SUDO_UID` | Used automatically under `sudo` to resolve the real home and uid. |
| `HOME` | Fallback home directory when `SUDO_USER` is unavailable. |

## Limitations

- **macOS only.** Paths, plists, `codesign`, `mdutil`, `tmutil` and APFS semantics are platform-specific.
- **App not notarized.** Without a developer account, the downloaded `.dmg` needs the right-click Open,
  and the administrator elevation uses the password dialog, not a signed helper.
- **Intel not tested.** The app is universal, but it has never been opened on a real Intel Mac.
- **TCC / Full Disk Access.** `~/.Trash`, the Mail containers and some app containers are protected;
  without the permission those scans can return nothing even when data exists.
- **No cloud cleanup.** There are no Dropbox, Google Drive, Gmail or Outlook modules; `cmm` only looks at
  local files and local Mail downloads.
- **Heuristic app leftovers.** Bundle-identifier matching can miss helpers or flag data belonging to apps
  installed elsewhere.
- **No malware removal or signature database.** `protect` is a triage report.
- **Signed bundles.** Language-file removal can break signatures; universal binaries are not modified.
- **No scheduler, notifications, Finder extension or updater.**
- **Cross-volume Trash moves** can fail with `EXDEV`; rerun with `--permanent` for files on a different
  volume when no `.Trashes` directory is available.

## Development

```
src/                  engine and CLI (Rust): scanners, cleaning, apps, models, maintenance, protection
app/Sources/CleanMac/ interface (SwiftUI) that calls `cmm` with `--json`
app/Tests/            app tests
app/icon/             app icon (AppIcon.icon) and the generator of the in-app icons (tool/)
criar-dmg.sh          builds the installer on your Mac
.github/workflows/    automation that builds the DMG and the Release
```

### Tests

```sh
cargo test --release                                  # engine (Rust)

./app/icon/make-glyphs.sh                             # once, on a fresh clone (generates the in-app icons)
cd app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test    # app (Swift)
```

The engine tests cover dangerous-path rejection, safe child paths, permanent deletion and
move-to-Trash behavior (using `CMM_TRASH_DIR`, so the real Trash is never touched). Without the generated
icons, the icon tests are skipped and the app falls back to system symbols.

A live end-to-end check, entirely inside the project:

```sh
mkdir -p target/cmm-live/data target/cmm-live/trash
dd if=/dev/zero of=target/cmm-live/data/sample.bin bs=1m count=3
CMM_TRASH_DIR="$PWD/target/cmm-live/trash" \
  ./target/release/cmm large --path target/cmm-live/data \
  --min-size 1MB --older-than 0 --clean --yes
```

### Building the app by hand

```sh
./app/build-app.sh   # builds cmm + the app (universal if the x86_64 Rust target is installed)
./app/build-dmg.sh   # same, then packs build/CleanMac.dmg
rustup target add x86_64-apple-darwin   # once, for the Intel slice
```

The app icon is an Icon Composer package, `app/icon/AppIcon.icon` (flat blue fill and an engraved broom
drawn by `app/icon/make-icon.sh`). `build-app.sh` compiles it with `actool`; recent macOS needs this
format, otherwise it shrinks the icon onto a gray plate. The 90 in-app icons (`app/icon/glyphs`) are
**generated, not versioned**: `build-app.sh` generates them when they are missing or when the generator
(`app/icon/tool`) changes.

### Publishing a release

Set `version` in `Cargo.toml` and push a tag that matches it:

```sh
git tag vX.Y.Z && git push origin vX.Y.Z
```

The **Gerar DMG** workflow (`.github/workflows/dmg.yml`, on a GitHub `macos-26` runner) runs the Rust and
Swift tests, builds the universal DMG and opens a **draft** Release with the DMG and its SHA-256 checksum.
You review the draft on GitHub and press **Publish**. If the tag does not match `Cargo.toml`, the run
fails. Pull requests that change the build scripts or the workflow, and manual runs, only produce the DMG
as an artifact: nothing is published.
