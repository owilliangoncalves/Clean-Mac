//! Harmless debris inside app data folders: the web caches of Chromium and Electron apps.
//!
//! Everything listed here is recreated by the app on its next launch and holds none of the user's
//! data. To keep it that way the scan is deliberately narrow:
//!
//! - only a fixed list of cache folder names, never `Service Worker/CacheStorage` (it can hold offline
//!   data), `IndexedDB`, `Local Storage`, cookies or anything else;
//! - only inside a folder that really looks like a Chromium profile (it has `Preferences`,
//!   `Local Storage`, ...), so an unrelated folder that happens to be called `Cache` is left alone;
//! - never while the app is running. The process list says which profile folders are in use
//!   (Chromium and Electron processes carry `--user-data-dir=<folder>`), and the name of the `.app` a
//!   process lives in is checked too; a live `SingletonLock` and a cache that changed in the last few
//!   minutes are skipped as well. If the process list cannot be read, nothing is listed.
//!
//! Besides app folders, the same kind of rebuilt-on-demand cache is listed from the per-user system cache
//! folder (`/private/var/folders/<xx>/<id>/C/`): the compiler's module cache and the shader and
//! media-analysis caches (see `fsx::SYSTEM_CACHE_NAMES`). Only those names, and nothing from `T/`.
//!
//! The caches of the media-analysis services live in their own containers
//! (`~/Library/Containers/<service>/Data/Library/Caches/<service>`): machine-learning programs compiled for
//! this Mac, rebuilt by the system on next use. Reading them needs Full Disk Access.
//!
//! One exception to "harmless": the downloaded media of Telegram (Mac App Store build) is listed for
//! review, never pre-selected. It comes back from the Telegram cloud, except for secret chats.

use crate::fsx;
use crate::model::{Category, Item, Risk};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{Duration, SystemTime};
use walkdir::WalkDir;

const GROUP: &str = "App Debris";

/// Folder names Chromium and Electron use for caches that are rebuilt on demand.
const CACHE_DIRS: &[&str] = &[
    "Cache",
    "Code Cache",
    "GPUCache",
    "DawnCache",
    "DawnGraphiteCache",
    "DawnWebGPUCache",
    "GrShaderCache",
    "GraphiteDawnCache",
    "ShaderCache",
    "CachedData",
    "component_crx_cache",
    "extensions_crx_cache",
];

/// What a Chromium profile folder contains; at least one of these must sit next to the cache.
const MARKERS: &[&str] = &[
    "Preferences",
    "Local State",
    "Local Storage",
    "Session Storage",
    "Cookies",
    "Network",
    "IndexedDB",
];

/// Apps the `ai` category already cleans.
const AI_APPS: &[&str] = &["Claude", "Codex", "Cursor", "Antigravity", "Gemini"];

/// Below this a cache is not worth a row in the list.
const MIN_SIZE: u64 = 1_000_000;
const MAX_DEPTH: usize = 5;
/// A cache touched this recently belongs to an app that is still running.
const FRESH: Duration = Duration::from_secs(300);

/// Services whose container cache holds only programs compiled for this Mac.
const CONTAINER_CACHES: &[&str] = &["com.apple.mediaanalysisd", "com.apple.photoanalysisd"];

/// Group container of the Telegram Mac App Store build: `<team id>.ru.keepcoder.Telegram`.
const TELEGRAM_GROUP_SUFFIX: &str = ".ru.keepcoder.Telegram";

fn has_marker(dir: &Path) -> bool {
    MARKERS.iter().any(|m| dir.join(m).exists())
}

/// Chromium creates `SingletonLock` as a symlink to `<host>-<pid>` while it runs.
fn lock_is_live(root: &Path) -> bool {
    let Ok(target) = fs::read_link(root.join("SingletonLock")) else {
        return false;
    };
    let target = target.to_string_lossy();
    let Some(pid) = target
        .rsplit('-')
        .next()
        .and_then(|p| p.parse::<i32>().ok())
    else {
        return false;
    };
    // kill(pid, 0) only checks that the process exists. EPERM still means it exists; when in doubt, skip.
    let rc = unsafe { libc::kill(pid, 0) };
    rc == 0 || std::io::Error::last_os_error().raw_os_error() == Some(libc::EPERM)
}

