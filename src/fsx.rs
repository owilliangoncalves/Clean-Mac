use anyhow::{bail, Context, Result};
use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use walkdir::WalkDir;

pub fn home() -> PathBuf {
    if unsafe { libc::geteuid() } == 0 {
        if let Ok(user) = env::var("SUDO_USER") {
            if !user.is_empty() && user != "root" {
                let candidate = PathBuf::from("/Users").join(&user);
                if candidate.is_dir() {
                    return candidate;
                }
            }
        }
    }
    if let Some(h) = env::var_os("HOME") {
        let p = PathBuf::from(h);
        if !p.as_os_str().is_empty() {
            return p;
        }
    }
    PathBuf::from("/tmp")
}

pub fn euid() -> u32 {
    unsafe { libc::geteuid() }
}

pub fn real_uid() -> u32 {
    if euid() == 0 {
        if let Ok(uid) = env::var("SUDO_UID") {
            if let Ok(uid) = uid.parse::<u32>() {
                return uid;
            }
        }
    }
    unsafe { libc::getuid() }
}

pub fn expand_tilde(input: &str) -> PathBuf {
    if input == "~" {
        return home();
    }
    if let Some(rest) = input.strip_prefix("~/") {
        return home().join(rest);
    }
    PathBuf::from(input)
}

pub fn read_dir_paths(dir: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    if let Ok(rd) = fs::read_dir(dir) {
        for entry in rd.flatten() {
            out.push(entry.path());
        }
    }
    out.sort();
    out
}

pub fn is_symlink(path: &Path) -> bool {
    fs::symlink_metadata(path)
        .map(|m| m.file_type().is_symlink())
        .unwrap_or(false)
}

pub fn is_dir(path: &Path) -> bool {
    fs::symlink_metadata(path)
        .map(|m| m.is_dir())
        .unwrap_or(false)
}

pub fn path_size(path: &Path) -> u64 {
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.file_type().is_symlink() => meta.len(),
        Ok(meta) if meta.is_file() => meta.len(),
        Ok(_) => {
            let mut total = 0u64;
            for entry in WalkDir::new(path)
                .follow_links(false)
                .into_iter()
                .filter_map(|e| e.ok())
            {
                if let Ok(m) = entry.metadata() {
                    if m.is_file() {
                        total = total.saturating_add(m.len());
                    }
                }
            }
            total
        }
        Err(_) => 0,
    }
}

/// Compute sizes for many paths efficiently with a small number of `du` calls.
pub fn sizes_for_paths(paths: &[PathBuf]) -> HashMap<PathBuf, u64> {
    let mut out = HashMap::new();
    let mut unique = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for path in paths {
        if seen.insert(path.clone()) {
            unique.push(path.clone());
        }
    }
    for chunk in unique.chunks(128) {
        let mut cmd = Command::new("du");
        cmd.arg("-sk");
        for path in chunk {
            cmd.arg(path);
        }
        let output = match cmd.output() {
            Ok(o) if o.status.success() => o,
            _ => {
                for path in chunk {
                    out.insert(path.clone(), path_size(path));
                }
                continue;
            }
        };
        for line in String::from_utf8_lossy(&output.stdout).lines() {
            if let Some((size, rest)) = line.split_once('\t') {
                if let Ok(kb) = size.trim().parse::<u64>() {
                    out.insert(PathBuf::from(rest), kb.saturating_mul(1024));
                }
            }
        }
        for path in chunk {
            out.entry(path.clone()).or_insert_with(|| path_size(path));
        }
    }
    out
}

pub fn du_size(path: &Path) -> u64 {
    sizes_for_paths(&[path.to_path_buf()])
        .get(path)
        .copied()
        .unwrap_or_else(|| path_size(path))
}

fn device_of(path: &Path) -> Option<u64> {
    fs::symlink_metadata(path).ok().map(|m| m.dev())
}

fn mount_point(path: &Path) -> PathBuf {
    let mut current = if path.is_dir() {
        path.to_path_buf()
    } else {
        path.parent().unwrap_or(Path::new("/")).to_path_buf()
    };
    let dev = device_of(&current);
    loop {
        match current.parent() {
            Some(parent) if parent != current => {
                if device_of(parent) != dev {
                    return current;
                }
                current = parent.to_path_buf();
            }
            _ => return current,
        }
    }
}

