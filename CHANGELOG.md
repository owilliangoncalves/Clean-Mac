# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **App debris** (`cmm scan debris`, alias `detritos`): the web caches of Chromium and Electron apps in
  `~/Library/Application Support`, listed only for apps that are closed (checked through the process list, a
  live `SingletonLock` and recent activity) and only inside folders that look like a Chromium profile. It is part
  of the default selection and of `junk`, and is pre-selected in the app.
- **Universal binaries can now be thinned** (`cmm clean binaries`, and in the app): the Intel slice of the
  main executable is removed with `lipo`, with no re-signing, so the app stays signed and notarized. Only on
  Apple Silicon, for closed apps in `/Applications` or `~/Applications` that you own and that are not from the
  Mac App Store, with a valid signature. The original executable goes to the Trash, the signature is verified
  afterwards and the original is restored if that fails. The size shown is now the Intel slice, not the whole
  executable.
- The same category also lists the compiler, GPU shader and media-analysis caches of the per-user system cache
  folder (`clang`, `com.apple.metal`, `com.apple.metalfe`, `com.apple.mediaanalysisd`,
  `com.apple.photoanalysisd`). The path guards accept exactly those five folders in
  `/private/var/folders/<xx>/<id>/C/` and still refuse everything else there, notably `T/`.
- The compiled-program cache of the media-analysis services (`com.apple.mediaanalysisd`,
  `com.apple.photoanalysisd`, in their containers) is listed in the same category when the app can read it
  (Full Disk Access). The system rebuilds it on next use.
- The downloaded media of Telegram (Mac App Store build) is listed in the same category as a **review** item:
  never pre-selected, only while Telegram is closed, and only when the engine can read the group container
  (Full Disk Access). Media of secret chats is not recoverable from the cloud.

### Fixed

- **Uninstalling an app now finds its helpers and extensions.** The leftover search only matched the exact bundle
  id, so `<id>.Helper`, `<id>.Extension` and similar were left behind. It now matches the whole bundle
  family (`<id>`, `<id>.*`, `TEAMID.<id>`, `group.<id>`) and also looks in `Application Scripts`, `Group Containers`,
  `HTTPStorages` and `Caches/SentryCrash`. Folders that belong to another installed app (`com.example.App` vs `com.example.App.Pro`)
  are skipped.

## [0.1.0] - 2026-12-05

First public release.

### Added

- **Engine and command line (`cmm`)**, written in Rust: `scan`, `clean`, `status`, `large`, `apps`,
  `uninstall`, `leftovers`, `models`, `maintenance` and `protect`, with `--json` output on every command.
- **Cleanup categories** with a risk level (safe, review, caution): caches, logs, Xcode data, AI-app junk,
  Mail attachments, old downloads, the Trash, Gatekeeper history, broken login items, system caches and
  logs, iOS backups, large old files, unused languages, duplicated universal binaries and app leftovers.
- **Safety model**: items go to the Trash through Finder so "Put Back" works; path guards refuse dangerous
  locations; `--only` restricts a clean to paths the scan listed; `caution` items need `--force`.
- **Local AI models**: list and remove Ollama, LM Studio and Hugging Face models without deleting blobs
  shared with other models.
- **Maintenance tasks** (DNS, Spotlight, periodic scripts, permissions, APFS snapshots, RAM) and a heuristic
  **protection check** for adware, login items and browser extensions.
- **The app (`CleanMac.app`)**, in SwiftUI: overview, cleanup, review, apps (with uninstall and leftovers),
  AI models, maintenance and protection, plus a menu bar item with the free disk space.
- **Installers**: a universal `.dmg` published with each release, and `criar-dmg.sh` to build it on your
  own Mac.

### Known limitations

- The app is not notarized (no Apple Developer account), so macOS asks you to open it with a right-click
  the first time.
- The Intel build has not been tested on a real Intel Mac.
- Administrator rights are requested through the macOS password dialog, not a signed helper.

[Unreleased]: https://github.com/owilliangoncalves/Clean-Mac/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/owilliangoncalves/Clean-Mac/releases/tag/v0.1.0