/// Is the app that owns `cache` running? Looks for a live lock at the cache's folder or above it.
fn app_is_running(support: &Path, cache: &Path) -> bool {
    let mut dir = cache.parent();
    while let Some(d) = dir {
        if d == support {
            break;
        }
        if lock_is_live(d) {
            return true;
        }
        dir = d.parent();
    }
    false
}

/// Apps without a lock file are caught by their cache having changed moments ago.
fn recently_touched(cache: &Path) -> bool {
    let newest = fs::read_dir(cache)
        .into_iter()
        .flatten()
        .filter_map(|e| e.ok())
        .filter_map(|e| e.metadata().ok()?.modified().ok())
        .chain(fs::metadata(cache).ok().and_then(|m| m.modified().ok()))
        .max();
    newest
        .and_then(|t| SystemTime::now().duration_since(t).ok())
        .map(|age| age < FRESH)
        .unwrap_or(false)
}

/// What is running right now, according to the process list.
#[derive(Debug, Default)]
pub struct Running {
    /// Folders passed to Chromium/Electron processes with `--user-data-dir=`.
    user_data_dirs: Vec<PathBuf>,
    /// Names of the `.app` bundles the running processes live in, lowercased.
    app_names: HashSet<String>,
    /// File names of the running executables, lowercased.
    executables: HashSet<String>,
}

impl Running {
    /// Reads `ps`. `None` when it cannot be read, in which case nothing is listed.
    ///
    /// This process and its parent are left out: our own command line names the paths being cleaned
    /// (`--only /Applications/X.app/...`), which would make every app look like it is running.
    pub fn now() -> Option<Self> {
        let out = Command::new("ps")
            .args(["-axww", "-o", "pid=,command="])
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let (me, parent) = unsafe { (libc::getpid(), libc::getppid()) };
        let text = String::from_utf8_lossy(&out.stdout);
        Some(Self::from_ps(&without_pids(&text, &[me, parent])))
    }

    /// A compiler is running, so its module cache may be in use.
    fn compiler_running(&self) -> bool {
        ["clang", "clang++", "swift-frontend", "xcodebuild"]
            .iter()
            .any(|c| self.executables.contains(*c))
    }

    pub fn app_is_open(&self, name: &str) -> bool {
        self.app_names.contains(&name.to_lowercase())
    }

    pub(crate) fn from_ps(output: &str) -> Self {
        const FLAG: &str = "--user-data-dir=";
        let mut dirs: Vec<PathBuf> = Vec::new();
        let mut names = HashSet::new();
        let mut executables = HashSet::new();
        for line in output.lines() {
            // The executable is the first word; its folders rarely have spaces, and a miss only means
            // the compiler check below is skipped (the recent-activity check still applies).
            if let Some(exe) = line
                .split_whitespace()
                .next()
                .and_then(|w| w.rsplit('/').next())
            {
                executables.insert(exe.to_lowercase());
            }
            if let Some(start) = line.find(FLAG) {
                let rest = &line[start + FLAG.len()..];
                // The folder may contain spaces ("Application Support"); it ends where the next flag begins.
                let value = rest
                    .split(" --")
                    .next()
                    .unwrap_or(rest)
                    .trim()
                    .trim_matches('"');
                if !value.is_empty() {
                    dirs.push(PathBuf::from(value.trim_end_matches('/')));
                }
            }
            for part in line.split('/') {
                if let Some(stem) = part.strip_suffix(".app") {
                    names.insert(stem.to_lowercase());
                }
            }
        }
        dirs.sort();
        dirs.dedup();
        Running {
            user_data_dirs: dirs,
            app_names: names,
            executables,
        }
    }

    /// Is the app that owns `cache` running? Compares by the app's folder under Application Support.
    fn owns(&self, support: &Path, cache: &Path) -> bool {
        let Some(app) = top_level(support, cache) else {
            return false;
        };
        self.app_names.contains(&app.to_lowercase())
            || self
                .user_data_dirs
                .iter()
                .any(|d| top_level(support, d).as_deref() == Some(app.as_str()))
    }
}

/// `ps -o pid=,command=` output as bare command lines, minus the given processes.
fn without_pids(output: &str, skip: &[i32]) -> String {
    output
        .lines()
        .filter_map(|line| {
            let line = line.trim_start();
            let (pid, command) = line.split_once(' ')?;
            (!skip.contains(&pid.parse::<i32>().ok()?)).then_some(command.trim_start())
        })
        .collect::<Vec<_>>()
        .join("\n")
}