pub fn trash_dir_for(path: &Path) -> PathBuf {
    if let Ok(custom) = env::var("CMM_TRASH_DIR") {
        if !custom.is_empty() {
            return PathBuf::from(custom);
        }
    }
    let home = home();
    let home_trash = home.join(".Trash");
    if device_of(path) == device_of(&home_trash) || device_of(path) == device_of(&home) {
        return home_trash;
    }
    let mount = mount_point(path);
    if mount != Path::new("/") {
        let uid = real_uid();
        let candidate = mount.join(".Trashes").join(uid.to_string());
        if candidate.is_dir() {
            return candidate;
        }
        if mount.join(".Trashes").is_dir() {
            return candidate;
        }
    }
    home_trash
}

fn unique_destination(dir: &Path, name: &std::ffi::OsStr) -> PathBuf {
    let first = dir.join(name);
    if !first.exists() {
        return first;
    }
    let stem = Path::new(name)
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "item".to_string());
    let ext = Path::new(name)
        .extension()
        .map(|s| format!(".{}", s.to_string_lossy()))
        .unwrap_or_default();
    for n in 2..10_000 {
        let candidate = dir.join(format!("{stem} {n}{ext}"));
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(format!("{stem} {}{ext}", chrono::Local::now().timestamp()))
}

/// Refuse obviously dangerous deletions. This does not replace review by the user.
/// Caches inside the per-user system cache folder (`/private/var/folders/<xx>/<id>/C/`) that the
/// system, the compilers and the GPU stack rebuild on their own. Nothing else in `/var/folders` may be
/// removed, and in particular nothing in `T/`, where running programs keep their temporary files.
pub const SYSTEM_CACHE_NAMES: &[&str] = &[
    "clang",
    "com.apple.metal",
    "com.apple.metalfe",
    "com.apple.mediaanalysisd",
    "com.apple.photoanalysisd",
];

/// Exactly `/private/var/folders/<xx>/<id>/C/<name>` with `<name>` in [`SYSTEM_CACHE_NAMES`].
fn is_system_cache_dir(real: &Path) -> bool {
    let parts: Vec<&str> = real
        .components()
        .filter_map(|c| c.as_os_str().to_str())
        .collect();
    matches!(
        parts.as_slice(),
        ["/", "private", "var", "folders", bucket, id, "C", name]
            if bucket.len() == 2
                && id.len() >= 8
                && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')
                && SYSTEM_CACHE_NAMES.contains(name)
    )
}

pub fn assert_safe_to_remove(path: &Path) -> Result<()> {
    if !path.is_absolute() {
        bail!("refusing to remove non-absolute path: {}", path.display());
    }
    let components: Vec<Component> = path.components().collect();
    if components.len() < 3 {
        bail!("refusing to remove shallow path: {}", path.display());
    }
    if components.iter().any(|c| matches!(c, Component::ParentDir)) {
        bail!("refusing to remove path with '..': {}", path.display());
    }

    // Resolve a symlinked parent so safety checks see the real location, but keep
    // the final path itself (so a symlink is removed rather than its target).
    let real = if is_symlink(path) {
        match (path.parent(), path.file_name()) {
            (Some(parent), Some(name)) => parent
                .canonicalize()
                .map(|p| p.join(name))
                .unwrap_or_else(|_| path.to_path_buf()),
            _ => path.to_path_buf(),
        }
    } else {
        path.canonicalize().unwrap_or_else(|_| path.to_path_buf())
    };
    let text = real.to_string_lossy().replace("//", "/");
    let text = text.trim_end_matches('/');

    let home = home();
    let home_text = home.to_string_lossy().to_string();
    let deny_exact: Vec<String> = [
        "/".to_string(),
        "/System".to_string(),
        "/Library".to_string(),
        "/Applications".to_string(),
        "/Users".to_string(),
        "/Volumes".to_string(),
        "/private".to_string(),
        "/private/var".to_string(),
        "/private/etc".to_string(),
        "/usr".to_string(),
        "/bin".to_string(),
        "/sbin".to_string(),
        "/etc".to_string(),
        "/opt".to_string(),
        "/tmp".to_string(),
        "/private/tmp".to_string(),
        home_text.clone(),
        format!("{home_text}/Library"),
        format!("{home_text}/Library/Caches"),
        format!("{home_text}/Library/Logs"),
        format!("{home_text}/Documents"),
        format!("{home_text}/Desktop"),
        format!("{home_text}/Downloads"),
        format!("{home_text}/Movies"),
        format!("{home_text}/Music"),
        format!("{home_text}/Pictures"),
        format!("{home_text}/.Trash"),
    ]
    .into_iter()
    .collect();
    if deny_exact.iter().any(|d| d == text) {
        bail!("refusing to remove protected path: {}", real.display());
    }

    let allow_prefixes = [
        "/Library/Caches/",
        "/Library/Logs/",
        "/Library/Application Support/",
        "/Library/Preferences/",
        "/Library/LaunchAgents/",
        "/Library/LaunchDaemons/",
        "/Library/PrivilegedHelperTools/",
        "/Library/PDF Services/",
        "/Library/Documentation/Applications/",
        "/Library/Audio/Plug-Ins/",
        "/private/var/log/",
    ];
    if allow_prefixes.iter().any(|p| text.starts_with(p)) {
        return Ok(());
    }

    if is_system_cache_dir(&real) {
        return Ok(());
    }

    let deny_prefixes = [
        "/System/",
        "/usr/",
        "/bin/",
        "/sbin/",
        "/etc/",
        "/private/etc/",
        "/private/var/db/",
        "/private/var/vm/",
        "/private/var/folders/",
    ];
    if deny_prefixes.iter().any(|p| text.starts_with(p)) {
        bail!("refusing to remove protected path: {}", real.display());
    }

    if text.starts_with("/Volumes/") {
        let mount = mount_point(&real);
        if real == mount {
            bail!(
                "refusing to remove a mounted volume root: {}",
                real.display()
            );
        }
    }

    Ok(())
}

