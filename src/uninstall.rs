use crate::fsx;
use crate::model::{Category, Item, Risk};
use serde::Serialize;
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, Serialize)]
pub struct AppMeta {
    pub name: String,
    pub bundle_id: Option<String>,
    pub version: Option<String>,
    pub executable: Option<String>,
    pub path: PathBuf,
    pub size: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_used: Option<String>,
    pub system: bool,
}

fn app_dirs() -> Vec<PathBuf> {
    let mut dirs = vec![
        PathBuf::from("/Applications"),
        PathBuf::from("/Applications/Utilities"),
        PathBuf::from("/System/Applications"),
        PathBuf::from("/System/Applications/Utilities"),
    ];
    let home = fsx::home();
    dirs.push(home.join("Applications"));
    dirs
}

fn app_plist(app: &Path) -> Option<plist::Value> {
    plist::Value::from_file(app.join("Contents/Info.plist")).ok()
}

pub fn read_app(app: &Path) -> Option<AppMeta> {
    if !app.is_dir() || app.extension().map(|e| e != "app").unwrap_or(true) {
        return None;
    }
    let value = app_plist(app)?;
    let dict = value.as_dictionary()?;
    let stem = app
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "Unknown".to_string());
    let name = dict
        .get("CFBundleDisplayName")
        .and_then(|v| v.as_string())
        .or_else(|| dict.get("CFBundleName").and_then(|v| v.as_string()))
        .unwrap_or(&stem)
        .to_string();
    let bundle_id = dict
        .get("CFBundleIdentifier")
        .and_then(|v| v.as_string())
        .map(|s| s.to_string());
    let version = dict
        .get("CFBundleShortVersionString")
        .and_then(|v| v.as_string())
        .or_else(|| dict.get("CFBundleVersion").and_then(|v| v.as_string()))
        .map(|s| s.to_string());
    let executable = dict
        .get("CFBundleExecutable")
        .and_then(|v| v.as_string())
        .map(|s| s.to_string());
    let system = app.starts_with("/System");
    Some(AppMeta {
        name,
        bundle_id,
        version,
        executable,
        path: app.to_path_buf(),
        size: 0,
        last_used: None,
        system,
    })
}

pub fn installed_apps(include_system: bool, with_last_used: bool) -> Vec<AppMeta> {
    let mut seen = HashSet::new();
    let mut apps = Vec::new();
    for dir in app_dirs() {
        if dir.starts_with("/System") && !include_system {
            continue;
        }
        for path in fsx::read_dir_paths(&dir) {
            let candidates = if path.extension().map(|e| e == "app").unwrap_or(false) {
                vec![path]
            } else if path.is_dir() {
                fsx::read_dir_paths(&path)
                    .into_iter()
                    .filter(|p| p.extension().map(|e| e == "app").unwrap_or(false))
                    .collect()
            } else {
                Vec::new()
            };
            for app in candidates {
                if let Some(meta) = read_app(&app) {
                    if seen.insert(meta.path.clone()) {
                        apps.push(meta);
                    }
                }
            }
        }
    }
    let paths: Vec<PathBuf> = apps.iter().map(|a| a.path.clone()).collect();
    let sizes = fsx::sizes_for_paths(&paths);
    for app in &mut apps {
        app.size = sizes.get(&app.path).copied().unwrap_or(0);
        if with_last_used {
            app.last_used = last_used(&app.path);
        }
    }
    apps.sort_by_key(|a| std::cmp::Reverse(a.size));
    apps
}

fn last_used(app: &Path) -> Option<String> {
    let output = Command::new("mdls")
        .args(["-name", "kMDItemLastUsedDate", "-raw"])
        .arg(app)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout).trim().to_string();
    if text.is_empty() || text == "(null)" {
        None
    } else {
        Some(text)
    }
}

pub fn resolve_app(query: &str) -> anyhow::Result<AppMeta> {
    let direct = fsx::expand_tilde(query);
    if direct.exists() {
        if let Some(mut meta) = read_app(&direct) {
            meta.size = fsx::du_size(&meta.path);
            return Ok(meta);
        }
    }
    let q = query.to_ascii_lowercase();
    let apps = installed_apps(true, false);
    let matches: Vec<&AppMeta> = apps
        .iter()
        .filter(|a| {
            a.name.to_ascii_lowercase().contains(&q)
                || a.bundle_id
                    .as_deref()
                    .map(|b| b.to_ascii_lowercase().contains(&q))
                    .unwrap_or(false)
                || a.path.to_string_lossy().to_ascii_lowercase().contains(&q)
        })
        .collect();
    match matches.len() {
        0 => anyhow::bail!("no installed application matched '{query}'"),
        1 => Ok(matches[0].clone()),
        _ => {
            let names: Vec<String> = matches
                .iter()
                .take(10)
                .map(|a| format!("{} ({})", a.name, a.path.display()))
                .collect();
            anyhow::bail!(
                "'{query}' matches {} apps:\n  {}\nBe more specific.",
                matches.len(),
                names.join("\n  ")
            )
        }
    }
}