/// First folder below Application Support: the app that owns the path.
fn top_level(support: &Path, path: &Path) -> Option<String> {
    path.strip_prefix(support)
        .ok()?
        .components()
        .next()
        .map(|c| c.as_os_str().to_string_lossy().to_string())
}

/// `/private/var/folders/<xx>/<id>/C/`, where the system keeps this user's caches.
fn user_cache_dir() -> Option<PathBuf> {
    // An isolated run (tests, `CMM_TRASH_DIR`) fakes HOME, but this folder is the real one: leave it alone.
    if std::env::var_os("CMM_TRASH_DIR").is_some_and(|v| !v.is_empty()) {
        return None;
    }
    let mut buf = [0 as libc::c_char; 1024];
    let n = unsafe { libc::confstr(libc::_CS_DARWIN_USER_CACHE_DIR, buf.as_mut_ptr(), buf.len()) };
    if n == 0 || n > buf.len() {
        return None;
    }
    let text = unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) }
        .to_str()
        .ok()?;
    PathBuf::from(text).canonicalize().ok()
}

pub fn scan_debris(home: &Path) -> Vec<Item> {
    match Running::now() {
        Some(running) => scan_debris_with(home, user_cache_dir().as_deref(), &running),
        // Without the process list there is no way to know an app is closed: list nothing.
        None => Vec::new(),
    }
}

fn scan_debris_with(home: &Path, cache_dir: Option<&Path>, running: &Running) -> Vec<Item> {
    let mut items = scan_support(home, running);
    items.extend(scan_telegram_media(home, running));
    items.extend(scan_container_caches(home));
    if let Some(dir) = cache_dir {
        items.extend(scan_system_caches(dir, running));
    }
    items.sort_by_key(|i| std::cmp::Reverse(i.size));
    items
}

/// The compiled-program cache inside the media-analysis services' containers.
fn scan_container_caches(home: &Path) -> Vec<Item> {
    let found: Vec<PathBuf> = CONTAINER_CACHES
        .iter()
        .map(|name| {
            home.join("Library/Containers")
                .join(name)
                .join("Data/Library/Caches")
                .join(name)
        })
        .filter(|p| p.is_dir() && !p.is_symlink() && !recently_touched(p))
        .collect();
    let sizes = fsx::sizes_for_paths(&found);
    found
        .into_iter()
        .filter_map(|path| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            (size >= MIN_SIZE).then(|| {
                Item::new(Category::Debris, GROUP, path, size)
                    .risk(Risk::Safe)
                    .note("Media analysis programs compiled for this Mac, rebuilt by the system on next use")
            })
        })
        .collect()
}

/// Compiler, shader and media-analysis caches in the per-user system cache folder.
fn scan_system_caches(cache_dir: &Path, running: &Running) -> Vec<Item> {
    let found: Vec<PathBuf> = fsx::SYSTEM_CACHE_NAMES
        .iter()
        .map(|name| cache_dir.join(name))
        .filter(|p| p.is_dir() && !p.is_symlink() && !recently_touched(p))
        .filter(|p| !(p.ends_with("clang") && running.compiler_running()))
        .collect();
    let sizes = fsx::sizes_for_paths(&found);
    found
        .into_iter()
        .filter_map(|path| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            if size < MIN_SIZE {
                return None;
            }
            let what = match path.file_name()?.to_str()? {
                "clang" => "Compiler module cache, rebuilt by the next build",
                "com.apple.metal" | "com.apple.metalfe" => {
                    "GPU shader cache, rebuilt the next time an app uses it"
                }
                _ => "Media analysis cache, rebuilt by the system in the background",
            };
            Some(
                Item::new(Category::Debris, GROUP, path, size)
                    .risk(Risk::Safe)
                    .note(what),
            )
        })
        .collect()
}

