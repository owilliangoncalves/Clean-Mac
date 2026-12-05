# CleanMac RS (`cmm`)

A native, from-scratch Rust cleaner for macOS.

- **CLI first** — `cmm` is scriptable (`--json` everywhere); the optional SwiftUI app, `CleanMac.app`, is a front end that embeds it.
- **Trash by default** — files are moved to the appropriate Trash; `--permanent` deletes.
- **No network access** — nothing is uploaded, downloaded, or phoned home.
- **Not affiliated with MacPaw.**


## Build and install

Requires macOS and a Rust toolchain (tested with Rust 1.100 on macOS 27 arm64).

```sh
cargo build --release
./target/release/cmm --help

# optional, if ~/.local/bin is on PATH
install -m 755 target/release/cmm ~/.local/bin/cmm

# or system-wide
sudo install -m 755 target/release/cmm /usr/local/bin/cmm
```

The `extracted/` directory is read-only analysis material from the DMG and is not
needed to build or run `cmm`.

## The app (`CleanMac.app`)

A SwiftUI front end in `app/` that drives `cmm` through its `--json` output: cleanup,
review of large files and backups, app uninstall and leftovers, local AI models,
maintenance, protection check, and a menu-bar item with the free disk space.

### Download (no tools needed)

Each release on GitHub has a ready-made `CleanMac-<version>.dmg` (plus a `.sha256` to verify it).
Open it and drag CleanMac to Applications; nothing else has to be installed. The app is not
notarized, so the first launch needs a right-click > **Open** (see the notes below).

**Publishing a release** (maintainers): set `version` in `Cargo.toml`, then
`git tag vX.Y.Z && git push origin vX.Y.Z`. The *Gerar DMG* workflow
(`.github/workflows/dmg.yml`, on a `macos-26` runner) runs the Rust and Swift tests, builds the
universal DMG and opens a **draft** release with the DMG and its checksum attached; review it on
GitHub and press **Publish**. The tag must match `Cargo.toml` or the run fails. Pull requests that
change the build scripts or the workflow, and manual runs, only produce the DMG as a downloadable
artifact (nothing is published).

### Installing: build the `.dmg` on your own Mac

```sh
./criar-dmg.sh              # checks the Mac, builds everything, writes dist/CleanMac-<version>.dmg
./criar-dmg.sh --verificar  # only checks that the Mac has what is needed (builds nothing)
./criar-dmg.sh --instalar   # also copies the app to /Applications
```