/// Set once Finder refused a request (for example, Automation permission was
/// denied), so the rest of the run does not ask again and falls back to rename.
static FINDER_UNAVAILABLE: AtomicBool = AtomicBool::new(false);

/// Finder is the only route that records where an item came from, which is what
/// makes "Put Back" work. A plain rename into ~/.Trash moves the file but loses
/// that. A custom `CMM_TRASH_DIR` (tests, isolated runs) always uses rename.
fn finder_trash_enabled() -> bool {
    cfg!(target_os = "macos")
        && !FINDER_UNAVAILABLE.load(Ordering::Relaxed)
        // Finder belongs to the logged-in user; a root process cannot drive it.
        && euid() != 0
        && env::var("CMM_TRASH_DIR").map(|v| v.is_empty()).unwrap_or(true)
        && env::var_os("CMM_NO_FINDER").is_none()
}

fn run_osascript(script: &str, limit: Duration) -> bool {
    let mut child = match Command::new("osascript")
        .arg("-e")
        .arg(script)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        Ok(child) => child,
        Err(_) => return false,
    };
    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(status)) => return status.success(),
            Ok(None) if start.elapsed() > limit => {
                let _ = child.kill();
                let _ = child.wait();
                return false;
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(50)),
            Err(_) => return false,
        }
    }
}

/// Moves paths to the Trash through Finder, in batches. Returns the paths that
/// are gone afterwards; callers fall back to `remove_one` for the rest. The path
/// guards run first, and symlinks are skipped because Finder would resolve them.
pub fn trash_with_finder(paths: &[PathBuf]) -> HashSet<PathBuf> {
    let mut done = HashSet::new();
    if !finder_trash_enabled() {
        return done;
    }
    let eligible: Vec<&PathBuf> = paths
        .iter()
        .filter(|p| assert_safe_to_remove(p).is_ok())
        .filter(|p| {
            fs::symlink_metadata(p)
                .map(|m| !m.file_type().is_symlink())
                .unwrap_or(false)
        })
        .collect();
    for chunk in eligible.chunks(100) {
        let list = chunk
            .iter()
            .map(|p| {
                let quoted = p
                    .to_string_lossy()
                    .replace('\\', "\\\\")
                    .replace('"', "\\\"");
                format!("POSIX file \"{quoted}\"")
            })
            .collect::<Vec<_>>()
            .join(", ");
        let script = format!("tell application \"Finder\" to delete {{{list}}}");
        let ok = run_osascript(&script, Duration::from_secs(120));
        let before = done.len();
        for path in chunk {
            if fs::symlink_metadata(path).is_err() {
                done.insert((*path).clone());
            }
        }
        if !ok && done.len() == before {
            FINDER_UNAVAILABLE.store(true, Ordering::Relaxed);
            break;
        }
    }
    done
}

