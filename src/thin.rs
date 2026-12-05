//! Thinning universal apps: removes the Intel part of an app's main executable on Apple Silicon.
//!
//! Each architecture slice of a universal binary carries its own code signature, so cutting the Intel
//! slice out with `lipo -thin arm64` leaves the arm64 slice signed and notarized as it was. Nothing is
//! re-signed: that would replace the developer's identity. Still, an app is only touched when all of this holds:
//!
//! - the Mac is Apple Silicon (on Intel the arm64 part is the dead weight, not the x86 one);
//! - the app lives in `/Applications` or `~/Applications`, belongs to the user and is not from the
//!   Mac App Store (those are root-owned and an update would bring the Intel code back);
//! - the app is not running and its signature is valid before we start;
//! - the original executable is first copied to the Trash, and after thinning the signature is
//!   verified again. If that fails the original executable is put back.

use crate::debris::Running;
use crate::fsx;
use anyhow::{bail, Context, Result};
use std::fs;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Where an app may be thinned. Tests pass their own folder.
pub fn app_roots() -> Vec<PathBuf> {
    vec![
        PathBuf::from("/Applications"),
        fsx::home().join("Applications"),
    ]
}

/// The `.app` folder an executable (`<app>/Contents/MacOS/<name>`) belongs to.
fn app_of(exe: &Path) -> Option<PathBuf> {
    let macos = exe.parent()?;
    let contents = macos.parent()?;
    let app = contents.parent()?;
    (macos.file_name()? == "MacOS"
        && contents.file_name()? == "Contents"
        && app.extension()? == "app")
        .then(|| app.to_path_buf())
}

fn archs(exe: &Path) -> Option<String> {
    let out = Command::new("lipo").arg("-archs").arg(exe).output().ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).trim().to_string())
}

/// Size in bytes of one architecture slice, from `lipo -detailed_info`.
pub fn slice_size(exe: &Path, arch: &str) -> Option<u64> {
    let out = Command::new("lipo")
        .arg("-detailed_info")
        .arg(exe)
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let mut lines = text.lines();
    while let Some(line) = lines.next() {
        if line.trim() == format!("architecture {arch}") {
            for next in lines.by_ref() {
                if let Some(n) = next.trim().strip_prefix("size ") {
                    return n.trim().parse().ok();
                }
            }
        }
    }
    None
}

fn signature_is_valid(app: &Path) -> bool {
    Command::new("codesign")
        .args(["--verify", "--deep", "--strict"])
        .arg(app)
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

/// Why this executable must not be thinned, or `None` when it can be.
pub fn blocker(exe: &Path, roots: &[PathBuf], running: Option<&Running>) -> Option<&'static str> {
    if !cfg!(target_arch = "aarch64") {
        return Some("only done on Apple Silicon");
    }
    let Some(app) = app_of(exe) else {
        return Some("not the main executable of an app");
    };
    if !roots.iter().any(|r| app.parent() == Some(r.as_path())) {
        return Some("outside the Applications folders");
    }
    if app.join("Contents/_MASReceipt").exists() {
        return Some("Mac App Store app; an update would bring the Intel code back");
    }
    match fs::metadata(&app) {
        Ok(m) if m.uid() == unsafe { libc::geteuid() } => {}
        _ => return Some("not owned by you; needs administrator rights"),
    }
    let name = app.file_stem()?.to_string_lossy().to_string();
    match running {
        Some(r) if !r.app_is_open(&name) => None,
        Some(_) => Some("the app is open"),
        None => Some("cannot tell whether the app is open"),
    }
}