fn add_if_exists(out: &mut Vec<PathBuf>, path: PathBuf) {
    if path.exists() && !out.contains(&path) {
        out.push(path);
    }
}

fn add_matching(out: &mut Vec<PathBuf>, dir: &Path, needles: &[&str], min_needle_len: usize) {
    let needles: Vec<String> = needles
        .iter()
        .map(|s| s.to_ascii_lowercase())
        .filter(|s| s.len() >= min_needle_len)
        .collect();
    if needles.is_empty() || !dir.is_dir() {
        return;
    }
    for path in fsx::read_dir_paths(dir) {
        let name = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_ascii_lowercase();
        if needles.iter().any(|needle| name.contains(needle)) {
            add_if_exists(out, path);
        }
    }
}

/// True when `name` is `bundle` or one of its helpers, ignoring a file extension,
/// a `TEAMID.` prefix (group containers, application scripts) and `group.`.
fn in_bundle_family(name: &str, bundle: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    let mut rest = lower.as_str();
    if rest.len() > 11
        && rest.as_bytes()[10] == b'.'
        && rest[..10].bytes().all(|b| b.is_ascii_alphanumeric())
    {
        rest = &rest[11..];
    }
    rest = rest.strip_prefix("group.").unwrap_or(rest);
    let family = |candidate: &str| {
        candidate == bundle
            || candidate
                .strip_prefix(bundle)
                .is_some_and(|tail| tail.starts_with('.'))
    };
    family(rest)
        || Path::new(rest)
            .file_stem()
            .and_then(|s| s.to_str())
            .is_some_and(family)
}

/// Bundle ids of the other installed apps, so `com.example.App` never claims
/// the files of `com.example.App.Pro`.
fn other_bundle_ids(own: &str) -> Vec<String> {
    let mut ids = Vec::new();
    for dir in app_dirs() {
        for path in fsx::read_dir_paths(&dir) {
            let apps = if path.extension().is_some_and(|e| e == "app") {
                vec![path]
            } else if path.is_dir() {
                fsx::read_dir_paths(&path)
            } else {
                Vec::new()
            };
            for app in apps {
                if let Some(id) = read_app(&app).and_then(|m| m.bundle_id) {
                    let id = id.to_ascii_lowercase();
                    if id != own && id.starts_with(own) {
                        ids.push(id);
                    }
                }
            }
        }
    }
    ids
}

fn add_bundle_family(out: &mut Vec<PathBuf>, dir: &Path, bundle: &str, others: &[String]) {
    for path in fsx::read_dir_paths(dir) {
        let name = path.file_name().unwrap_or_default().to_string_lossy();
        if in_bundle_family(&name, bundle)
            && !others.iter().any(|other| in_bundle_family(&name, other))
        {
            add_if_exists(out, path);
        }
    }
}

