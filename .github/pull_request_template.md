## What does this change?

<!-- A short description, and why. Link the issue it fixes, if any: "Fixes #123". -->

## How was it tested?

<!-- Commands you ran, and on which macOS version / chip. -->

## Checklist

- [ ] `cargo fmt --check`, `cargo clippy --release --all-targets -- -D warnings` and `cargo test --release` pass
- [ ] `swift test` passes (after `./app/icon/make-glyphs.sh`), if the app changed
- [ ] New or changed behaviour has a test, including one for what must be **refused**
- [ ] If it removes, moves or scans files: tested only with an isolated `HOME` and `CMM_TRASH_DIR`, and the path guards still run first
- [ ] No generated files committed (`target/`, `dist/`, `app/build/`, `app/icon/glyphs/`)
- [ ] `README.md` and `README.en.md` updated together, if the documentation changed