Needs macOS 14+, the full **Xcode** (the Command Line Tools alone are not enough: the UI uses
SwiftUI macros) and **Rust** (https://rustup.rs). The script checks all of that first and says,
in plain language, what is missing and how to get it. If the Intel Rust target is absent and
`rustup` exists, it offers to install it so the app also runs on Intel Macs. Other options:
`--sim` (answer yes to everything), `--nao-abrir`, `--so-esta-arquitetura`, `--verbose`, `--ajuda`.
A failed build keeps its full log in `dist/compilacao.log`.

Because the app is built on the Mac that runs it, it has no quarantine flag and opens without
the Gatekeeper warning there. A `.dmg` carried to another Mac is not notarized and needs the steps
below.

### Building by hand

```sh
./app/build-app.sh   # builds cmm + the app (universal if the x86_64 Rust target is installed)
./app/build-dmg.sh   # same, then packs build/CleanMac.dmg
rustup target add x86_64-apple-darwin   # once, for the Intel slice
cd app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

Notes for distribution:

- The app is **ad-hoc signed, not notarized** (no Apple Developer account). On another
  Mac, Gatekeeper blocks the first launch: right-click the app and choose **Open**, or run
  `xattr -cr /Applications/CleanMac.app`.
- Moving items to the Trash goes through Finder so **Put Back** works; macOS asks once to
  allow controlling Finder.
- System caches and maintenance tasks ask for the administrator password.
- Without **Full Disk Access** the Trash, Mail and some containers look empty; the app
  warns and links to System Settings.
- The icon is an Icon Composer package, `app/icon/AppIcon.icon` (flat blue fill + an engraved
  broom layer drawn by `app/icon/make-icon.sh`). `build-app.sh` compiles it with `actool`; recent
  macOS needs this format, otherwise it shrinks the icon onto a gray plate.
- The in-app icons (`app/icon/glyphs`, 90 PNGs) are **generated, not versioned**:
  `build-app.sh` runs `app/icon/make-glyphs.sh` when they are missing or the generator
  (`app/icon/tool`) changed. Run `./app/icon/make-glyphs.sh` before `swift test` on a fresh clone
  (without them the icon tests are skipped and the app falls back to system symbols).

## Quick start

```sh
cmm status                 # disk space and common cleanup locations
cmm scan                   # default safe categories, nothing is changed
cmm clean --dry-run        # show exactly what a default clean would do
cmm clean                  # prompt, then move the default selection to Trash
```

The default clean includes the Trash category, so review the list before confirming.
To avoid emptying Trash, name categories explicitly, for example
`cmm clean cache logs ai downloads mail`.

For a broader pass that also includes system caches/logs and iOS backups:

```sh
cmm scan all
cmm clean all --yes                              # skips sudo-only items with a notice
sudo ./target/release/cmm clean system --yes     # clean those separately
```

`sudo` is only needed for system locations. `cmm` resolves the real user's home
from `SUDO_USER`, so it still cleans `/Users/<you>` rather than `/var/root`.

## Commands

| Command | Purpose |
| --- | --- |
| `cmm scan [categories]` | Scan and print reclaimable items. Changes nothing. |
| `cmm clean [categories]` | Scan, confirm, then remove. Moves to Trash by default. |
| `cmm status` | Disk usage, common cleanup locations, model-store size. |
| `cmm large` | Find large and old files under your home (or `--path`). |
| `cmm apps` | List installed applications and sizes. |
| `cmm uninstall <app>` | Remove an app plus related caches, preferences, containers, helpers. |
| `cmm leftovers` | Find files whose owning app is no longer installed. |
| `cmm models [list]` | List local AI models (Ollama, LM Studio, Hugging Face). |
| `cmm models remove <query>` | Remove a model, preserving blobs shared by other models. |
| `cmm maintenance [task]` | Run DNS, Spotlight, periodic, permission, snapshot, or RAM tasks. |
| `cmm protect` | Heuristic adware/launch-item/native-host check (not a malware scanner). |

Global flags: `--json`, `--no-color`, `--help`, `--version`.

### Scan and clean flags

```sh
cmm scan [CATEGORY ...] [--all] [--downloads-older-days 30]
         [--downloads-min-size 10MB] [--large-min-size 500MB]
         [--large-older-days 180] [--large-limit 50] [--path DIR]
         [--xcode-archives] [--include-latest] [--include-simulators]
         [--keep-language LANG ...]

cmm clean [CATEGORY ...] [--yes] [--permanent] [--dry-run] [--force]
```

- `--yes` skips the confirmation prompt. Without it, a non-interactive session is refused.
- `--dry-run` scans and prints the selection, but changes nothing.
- `--permanent` deletes instead of moving to Trash.
- `--force` is required for `caution`-level items (Xcode archives, simulators, language files).
- `--include-latest` includes the newest iOS backup for each device; otherwise it is kept.
- `--xcode-archives` and `--include-simulators` opt into higher-risk Xcode data.

Note the two different uses of "all": the **flag** `--all` shows every item row
instead of the first 12 per group, while the **category** `all` selects the default
categories plus system and iOS backups. Use both if you want everything shown:
`cmm scan all --all`.

Category aliases:

| Alias | Expands to |
| --- | --- |
| *(none)* | Default selection: cache, logs, xcode, ai, mail, trash, downloads, quarantine, broken |
| `all` | Default selection + system + backups |
| `everything` | Every scan category, including models, large, languages, binaries |
| `junk` | cache, logs, xcode, backups, quarantine, broken |

`cmm clean everything` is accepted but deliberately **skips local models and
universal binaries** with a note. Clean models with `cmm models remove`; universal
binaries are listing-only. Languages still require `--force`.

## Categories

| Category | What it scans | Default | Risk |
| --- | --- | --- | --- |
| `cache` | `~/Library/Caches` children, excluding CloudKit/CloudDocs/bird/iconservices/HomeKit/FamilyCircle | yes | safe |
| `logs` | `~/Library/Logs`, `DiagnosticReports`, `CrashReporter` | yes | safe |
| `system` | `/Library/Caches`, `/Library/Logs`, `/private/var/log` files older than 7 days | with `all` | safe, root |
| `xcode` | DerivedData, DeviceSupport, DocumentationCache, Previews, CoreSimulator caches | yes | safe |
| `backups` | iOS device backups; newest per device is kept | with `all` | review |
| `ai` | Electron/browser caches and logs for Claude, Codex, Cursor, Gemini, Antigravity; stale CLI versions | yes | safe/review |
| `models` | Ollama, LM Studio, Hugging Face model stores | scan only | review |
| `mail` | `~/Library/Containers/com.apple.mail/.../Mail Downloads` | yes | review |
| `trash` | `~/.Trash`, mounted-volume Trash, iCloud Drive Trash | yes | **permanent** |
| `downloads` | Files ≥ 10 MB and ≥ 30 days old, grouped as installers/archives/other | yes | review |
| `large` | Files ≥ 500 MB and ≥ 180 days old; via `cmm large` too | `everything` | review |
| `quarantine` | `com.apple.LaunchServices.QuarantineEventsV2` (Gatekeeper download history) | yes | safe |
| `broken` | Launch plists pointing at missing programs; unreadable preference plists | yes | review/caution |
| `languages` | Non-current `.lproj` files inside `/Applications` bundles | opt-in | **caution** |
| `binaries` | Universal (arm64 + x86_64) app executables | listing only | **caution** |

Notes:

- Items already inside a Trash bin are deleted permanently even without `--permanent`.
  This is the only way to reclaim their space.
- Language removal and universal-binary thinning modify signed app bundles and can
  break code signatures. `cmm` only *lists* universal binaries; removing the whole
  executable would break the app. Thin deliberately with `lipo` if you need that.
- System caches and logs are regenerable, but the first launch after cleaning may be slower.

## Large and old files

```sh
cmm large                                  # ≥ 500 MB, ≥ 180 days, home directory
cmm large --min-size 1GB --older-than 365
cmm large --path ~/Movies --min-size 200MB --older-than 30
cmm large --path ~/Downloads --min-size 1GB --clean --dry-run
cmm large --path ~/Downloads --min-size 1GB --clean --yes
```

`large` prints every match (up to `--limit`, default 50) and supports the same
clean flags. Cleaning is permanent only with `--permanent`.

## Applications and uninstall

```sh
cmm apps
cmm apps --unused --unused-days 180
cmm apps --system
cmm uninstall "Some App" --dry-run
cmm uninstall com.example.someapp --yes
cmm uninstall "Some App" --yes --quit --keep-leftovers
```

`uninstall` resolves an app by name, bundle identifier, or path, then looks for
related files in Application Support, Caches, Preferences, Saved Application
State, Cookies, Containers, HTTPStorages, WebKit, logs, crash reports, Launch
Agents/Daemons, Group Containers, privileged helpers, and audio plug-in folders.
System applications are refused.

`leftovers` is a heuristic orphan scan: bundle-identifier-shaped entries in
Caches, Application Support, Preferences, and Containers that no installed app
declares. Review before cleaning; helpers and apps installed outside
`/Applications` can produce false positives.

```sh
cmm leftovers
cmm leftovers --clean --dry-run
cmm leftovers --clean --yes
```

## Local AI models

```sh
cmm models
cmm models remove llama3 --yes
cmm models remove "gemma"                 # prompts for confirmation
cmm models remove --all --yes             # removes every model store
```

Supported stores:

- `~/.ollama/models` — manifests plus content-addressed blobs
- `~/.lmstudio/models`, `~/.cache/lm-studio` — GGUF/safetensors/ONNX weights ≥ 50 MB
- `~/.cache/huggingface/hub` — `models--*` directories with symlinked shared blobs

Removal is model-aware:

- Ollama: removes the manifest and only blobs not referenced by another model.
- Hugging Face: removes the model directory, then only blobs not referenced by
  another cached model.
- LM Studio: removes the matched weight file.
- `--all` removes the entire store directories (the largest hammer).
- Models are moved to Trash unless `--permanent` is given; re-downloading is required.

`clean models` and `clean everything` never delete models implicitly.

## Maintenance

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
| `permissions` | `diskutil resetUserPermissions / <uid>` (sudo) |
| `purgeable` | lists local APFS snapshots, then `tmutil thinlocalsnapshots` (sudo) |
| `ram` | `purge` (sudo) |
| `weekly` | periodic scripts + DNS flush |

Maintenance tasks call system tools by name through `PATH` (never through a shell)
and never fetch code.

## Protection check

```sh
cmm protect
cmm protect --deep
```

This is **not** a malware scanner. It reports:

- app names matching a list of known adware/PUP families,
- launch items with adware-like names, empty definitions, missing programs, or
  programs running from `/tmp`, `~/Downloads`, or `/Users/Shared`,
- Chrome/Chromium/Edge/Firefox native-messaging manifests whose host executable
  is missing or whose JSON is invalid,
- with `--deep`, apps that `codesign` cannot validate or that are ad-hoc signed.

It does not use Moonlock, YARA, or any proprietary signature database, and a
clean report does not prove a Mac is malware-free. It reports; it does not remove.

## Safety model

1. **Nothing happens without a selection and confirmation.** `scan` is read-only;
   `clean` prompts unless `--yes` is given and refuses non-interactive runs otherwise.
2. **Trash first.** Removal uses `rename` into `~/.Trash`, or
   `/Volumes/<volume>/.Trashes/<uid>` for another volume. `--permanent` opts into
   `remove_file`/`remove_dir_all`.
3. **Path guards.** Removal requires an absolute path at least three components
   deep, rejects `..`, canonicalizes a symlinked parent, and refuses exact roots
   such as `/`, `/System`, `/usr`, `/private/var`, the home folder, `~/Documents`,
   `~/Downloads`, and `~/Library`, plus system prefixes including `/System/`,
   `/usr/`, `/private/var/db/`, `/private/var/vm/`, and `/private/var/folders/`.
   Mounted volume roots are refused.
4. **Risk gates.** `caution` items require `--force`; the newest iOS backup per
   device is protected unless `--include-latest` is used.
5. **Trash contents are permanent.** Cleaning the `trash` category deletes what is
   already in Trash, regardless of the Trash-first default.
6. **Shared model data is preserved.** Ollama/Hugging Face blobs referenced by
   another model are left in place.
7. **No implicit model or binary deletion.** `clean models` is rejected; universal
   binaries are listing-only; `clean everything` skips both with a note.
8. **Root only where required.** System locations are marked `root` and need
   `sudo`; all other operations run as the invoking user.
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
```

Scan JSON contains `generated_at`, `total_size`, `items` (group, path, size,
risk, needs_root, note), and `warnings`. Commands that both scan and clean
(`clean`, `large --clean`, `leftovers --clean`, `uninstall`) emit one object with
`scan` and `clean` keys. The clean object contains `freed`, `skipped_latest`,
`skipped_root`, and per-item `results`; a dry run reports preview results with
`"action": "would remove"` and `freed: 0`.

Destructive JSON runs require `--yes`; `cmm` refuses to prompt into a JSON stream.
`maintenance` is text-only and rejects `--json`.

## Environment

| Variable | Effect |
| --- | --- |
| `CMM_TRASH_DIR` | Override the Trash destination. Intended for tests and isolated runs; path guards still apply. |
| `SUDO_USER` / `SUDO_UID` | Used automatically under `sudo` to resolve the real home and volume Trash owner. |
| `HOME` | Fallback home directory when `SUDO_USER` is unavailable. |

## Limitations

- **macOS only.** Paths, `plutil`-style plists, `codesign`, `mdutil`, `tmutil`,
  and APFS semantics are platform-specific.
- **TCC / Full Disk Access.** `~/.Trash`, Mail containers, and some app containers
  are protected. Grant your terminal Full Disk Access to see them; otherwise those
  scans can return nothing even when data exists.
- **No cloud cleanup.** The commercial app has Dropbox, Google Drive, Gmail, and
  Outlook modules; `cmm` only looks at local files and local Mail downloads.
- **Heuristic app leftovers.** Bundle-identifier matching can miss helpers or flag
  data belonging to apps installed elsewhere.
- **No malware removal or signature database.** `protect` is a triage report.
- **Signed-bundle changes.** Language-file removal can break signatures. Universal
  binaries are not modified at all.
- **No scheduler, notifications, Finder extension, or updater.** The `cmm` binary has no GUI; the app lives in `app/`.
- **Cross-volume Trash moves** can fail with `EXDEV`; rerun with `--permanent` for
  files on a different volume when no `.Trashes` directory is available.

## Tests

```sh
cargo test
```

The unit tests cover dangerous-path rejection, safe child paths, permanent
deletion, and move-to-Trash behavior (using `CMM_TRASH_DIR` so the real Trash is
never touched).

A live end-to-end check can be run entirely inside the project:

```sh
mkdir -p target/cmm-live/data target/cmm-live/trash
dd if=/dev/zero of=target/cmm-live/data/sample.bin bs=1m count=3
CMM_TRASH_DIR="$PWD/target/cmm-live/trash" \
  ./target/release/cmm large --path target/cmm-live/data \
  --min-size 1MB --older-than 0 --clean --yes
```