pub fn find_app_leftovers(meta: &AppMeta) -> Vec<Item> {
    let home = fsx::home();
    let name = meta.name.to_ascii_lowercase();
    let bundle = meta
        .bundle_id
        .clone()
        .unwrap_or_default()
        .to_ascii_lowercase();
    let mut needles: Vec<&str> = Vec::new();
    if !name.is_empty() {
        needles.push(name.as_str());
    }
    if !bundle.is_empty() {
        needles.push(bundle.as_str());
    }

    let mut paths = Vec::new();

    // User-level locations. A bundle id also owns its helpers and extensions
    // (`<id>.Helper`, `<id>.Extension`), so match the whole family.
    let others = other_bundle_ids(&bundle);
    if !bundle.is_empty() {
        for dir in [
            "Library/Application Support",
            "Library/Caches",
            "Library/Preferences",
            "Library/Preferences/ByHost",
            "Library/Saved Application State",
            "Library/Cookies",
            "Library/Containers",
            "Library/Group Containers",
            "Library/Application Scripts",
            "Library/HTTPStorages",
            "Library/WebKit",
        ] {
            add_bundle_family(&mut paths, &home.join(dir), &bundle, &others);
        }
    }
    if name.len() >= 4 {
        add_if_exists(
            &mut paths,
            home.join("Library/Application Support").join(&meta.name),
        );
        add_if_exists(&mut paths, home.join("Library/Caches").join(&meta.name));
        add_if_exists(&mut paths, home.join("Library/Logs").join(&meta.name));
    }
    add_matching(
        &mut paths,
        &home.join("Library/Logs/DiagnosticReports"),
        &needles,
        4,
    );
    add_matching(
        &mut paths,
        &home.join("Library/Logs/CrashReporter"),
        &needles,
        4,
    );
    add_matching(
        &mut paths,
        &home.join("Library/Application Support/CrashReporter"),
        &needles,
        4,
    );
    add_matching(
        &mut paths,
        &home.join("Library/Caches/SentryCrash"),
        &needles,
        4,
    );
    add_matching(&mut paths, &home.join("Library/LaunchAgents"), &needles, 4);
    add_matching(
        &mut paths,
        &home.join("Library/Group Containers"),
        &needles,
        4,
    );
    add_matching(
        &mut paths,
        &home.join("Library/Preferences/ByHost"),
        &needles,
        4,
    );

    // System-level locations (may need sudo).
    if !bundle.is_empty() {
        for dir in [
            "/Library/Caches",
            "/Library/Preferences",
            "/Library/Application Support",
        ] {
            add_bundle_family(&mut paths, Path::new(dir), &bundle, &others);
        }
    }
    if name.len() >= 4 {
        add_if_exists(
            &mut paths,
            PathBuf::from("/Library/Application Support").join(&meta.name),
        );
        add_if_exists(&mut paths, PathBuf::from("/Library/Logs").join(&meta.name));
        add_if_exists(
            &mut paths,
            PathBuf::from("/Library/PDF Services").join(&meta.name),
        );
        add_if_exists(
            &mut paths,
            PathBuf::from("/Library/Documentation/Applications").join(&meta.name),
        );
    }
    add_matching(&mut paths, Path::new("/Library/LaunchAgents"), &needles, 4);
    add_matching(&mut paths, Path::new("/Library/LaunchDaemons"), &needles, 4);
    add_matching(
        &mut paths,
        Path::new("/Library/PrivilegedHelperTools"),
        &needles,
        4,
    );

    // Audio plugins are sometimes installed by app installers.
    if name.len() >= 4 {
        for root in [
            Path::new("/Library/Audio/Plug-Ins/Components"),
            Path::new("/Library/Audio/Plug-Ins/VST"),
            Path::new("/Library/Audio/Plug-Ins/VST3"),
        ] {
            add_matching(&mut paths, root, &needles, 4);
        }
    }

    let sizes = fsx::sizes_for_paths(&paths);
    paths
        .into_iter()
        .map(|path| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            let root = !path.starts_with(&home) && path.starts_with("/Library");
            Item::new(Category::Leftovers, "Application Files", path, size)
                .risk(Risk::Review)
                .root(root)
                .note("related to the selected application")
        })
        .collect()
}

fn related_to_installed(name: &str, installed: &HashSet<String>) -> bool {
    if installed.contains(name) {
        return true;
    }
    installed
        .iter()
        .any(|id| id.starts_with(&format!("{name}.")) || name.starts_with(&format!("{id}.")))
}

fn looks_like_bundle_id(name: &str) -> bool {
    name.matches('.').count() >= 2
}

fn system_prefix(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    lower.starts_with("com.apple.")
        || lower.starts_with("com.apple.")
        || lower.starts_with("group.com.apple.")
        || lower.starts_with("system.")
}

pub fn installed_bundle_ids() -> HashSet<String> {
    installed_apps(true, false)
        .into_iter()
        .filter_map(|a| a.bundle_id)
        .collect()
}

