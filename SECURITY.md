# Security Policy

CleanMac deletes files and, for some tasks, runs with administrator rights. Security reports are taken
seriously and are welcome.

## Supported versions

Only the latest release, and the `main` branch, receive fixes.

| Version | Supported |
| --- | --- |
| Latest release | Yes |
| `main` | Yes |
| Older releases | No |

## Reporting a vulnerability

**Please do not open a public issue** for a vulnerability.

Use GitHub's private reporting: open the repository's **Security** tab and choose **Report a
vulnerability**, or go directly to
<https://github.com/owilliangoncalves/Clean-Mac/security/advisories/new>.

Please include:

- what you found and why it matters (what could be deleted, read or executed);
- steps to reproduce, ideally with a harmless example (use an isolated `HOME` and `CMM_TRASH_DIR`, see
  [CONTRIBUTING.md](CONTRIBUTING.md));
- the version (`cmm --version`, or the name of the DMG), your macOS version and chip.

This is a volunteer project, so there is no guaranteed response time. We aim to acknowledge a report
within about a week, to keep you informed, to fix confirmed issues before disclosing them, and to credit
you if you wish.

## What counts as a vulnerability

Because of what CleanMac does, we are especially interested in:

- **Bypassing the path guards**: removing something outside what a scan listed or outside the intended
  locations, through `..`, symlinks, races, unusual file names, or the `--only` option.
- **Privilege escalation** through the administrator flow (see the known limitation below).
- **Command injection** through file names, paths, app names or arguments that end up in `osascript`,
  Finder calls or other process invocations.
- **Network access or data exfiltration**: the engine is designed to use no network at all.
- **Tampering with releases**: the integrity of the release workflow and of the published DMG.

## Known limitations (not vulnerabilities)

- **The app is not notarized.** There is no Apple Developer account, so Gatekeeper warns on the first
  launch of a downloaded DMG.
- **Elevation uses the macOS password dialog** and runs the `cmm` binary bundled inside the app. If the
  app bundle is writable by an unprivileged program, that binary could be replaced. A signed privileged
  helper would remove this limit but needs a Developer ID. A practical exploit that goes beyond this
  known design limit is still of interest.
- **`protect` is a heuristic triage report, not an antivirus.** Missed or false detections are not
  vulnerabilities.
- **Items moved to the Trash by an elevated run** are moved with `rename`, so Finder's "Put Back" is not
  available for them.

## Verifying a release

Releases are built by GitHub Actions from a tagged commit, and each one has a `.sha256` file next to the
`.dmg`. Compare it with `shasum -a 256 -c CleanMac-<version>.dmg.sha256`.