/// The downloaded media of Telegram, one item per account. Only while Telegram is closed.
fn scan_telegram_media(home: &Path, running: &Running) -> Vec<Item> {
    if running.app_is_open("Telegram") {
        return Vec::new();
    }
    let Ok(groups) = fs::read_dir(home.join("Library/Group Containers")) else {
        return Vec::new();
    };
    let mut found: Vec<PathBuf> = Vec::new();
    for group in groups.flatten() {
        if !group
            .file_name()
            .to_string_lossy()
            .ends_with(TELEGRAM_GROUP_SUFFIX)
        {
            continue;
        }
        let Ok(accounts) = fs::read_dir(group.path().join("appstore")) else {
            continue;
        };
        for account in accounts.flatten() {
            let media = account.path().join("postbox/media");
            if account
                .file_name()
                .to_string_lossy()
                .starts_with("account-")
                && media.is_dir()
                && !media.is_symlink()
                && !recently_touched(&media)
            {
                found.push(media);
            }
        }
    }
    let sizes = fsx::sizes_for_paths(&found);
    found
        .into_iter()
        .filter_map(|path| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            (size >= MIN_SIZE).then(|| {
                Item::new(Category::Debris, GROUP, path, size)
                    .risk(Risk::Review)
                    .note(
                        "Telegram: downloaded media. Comes back from the Telegram cloud, \
                         but media of secret chats is lost",
                    )
            })
        })
        .collect()
}