/// Removes the Intel slice. Returns the bytes actually freed in the app.
pub fn thin(exe: &Path, roots: &[PathBuf], running: Option<&Running>) -> Result<u64> {
    if let Some(why) = blocker(exe, roots, running) {
        bail!("not thinned: {why}");
    }
    let app = app_of(exe).context("not an app executable")?;
    let have = archs(exe).unwrap_or_default();
    if !(have.contains("arm64") && have.contains("x86_64")) {
        bail!("not thinned: not a universal executable ({have})");
    }
    if !signature_is_valid(&app) {
        bail!("not thinned: the app's signature is not valid to begin with");
    }
    let before = fs::metadata(exe)?.len();

    // The original executable, kept in the Trash so the app can be restored.
    let name = app.file_stem().unwrap_or_default().to_string_lossy();
    let backup_dir = std::env::temp_dir()
        .join(format!("cmm-thin-{}", std::process::id()))
        .join(format!("{name} (original executable)"));
    fs::create_dir_all(&backup_dir)?;
    let backup = backup_dir.join(exe.file_name().context("no file name")?);
    fs::copy(exe, &backup).context("could not back up the original executable")?;

    let sibling = exe.with_extension("cmm-thin");
    let mut replaced = false;
    let outcome = (|| -> Result<()> {
        let out = Command::new("lipo")
            .arg(exe)
            .args(["-thin", "arm64", "-output"])
            .arg(&sibling)
            .output()
            .context("could not run lipo")?;
        if !out.status.success() {
            bail!(
                "lipo failed: {}",
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
        fs::set_permissions(
            &sibling,
            fs::Permissions::from_mode(fs::metadata(exe)?.mode()),
        )?;
        fs::rename(&sibling, exe).context("could not replace the executable")?;
        replaced = true;
        if archs(exe).as_deref() != Some("arm64") || !signature_is_valid(&app) {
            bail!("the thinned app failed verification");
        }
        Ok(())
    })();

    if let Err(err) = outcome {
        let _ = fs::remove_file(&sibling);
        if replaced {
            // Put the original back; the copy keeps its permissions.
            fs::copy(&backup, exe).context("could not restore the original executable")?;
        }
        let _ = fs::remove_dir_all(backup_dir.parent().unwrap_or(&backup_dir));
        return Err(if replaced {
            err.context("original restored")
        } else {
            err
        });
    }

    let trashed = fsx::trash_with_finder(std::slice::from_ref(&backup_dir));
    if !trashed.contains(&backup_dir) {
        let _ = fsx::remove_one(&backup_dir, false);
    }
    let _ = fs::remove_dir_all(backup_dir.parent().unwrap_or(&backup_dir));
    Ok(before.saturating_sub(fs::metadata(exe)?.len()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    static COUNTER: AtomicU32 = AtomicU32::new(0);

    /// A throwaway `Applications` folder with one real universal app, signed ad hoc.
    struct Fixture {
        root: PathBuf,
        exe: PathBuf,
        app: PathBuf,
    }

    impl Fixture {
        fn new() -> Option<Self> {
            let n = COUNTER.fetch_add(1, Ordering::SeqCst);
            let root =
                std::env::temp_dir().join(format!("cmm-thin-test-{}-{}", std::process::id(), n));
            let _ = fs::remove_dir_all(&root);
            let app = root.join("Fake.app");
            let macos = app.join("Contents/MacOS");
            fs::create_dir_all(&macos).ok()?;
            fs::write(
                app.join("Contents/Info.plist"),
                r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>fake</string>
<key>CFBundleIdentifier</key><string>test.cmm.fake</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>"#,
            )
            .ok()?;
            let src = root.join("fake.c");
            fs::write(&src, "int main(void){return 0;}").ok()?;
            let exe = macos.join("fake");
            let built = Command::new("clang")
                .args(["-arch", "arm64", "-arch", "x86_64", "-o"])
                .arg(&exe)
                .arg(&src)
                .output()
                .ok()?;
            if !built.status.success() {
                return None;
            }
            let signed = Command::new("codesign")
                .args(["--force", "--sign", "-"])
                .arg(&app)
                .output()
                .ok()?;
            signed
                .status
                .success()
                .then_some(Fixture { root, exe, app })
        }

        fn roots(&self) -> Vec<PathBuf> {
            vec![self.root.clone()]
        }
    }

    impl Drop for Fixture {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.root);
        }
    }

    fn closed() -> Running {
        Running::default()
    }

    #[test]
    fn thinning_keeps_the_signature_and_frees_space() {
        if !cfg!(target_arch = "aarch64") {
            return;
        }
        let fx = Fixture::new().expect("clang and codesign are needed to build a test app");
        let _env = TrashGuard::new();
        assert!(archs(&fx.exe).unwrap().contains("x86_64"));
        let before = fs::metadata(&fx.exe).unwrap().len();
        assert!(slice_size(&fx.exe, "x86_64").unwrap() > 0);

        let freed = thin(&fx.exe, &fx.roots(), Some(&closed())).unwrap();

        assert_eq!(archs(&fx.exe).as_deref(), Some("arm64"));
        assert!(signature_is_valid(&fx.app));
        assert!(freed > 0 && freed == before - fs::metadata(&fx.exe).unwrap().len());
        assert!(fs::metadata(&fx.exe).unwrap().permissions().mode() & 0o111 != 0);
        assert!(!fx.exe.with_extension("cmm-thin").exists());
    }

    #[test]
    fn refuses_when_it_must() {
        let fx = Fixture::new().expect("clang and codesign are needed to build a test app");
        // Not under an allowed folder.
        assert_eq!(
            blocker(&fx.exe, &[PathBuf::from("/nowhere")], Some(&closed())),
            Some(if cfg!(target_arch = "aarch64") {
                "outside the Applications folders"
            } else {
                "only done on Apple Silicon"
            })
        );
        if !cfg!(target_arch = "aarch64") {
            return;
        }
        // Not the main executable of an app.
        assert!(blocker(&fx.root.join("fake.c"), &fx.roots(), Some(&closed())).is_some());
        // App open, or the process list unreadable.
        let open = Running::from_ps("/x/Fake.app/Contents/MacOS/fake");
        assert_eq!(
            blocker(&fx.exe, &fx.roots(), Some(&open)),
            Some("the app is open")
        );
        assert!(blocker(&fx.exe, &fx.roots(), None).is_some());
        // Mac App Store app.
        fs::create_dir_all(fx.app.join("Contents/_MASReceipt")).unwrap();
        assert!(blocker(&fx.exe, &fx.roots(), Some(&closed()))
            .unwrap()
            .contains("App Store"));
        assert!(thin(&fx.exe, &fx.roots(), Some(&closed())).is_err());
        assert!(archs(&fx.exe).unwrap().contains("x86_64")); // untouched
    }

    #[test]
    fn an_app_with_a_broken_signature_is_left_alone() {
        if !cfg!(target_arch = "aarch64") {
            return;
        }
        let fx = Fixture::new().expect("clang and codesign are needed to build a test app");
        fs::write(fx.app.join("Contents/Info.plist"), b"tampered").unwrap();
        let before = fs::read(&fx.exe).unwrap();
        let err = thin(&fx.exe, &fx.roots(), Some(&closed())).unwrap_err();
        assert!(format!("{err:#}").contains("signature"));
        assert_eq!(fs::read(&fx.exe).unwrap(), before);
    }

    /// Sends the backup to a throwaway Trash instead of the real one.
    struct TrashGuard(PathBuf);

    impl TrashGuard {
        fn new() -> Self {
            let dir = std::env::temp_dir().join(format!("cmm-thin-trash-{}", std::process::id()));
            fs::create_dir_all(&dir).unwrap();
            std::env::set_var("CMM_TRASH_DIR", &dir);
            TrashGuard(dir)
        }
    }

    impl Drop for TrashGuard {
        fn drop(&mut self) {
            std::env::remove_var("CMM_TRASH_DIR");
            let _ = fs::remove_dir_all(&self.0);
        }
    }
}