/// Heuristic orphaned-files scan: bundle identifiers in common per-app locations
/// that no installed application declares.
pub fn scan_leftovers() -> (Vec<Item>, Vec<String>) {
    let home = fsx::home();
    let installed = installed_bundle_ids();
    let installed_names: HashSet<String> = installed_apps(true, false)
        .into_iter()
        .map(|a| a.name.to_ascii_lowercase())
        .collect();
    let mut candidates: Vec<(PathBuf, &'static str)> = Vec::new();

    let caches = home.join("Library/Caches");
    for path in fsx::read_dir_paths(&caches) {
        let name = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        if !looks_like_bundle_id(&name)
            || related_to_installed(&name, &installed)
            || system_prefix(&name)
        {
            continue;
        }
        candidates.push((path, "cache directory with no installed app"));
    }

    let support = home.join("Library/Application Support");
    for path in fsx::read_dir_paths(&support) {
        let name = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        let lower = name.to_ascii_lowercase();
        if !looks_like_bundle_id(&name)
            || related_to_installed(&name, &installed)
            || system_prefix(&name)
        {
            continue;
        }
        if installed_names.contains(&lower) {
            continue;
        }
        candidates.push((path, "support directory with no installed app"));
    }

    let prefs = home.join("Library/Preferences");
    for path in fsx::read_dir_paths(&prefs) {
        if path.extension().map(|e| e != "plist").unwrap_or(true) {
            continue;
        }
        let stem = path
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        if !looks_like_bundle_id(&stem)
            || related_to_installed(&stem, &installed)
            || system_prefix(&stem)
        {
            continue;
        }
        let has_partner = caches.join(&stem).exists() || support.join(&stem).exists();
        if has_partner {
            candidates.push((path, "preference file with no installed app"));
        }
    }

    let containers = home.join("Library/Containers");
    for path in fsx::read_dir_paths(&containers) {
        let name = path
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        if !looks_like_bundle_id(&name)
            || related_to_installed(&name, &installed)
            || system_prefix(&name)
        {
            continue;
        }
        candidates.push((path, "sandbox container with no installed app"));
    }

    let paths: Vec<PathBuf> = candidates.iter().map(|(p, _)| p.clone()).collect();
    let sizes = fsx::sizes_for_paths(&paths);
    let mut items: Vec<Item> = candidates
        .into_iter()
        .map(|(path, note)| {
            let size = sizes.get(&path).copied().unwrap_or(0);
            Item::new(Category::Leftovers, "App Leftovers", path, size)
                .risk(Risk::Review)
                .note(note)
        })
        .collect();
    items.retain(|i| i.size > 0);
    let warnings = vec![
        "Leftover detection is heuristic. Some files may belong to helpers or apps installed outside /Applications."
            .to_string(),
    ];
    (items, warnings)
}

/// `lsappinfo` prints a line for a running app and nothing otherwise. Unlike an
/// AppleScript `tell application`, it never launches the app.
fn is_running(meta: &AppMeta) -> bool {
    if let Some(bundle) = &meta.bundle_id {
        if let Ok(out) = Command::new("lsappinfo")
            .args(["find", &format!("bundleid={bundle}")])
            .output()
        {
            if out.status.success() {
                return !String::from_utf8_lossy(&out.stdout).trim().is_empty();
            }
        }
    }
    meta.executable
        .as_deref()
        .map(|exe| {
            Command::new("pgrep")
                .args(["-x", exe])
                .status()
                .map(|s| s.success())
                .unwrap_or(false)
        })
        .unwrap_or(false)
}

/// Returns true when the app is not running afterwards. A closed app is left
/// alone: asking it to quit would launch it and recreate its caches.
pub fn quit_app(meta: &AppMeta) -> bool {
    if !is_running(meta) {
        return true;
    }
    let mut asked = false;
    if let Some(bundle) = &meta.bundle_id {
        let escaped = bundle.replace('\\', "\\\\").replace('"', "\\\"");
        asked = Command::new("osascript")
            .args(["-e", &format!("tell application id \"{escaped}\" to quit")])
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
    }
    if !asked {
        if let Some(exe) = &meta.executable {
            let _ = Command::new("pkill").args(["-x", exe]).status();
        }
    }
    // Wait for the process to really exit (up to 5s) so it cannot rewrite
    // its caches after they were removed.
    for _ in 0..25 {
        if !is_running(meta) {
            return true;
        }
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundle_family_covers_helpers_and_team_prefixed_dirs() {
        let id = "com.example.app5";
        for name in [
            "com.example.App5",
            "com.example.App5.Helper",
            "com.example.App5.plist",
            "com.example.App5.Helper.binarycookies",
            "com.example.App5.Extension",
            "TEAM123456.com.example.App5",
            "TEAM123456.com.example.App5.CLI",
            "group.com.example.App5",
        ] {
            assert!(in_bundle_family(name, id), "{name}");
        }
        for name in ["com.example.App4", "com.example.App55", "com.example"] {
            assert!(!in_bundle_family(name, id), "{name}");
        }
    }
}