fn scan_support(home: &Path, running: &Running) -> Vec<Item> {
    let support = home.join("Library/Application Support");
    if !support.is_dir() {
        return Vec::new();
    }
    let mut found: Vec<PathBuf> = Vec::new();
    let mut it = WalkDir::new(&support)
        .max_depth(MAX_DEPTH)
        .follow_links(false)
        .into_iter();
    while let Some(entry) = it.next() {
        let Ok(entry) = entry else { continue };
        if !entry.file_type().is_dir() || entry.depth() == 0 {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        if entry.depth() == 1
            && (AI_APPS.contains(&name.as_str()) || name.starts_with("com.apple."))
        {
            it.skip_current_dir();
            continue;
        }
        if entry.depth() >= 2 && CACHE_DIRS.contains(&name.as_str()) {
            it.skip_current_dir(); // never look inside a cache
            let path = entry.path();
            let Some(parent) = path.parent() else {
                continue;
            };
            if has_marker(parent)
                && !running.owns(&support, path)
                && !app_is_running(&support, path)
                && !recently_touched(path)
            {
                found.push(path.to_path_buf());
            }
        }
    }

    let sizes = fsx::sizes_for_paths(&found);
    let items: Vec<Item> = found
        .into_iter()
        .filter_map(|path| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            if size < MIN_SIZE {
                return None;
            }
            let app = path
                .strip_prefix(&support)
                .ok()
                .and_then(|p| p.components().next())
                .map(|c| c.as_os_str().to_string_lossy().to_string())
                .unwrap_or_default();
            let kind = path
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();
            Some(
                Item::new(Category::Debris, GROUP, path, size)
                    .risk(Risk::Safe)
                    .note(format!(
                        "{app}: {kind}, recreated the next time the app opens"
                    )),
            )
        })
        .collect();
    items
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    static COUNTER: AtomicU32 = AtomicU32::new(0);
    const BIG: usize = 1_200_000;

    /// A throwaway home folder; nothing here touches the real one.
    struct Home(PathBuf);

    impl Home {
        fn new() -> Self {
            let n = COUNTER.fetch_add(1, Ordering::SeqCst);
            let dir = std::env::temp_dir().join(format!("cmm-debris-{}-{}", std::process::id(), n));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).unwrap();
            Home(dir.canonicalize().unwrap())
        }

        fn app(&self, rel: &str) -> PathBuf {
            self.0.join("Library/Application Support").join(rel)
        }

        fn file(&self, rel: &str, bytes: usize) {
            let path = self.app(rel);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, vec![b'x'; bytes]).unwrap();
        }

        /// Makes everything under `rel` look untouched for an hour.
        fn age(&self, rel: &str) {
            let when = SystemTime::now() - Duration::from_secs(3600);
            let mut all: Vec<PathBuf> = WalkDir::new(self.app(rel))
                .into_iter()
                .filter_map(|e| e.ok())
                .map(|e| e.into_path())
                .collect();
            all.reverse();
            for p in all {
                if let Ok(f) = fs::File::open(&p) {
                    let _ = f.set_modified(when);
                }
            }
        }

        fn names(&self) -> Vec<String> {
            self.names_with(&Running::default())
        }

        fn names_with(&self, running: &Running) -> Vec<String> {
            let support = self.0.join("Library/Application Support");
            let mut v: Vec<String> = scan_debris_with(&self.0, None, running)
                .iter()
                .map(|i| i.path.strip_prefix(&support).unwrap().display().to_string())
                .collect();
            v.sort();
            v
        }
    }

    impl Home {
        /// A Telegram account's media folder inside the group container.
        fn telegram(&self, bytes: usize) -> PathBuf {
            let media = self
                .0
                .join("Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram")
                .join("appstore/account-1/postbox/media");
            fs::create_dir_all(&media).unwrap();
            fs::write(media.join("telegram-cloud-document-1-a"), vec![b'x'; bytes]).unwrap();
            let when = SystemTime::now() - Duration::from_secs(3600);
            for p in [media.join("telegram-cloud-document-1-a"), media.clone()] {
                fs::File::open(p).unwrap().set_modified(when).unwrap();
            }
            media
        }
    }

    impl Drop for Home {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn web_caches_of_an_idle_electron_app_are_found() {
        let h = Home::new();
        h.file("AppOne/Preferences", 10);
        h.file("AppOne/Local Storage/leveldb/a", 100);
        h.file("AppOne/Cache/data", BIG);
        h.file("AppOne/Code Cache/js/data", BIG);
        h.file("AppOne/GPUCache/data", BIG);
        h.age("AppOne");
        assert_eq!(
            h.names(),
            vec!["AppOne/Cache", "AppOne/Code Cache", "AppOne/GPUCache"]
        );
        let items = scan_debris_with(&h.0, None, &Running::default());
        assert!(items.iter().all(|i| i.risk == Risk::Safe && !i.needs_root));
        assert!(items[0].note.starts_with("AppOne:"), "{}", items[0].note);
    }

    #[test]
    fn the_user_data_next_to_a_cache_is_never_listed() {
        let h = Home::new();
        h.file("AppOne/Preferences", 10);
        h.file("AppOne/Local Storage/leveldb/a", BIG);
        h.file("AppOne/IndexedDB/db/a", BIG);
        h.file("AppOne/Cookies", BIG);
        h.file("AppOne/Service Worker/CacheStorage/offline", BIG); // may hold offline data
        h.file("AppOne/Cache/data", BIG);
        h.age("AppOne");
        assert_eq!(h.names(), vec!["AppOne/Cache"]);
    }

    #[test]
    fn a_folder_called_cache_in_an_unrelated_app_is_left_alone() {
        let h = Home::new();
        h.file("SomeGame/Cache/assets", BIG); // no Chromium profile marker beside it
        h.age("SomeGame");
        assert!(h.names().is_empty());
    }

    #[test]
    fn an_app_that_is_running_is_skipped() {
        let h = Home::new();
        h.file("AppTwo/Preferences", 10);
        h.file("AppTwo/Cache/data", BIG);
        let lock = h.app("AppTwo/SingletonLock");
        std::os::unix::fs::symlink(format!("host-{}", std::process::id()), &lock).unwrap();
        h.age("AppTwo/Cache");
        assert!(h.names().is_empty());
    }

    #[test]
    fn a_stale_lock_from_a_crashed_app_does_not_block_cleaning() {
        let h = Home::new();
        h.file("AppTwo/Preferences", 10);
        h.file("AppTwo/Cache/data", BIG);
        std::os::unix::fs::symlink("host-2147483000", h.app("AppTwo/SingletonLock")).unwrap();
        h.age("AppTwo/Cache");
        assert_eq!(h.names(), vec!["AppTwo/Cache"]);
    }

    #[test]
    fn a_lock_at_the_root_of_a_browser_covers_its_profiles() {
        let h = Home::new();
        h.file("Vendor/Browser/Default/Preferences", 10);
        h.file("Vendor/Browser/Default/GPUCache/data", BIG);
        h.age("Vendor");
        assert_eq!(h.names(), vec!["Vendor/Browser/Default/GPUCache"]);
        let lock = h.app("Vendor/Browser/SingletonLock");
        std::os::unix::fs::symlink(format!("host-{}", std::process::id()), &lock).unwrap();
        assert!(h.names().is_empty());
    }

    #[test]
    fn a_cache_that_changed_a_moment_ago_is_skipped() {
        let h = Home::new();
        h.file("AppThree/Preferences", 10);
        h.file("AppThree/Cache/data", BIG); // fresh: never aged
        assert!(h.names().is_empty());
    }

    #[test]
    fn small_caches_ai_apps_and_apple_folders_are_not_listed() {
        let h = Home::new();
        h.file("Tiny/Preferences", 10);
        h.file("Tiny/Cache/data", 1000); // below the minimum
        h.file("Claude/Preferences", 10);
        h.file("Claude/Cache/data", BIG); // the `ai` category owns this one
        h.file("com.apple.thing/Preferences", 10);
        h.file("com.apple.thing/Cache/data", BIG);
        for a in ["Tiny", "Claude", "com.apple.thing"] {
            h.age(a);
        }
        assert!(h.names().is_empty());
    }

    #[test]
    fn symlinked_caches_are_not_followed() {
        let h = Home::new();
        h.file("AppOne/Preferences", 10);
        h.file("elsewhere/data", BIG);
        std::os::unix::fs::symlink(
            h.0.join("Library/Application Support/elsewhere"),
            h.app("AppOne/Cache"),
        )
        .unwrap();
        h.age("elsewhere");
        assert!(h.names().is_empty());
    }

    #[test]
    fn user_data_dirs_with_spaces_are_read_from_the_process_list() {
        let ps = "\
/Applications/SpacedApp.app/Contents/MacOS/SpacedApp
/Applications/SpacedApp.app/Contents/Frameworks/SpacedApp Helper.app/Contents/MacOS/SpacedApp Helper --type=gpu-process --user-data-dir=/Users/x/Library/Application Support/SpacedApp --gpu-preferences=UAAA
/Applications/SpacedApp.app/Contents/Frameworks/SpacedApp Helper (Renderer).app/Contents/MacOS/SpacedApp Helper (Renderer) --type=renderer --user-data-dir=/Users/x/Library/Application Support/SpacedApp
/usr/sbin/cfprefsd agent
";
        let r = Running::from_ps(ps);
        assert_eq!(
            r.user_data_dirs,
            vec![PathBuf::from(
                "/Users/x/Library/Application Support/SpacedApp"
            )]
        );
        assert!(r.app_names.contains("spacedapp"));
        assert!(r.app_names.contains("spacedapp helper (renderer)"));
    }

    #[test]
    fn an_app_found_by_its_profile_folder_is_skipped_as_a_whole() {
        // The case that slipped past the lock file check: SpacedApp uses `code.lock`, not SingletonLock.
        let h = Home::new();
        h.file("SpacedApp/Preferences", 10);
        h.file("SpacedApp/CachedData/a/data", BIG);
        h.file("SpacedApp/Cache/data", BIG);
        h.file("AppOne/Preferences", 10);
        h.file("AppOne/Cache/data", BIG);
        h.age("SpacedApp");
        h.age("AppOne");
        let ps = format!(
            "/Applications/SpacedApp.app/Contents/MacOS/SpacedApp Helper --user-data-dir={}/SpacedApp --type=gpu-process",
            h.0.join("Library/Application Support").display()
        );
        assert_eq!(h.names_with(&Running::from_ps(&ps)), vec!["AppOne/Cache"]);
    }

    #[test]
    fn an_app_found_only_by_its_bundle_name_is_skipped() {
        let h = Home::new();
        h.file("AppTwo/Preferences", 10);
        h.file("AppTwo/Cache/data", BIG);
        h.age("AppTwo");
        let ps = "/Applications/AppTwo.app/Contents/MacOS/AppTwo"; // no --user-data-dir anywhere
        assert!(h.names_with(&Running::from_ps(ps)).is_empty());
        assert_eq!(h.names_with(&Running::default()), vec!["AppTwo/Cache"]);
    }

    #[test]
    fn a_profile_inside_the_apps_folder_covers_the_whole_app() {
        let h = Home::new();
        h.file("Vendor/Browser/Default/Preferences", 10);
        h.file("Vendor/Browser/Default/GPUCache/data", BIG);
        h.file("Vendor/Browser/ShaderCache/data", BIG);
        h.age("Vendor");
        let ps = format!(
            "browser --user-data-dir={}/Vendor/Browser --type=renderer",
            h.0.join("Library/Application Support").display()
        );
        assert!(h.names_with(&Running::from_ps(&ps)).is_empty());
    }

    #[test]
    fn telegram_media_is_listed_for_review_when_closed() {
        let home = Home::new();
        let media = home.telegram(BIG);
        let items = scan_debris_with(&home.0, None, &Running::default());
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, media);
        assert_eq!(items[0].risk, Risk::Review);
        assert!(!items[0].needs_root);
    }

    #[test]
    fn telegram_media_is_skipped_while_telegram_runs() {
        let home = Home::new();
        home.telegram(BIG);
        let running = Running::from_ps("/Applications/Telegram.app/Contents/MacOS/Telegram");
        assert!(scan_debris_with(&home.0, None, &running).is_empty());
    }

    #[test]
    fn telegram_media_is_skipped_when_recently_touched_or_small() {
        let home = Home::new();
        let media = home.telegram(BIG);
        fs::write(media.join("fresh"), b"x").unwrap();
        assert!(scan_debris_with(&home.0, None, &Running::default()).is_empty());
        let small = Home::new();
        small.telegram(10);
        assert!(scan_debris_with(&small.0, None, &Running::default()).is_empty());
    }

    /// A throwaway `.../C/` folder with the given sub-folders, each holding `BIG` bytes and aged an hour.
    fn system_cache(home: &Home, names: &[&str]) -> PathBuf {
        let c = home.0.join("var-folders/C");
        let when = SystemTime::now() - Duration::from_secs(3600);
        for name in names {
            let d = c.join(name);
            fs::create_dir_all(&d).unwrap();
            fs::write(d.join("blob"), vec![b'x'; BIG]).unwrap();
            for p in [d.join("blob"), d.clone()] {
                fs::File::open(p).unwrap().set_modified(when).unwrap();
            }
        }
        c
    }

    fn base(items: &[Item]) -> Vec<String> {
        let mut v: Vec<String> = items
            .iter()
            .map(|i| i.path.file_name().unwrap().to_string_lossy().to_string())
            .collect();
        v.sort();
        v
    }

    #[test]
    fn system_caches_are_listed_as_safe_and_only_the_listed_names() {
        let home = Home::new();
        let c = system_cache(
            &home,
            &[
                "clang",
                "com.apple.metal",
                "com.apple.iconservices",
                "other",
            ],
        );
        let items = scan_debris_with(&home.0, Some(&c), &Running::default());
        assert_eq!(base(&items), ["clang", "com.apple.metal"]);
        assert!(items.iter().all(|i| i.risk == Risk::Safe && !i.needs_root));
    }

    #[test]
    fn clang_cache_is_skipped_while_a_compiler_runs() {
        let home = Home::new();
        let c = system_cache(&home, &["clang", "com.apple.metal"]);
        let running = Running::from_ps("/usr/bin/clang -c main.c\n/usr/sbin/cfprefsd");
        let items = scan_debris_with(&home.0, Some(&c), &running);
        assert_eq!(base(&items), ["com.apple.metal"]);
    }

    #[test]
    fn system_caches_are_skipped_when_recently_touched() {
        let home = Home::new();
        let c = system_cache(&home, &["com.apple.metal"]);
        fs::write(c.join("com.apple.metal/fresh"), b"x").unwrap();
        assert!(scan_debris_with(&home.0, Some(&c), &Running::default()).is_empty());
    }

    #[test]
    fn our_own_command_line_does_not_count_as_a_running_app() {
        let ps = "  100 /sbin/launchd\n  200 /x/cmm clean binaries --only /Applications/Fake.app/Contents/MacOS/fake\n  300 /Applications/Real.app/Contents/MacOS/real\n  201 /bin/zsh -c cmm --only /Applications/Fake.app/x";
        let running = Running::from_ps(&without_pids(ps, &[200, 201]));
        assert!(!running.app_is_open("Fake"));
        assert!(running.app_is_open("Real"));
    }

    #[test]
    fn media_analysis_container_caches_are_listed_and_nothing_else_in_the_container() {
        let home = Home::new();
        let cache = home
            .0
            .join("Library/Containers/com.apple.mediaanalysisd/Data/Library/Caches");
        let ours = cache.join("com.apple.mediaanalysisd/bundle/prog");
        let theirs = cache.join("com.apple.HomeKit/prog");
        for f in [&ours, &theirs] {
            fs::create_dir_all(f.parent().unwrap()).unwrap();
            fs::write(f, vec![b'x'; BIG]).unwrap();
        }
        let when = SystemTime::now() - Duration::from_secs(3600);
        for p in WalkDir::new(&cache)
            .into_iter()
            .flatten()
            .map(|e| e.into_path())
        {
            if let Ok(f) = fs::File::open(&p) {
                let _ = f.set_modified(when);
            }
        }
        let items = scan_debris_with(&home.0, None, &Running::default());
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].path, cache.join("com.apple.mediaanalysisd"));
        assert_eq!(items[0].risk, Risk::Safe);
    }
}
