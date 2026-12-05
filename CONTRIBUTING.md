# Contributing to CleanMac

Thanks for your interest in CleanMac! It is a cleaner that **deletes files**, so we are deliberately
careful: a good change is one that is easy to review and hard to get wrong.

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help

- **Report a bug or suggest an idea** with the [issue forms](../../issues/new/choose).
- **Test on hardware we have not tried.** The app is universal, but the Intel build has never been opened
  on a real Intel Mac, and older macOS versions (14 and 15) are untested.
- **Improve the documentation.** `README.md` is in Brazilian Portuguese and `README.en.md` in English;
  keep them in sync.
- **Send code**, following the workflow below.

**Security problems are not public issues.** If you found a way to make CleanMac delete something it
should not, or to gain privileges, follow [SECURITY.md](SECURITY.md) instead.

## Project layout

```
src/                  engine and command line (Rust): scanners, cleaning, apps, models, maintenance, protection
app/Sources/CleanMac/ the SwiftUI app, which calls `cmm` with `--json`
app/Tests/            app tests
app/icon/             app icon (AppIcon.icon) and the generator of the in-app icons (tool/)
criar-dmg.sh          builds the installer on your Mac
.github/workflows/    CI and the release workflow
```

## Development setup

You need macOS 14+, **Rust** (<https://rustup.rs>) and, for the app, the **full Xcode** (the Command Line
Tools alone are not enough because the UI uses SwiftUI macros). Check your Mac with
`./criar-dmg.sh --verificar`.

```sh
cargo build --release                       # the engine: target/release/cmm
cargo run --release -- scan                 # try it; `scan` changes nothing

./app/build-app.sh                          # the app, in app/build/CleanMac.app
./criar-dmg.sh                              # the installer, in dist/
```

### Running the tests

```sh
cargo fmt --check
cargo clippy --release --all-targets -- -D warnings
cargo test --release

./app/icon/make-glyphs.sh                   # once: generates the in-app icons (they are not versioned)
cd app && swift test                        # use DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer if needed
```

The Swift tests call `target/release/cmm`, so build the engine first. Without the generated icons the icon
tests are skipped.

## Changing code that deletes files

Any code that removes, moves or scans files needs extra care:

- **Never test against your real home folder or Trash.** Use an isolated home and a fake Trash:

  ```sh
  mkdir -p target/cmm-live/home target/cmm-live/trash
  HOME="$PWD/target/cmm-live/home" CMM_TRASH_DIR="$PWD/target/cmm-live/trash" \
    ./target/release/cmm clean cache --dry-run
  ```

- Keep the **path guards** (`assert_safe_to_remove`) in front of every removal, including new code paths
  such as batch moves.
- Prefer the least destructive option (Trash before permanent deletion) and make destructive paths opt-in.
- Add a test for the new behaviour, and one for the case that must be **refused**.
- Anything that needs administrator rights must go through the existing elevation flow and accept only
  validated input (see `app/Sources/CleanMac/Privileged.swift`). Never build a shell command from raw text.

## Workflow

1. Fork the repository and create a branch from `main`: `git checkout -b my-change`.
2. Make a focused change. Independent changes belong in separate commits, or separate pull requests.
3. Run the checks above.
4. Open a pull request against `main` and fill in the template. CI must pass.
5. A maintainer reviews it; please be patient, this is a volunteer project.

Commit messages: a short imperative summary (about 70 characters), then a body that explains **why**.
The existing history is mostly in Portuguese; English or Portuguese are both fine.

## What not to commit

Generated files do not belong in the repository:

- build outputs: `target/`, `dist/`, `app/build/`, `app/.build/`;
- the in-app icons, `app/icon/glyphs/` (the build generates them, and they are git-ignored);
- large binaries or images that a script in the repository can regenerate.

## Notes on the app

- The app's interface is in **Brazilian Portuguese**. Keep new strings consistent with the existing ones;
  translations are welcome as a separate proposal (open an issue first).
- Icons follow one visual style (ink and hatching on paper over a flat colour). If you add one, extend the
  generator in `app/icon/tool/` instead of adding a hand-made image.

## Licensing of contributions

CleanMac is licensed under the [GNU General Public License v3.0](LICENSE). By submitting a contribution
you agree that it is licensed under the same terms (GPL-3.0-only).