pub fn remove_one(path: &Path, permanent: bool) -> Result<&'static str> {
    assert_safe_to_remove(path)?;
    let meta =
        fs::symlink_metadata(path).with_context(|| format!("cannot stat {}", path.display()))?;

    if permanent {
        if meta.file_type().is_dir() && !meta.file_type().is_symlink() {
            fs::remove_dir_all(path)
                .with_context(|| format!("failed to delete {}", path.display()))?;
        } else {
            fs::remove_file(path)
                .with_context(|| format!("failed to delete {}", path.display()))?;
        }
        return Ok("deleted");
    }

    if finder_trash_enabled()
        && !meta.file_type().is_symlink()
        && trash_with_finder(&[path.to_path_buf()]).contains(path)
    {
        return Ok("moved to Trash");
    }

    let trash = trash_dir_for(path);
    fs::create_dir_all(&trash)
        .with_context(|| format!("failed to create Trash at {}", trash.display()))?;
    let name = path
        .file_name()
        .ok_or_else(|| anyhow::anyhow!("cannot determine file name for {}", path.display()))?;
    let dest = unique_destination(&trash, name);
    match fs::rename(path, &dest) {
        Ok(()) if FINDER_UNAVAILABLE.load(Ordering::Relaxed) => {
            Ok("moved to Trash (Put Back unavailable)")
        }
        Ok(()) => Ok("moved to Trash"),
        Err(err) if err.raw_os_error() == Some(18) => {
            bail!(
                "{} is on a different volume from {}; rerun with --permanent to delete it",
                path.display(),
                trash.display()
            )
        }
        Err(err) => Err(err).with_context(|| format!("failed to move {} to Trash", path.display())),
    }
}

pub fn write_permission_warning(path: &Path) -> Option<&'static str> {
    let meta = fs::symlink_metadata(path).ok()?;
    if meta.uid() != unsafe { libc::geteuid() } && unsafe { libc::geteuid() } != 0 {
        Some("owned by another user; run with sudo")
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_dangerous_paths() {
        for path in [
            PathBuf::from("/"),
            PathBuf::from("/System"),
            PathBuf::from("/System/Library"),
            PathBuf::from("/usr/bin"),
            home(),
            home().join("Documents"),
            home().join("Library/Caches"),
        ] {
            assert!(
                assert_safe_to_remove(&path).is_err(),
                "expected refusal for {}",
                path.display()
            );
        }
    }

    #[test]
    fn var_folders_only_allows_the_listed_system_caches() {
        let base = "/private/var/folders/ab/cdefghij0123456789klmnopqrstu";
        for name in SYSTEM_CACHE_NAMES {
            let ok = PathBuf::from(format!("{base}/C/{name}"));
            assert!(assert_safe_to_remove(&ok).is_ok(), "{name}");
        }
        for bad in [
            format!("{base}/C/com.apple.iconservices"), // not on the list
            format!("{base}/C/com.apple.FontRegistry"),
            format!("{base}/C/clang/ModuleCache"), // only the folder itself
            format!("{base}/C"),
            format!("{base}/T/clang"), // temporary files of running programs
            format!("{base}/0/clang"),
            "/private/var/folders/clang".to_string(),
            "/private/var/folders/ab/x/C/clang".to_string(), // id too short to be real
            "/private/var/db/C/clang".to_string(),
        ] {
            assert!(
                assert_safe_to_remove(Path::new(&bad)).is_err(),
                "expected refusal for {bad}"
            );
        }
    }

    #[test]
    fn allows_normal_child_paths() {
        let path = home().join("Library/Caches/com.example.test/item");
        assert!(assert_safe_to_remove(&path).is_ok());
    }

    #[test]
    fn permanently_removes_a_temp_file() {
        let dir = std::env::current_dir().unwrap().join("target/cmm-test-tmp");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("sample.txt");
        fs::write(&file, b"hello").unwrap();
        remove_one(&file, true).unwrap();
        assert!(!file.exists());
        let _ = fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod trash_tests {
    use super::*;

    #[test]
    fn moves_a_file_to_trash() {
        let dir = std::env::current_dir()
            .unwrap()
            .join("target/cmm-trash-tmp");
        let trash = dir.join("trash");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&trash).unwrap();
        std::env::set_var("CMM_TRASH_DIR", &trash);
        let name = format!("cmm-trash-test-{}.txt", std::process::id());
        let file = dir.join(&name);
        fs::write(&file, b"hello").unwrap();
        let action = remove_one(&file, false).unwrap();
        std::env::remove_var("CMM_TRASH_DIR");
        assert_eq!(action, "moved to Trash");
        assert!(!file.exists());
        assert!(
            trash.join(&name).exists(),
            "file was not found in the test Trash"
        );
        let _ = fs::remove_dir_all(&dir);
    }
}
