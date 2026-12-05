# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
