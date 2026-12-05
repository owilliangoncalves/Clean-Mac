use crate::fsx;
use crate::model::{Category, Item, Risk};
use crate::util;
use anyhow::Result;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use walkdir::{DirEntry, WalkDir};

#[derive(Debug, Clone)]
pub struct ScanOptions {
    pub downloads_older_days: u64,
    pub downloads_min_size: u64,
    pub large_min_size: u64,
    pub large_older_days: u64,
    pub large_limit: usize,
    pub large_path: Option<PathBuf>,
    pub xcode_archives: bool,
    pub include_latest_backups: bool,
    pub include_simulators: bool,
    pub languages_keep: Vec<String>,
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self {
            downloads_older_days: 30,
            downloads_min_size: 10 * 1024 * 1024,
            large_min_size: 500 * 1024 * 1024,
            large_older_days: 180,
            large_limit: 50,
            large_path: None,
            xcode_archives: false,
            include_latest_backups: false,
            include_simulators: false,
            languages_keep: Vec::new(),
        }
    }
}

pub struct ScanOutput {
    pub items: Vec<Item>,
    pub warnings: Vec<String>,
}

pub fn scan_categories(categories: &[Category], opts: &ScanOptions) -> Result<ScanOutput> {
    let mut items = Vec::new();
    let mut warnings = Vec::new();
    for category in categories {
        match category {
            Category::Cache => items.extend(scan_user_cache()),
            Category::Logs => items.extend(scan_user_logs()),
            Category::System => {
                let (mut got, mut warn) = scan_system();
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Xcode => {
                let (mut got, mut warn) = scan_xcode(opts);
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Backups => {
                let (mut got, mut warn) = scan_backups(opts);
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Ai => items.extend(scan_ai()),
            Category::Models => {
                let (mut got, mut warn) = crate::models::scan_local_models();
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Mail => items.extend(scan_mail()),
            Category::Trash => items.extend(scan_trash()),
            Category::Downloads => items.extend(scan_downloads(opts)),
            Category::Large => items.extend(scan_large(opts)),
            Category::Quarantine => items.extend(scan_quarantine()),
            Category::Broken => items.extend(scan_broken()),
            Category::Languages => {
                let (mut got, mut warn) = scan_languages(opts);
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Binaries => items.extend(scan_binaries()),
            Category::Leftovers => {
                let (mut got, mut warn) = crate::uninstall::scan_leftovers();
                items.append(&mut got);
                warnings.append(&mut warn);
            }
            Category::Debris => items.extend(crate::debris::scan_debris(&fsx::home())),
            Category::Apps | Category::Protection => {}
        }
    }
    Ok(ScanOutput { items, warnings })
}

fn items_from_paths(
    category: Category,
    group: &str,
    paths: Vec<PathBuf>,
    risk: Risk,
    needs_root: bool,
) -> Vec<Item> {
    let sizes = fsx::sizes_for_paths(&paths);
    let mut out = Vec::new();
    for path in paths {
        let size = sizes.get(&path).copied().unwrap_or(0);
        if size == 0 && !path.is_file() {
            continue;
        }
        let mut item = Item::new(category, group, path.clone(), size)
            .risk(risk)
            .root(needs_root);
        if let Some(note) = fsx::write_permission_warning(&path) {
            item = item.note(note);
        }
        out.push(item);
    }
    out
}

fn children(dir: &Path) -> Vec<PathBuf> {
    fsx::read_dir_paths(dir)
        .into_iter()
        .filter(|p| {
            p.file_name()
                .map(|n| !n.to_string_lossy().starts_with('.'))
                .unwrap_or(false)
        })
        .collect()
}

fn scan_user_cache() -> Vec<Item> {
    let root = fsx::home().join("Library/Caches");
    let excludes = [
        "CloudKit",
        "com.apple.bird",
        "com.apple.CloudDocs",
        "com.apple.iconservices.store",
        "com.apple.HomeKit",
        "FamilyCircle",
    ];
    let paths: Vec<PathBuf> = children(&root)
        .into_iter()
        .filter(|p| {
            let name = p.file_name().unwrap_or_default().to_string_lossy();
            !excludes.iter().any(|e| name == *e)
        })
        .collect();
    items_from_paths(
        Category::Cache,
        "User Cache Files",
        paths,
        Risk::Safe,
        false,
    )
}

fn scan_user_logs() -> Vec<Item> {
    let home = fsx::home();
    let roots = [
        home.join("Library/Logs"),
        home.join("Library/Logs/DiagnosticReports"),
        home.join("Library/Logs/CrashReporter"),
    ];
    let mut paths = Vec::new();
    for root in roots {
        for path in children(&root) {
            paths.push(path);
        }
    }
    items_from_paths(Category::Logs, "User Log Files", paths, Risk::Safe, false)
}

fn scan_system() -> (Vec<Item>, Vec<String>) {
    let mut warnings = Vec::new();
    let mut paths = Vec::new();
    for root in [Path::new("/Library/Caches"), Path::new("/Library/Logs")] {
        for path in children(root) {
            paths.push(path);
        }
    }
    let var_log = Path::new("/private/var/log");
    let cutoff = std::time::SystemTime::now() - std::time::Duration::from_secs(7 * 86_400);
    for path in children(var_log) {
        if let Ok(meta) = fs::symlink_metadata(&path) {
            if meta.is_file() {
                if let Ok(modified) = meta.modified() {
                    if modified < cutoff {
                        paths.push(path);
                    }
                }
            } else if meta.is_dir() && path.ends_with("asl") {
                paths.push(path);
            }
        }
    }
    let mut items = items_from_paths(
        Category::System,
        "System Cache & Log Files",
        paths,
        Risk::Safe,
        true,
    );
    for item in &mut items {
        // Root-owned and regenerable: a copy in the user's Trash would only need a
        // password to empty and would not free the space.
        item.permanent_only = true;
        item.note = if fsx::write_permission_warning(&item.path).is_some() {
            "requires administrator rights; removed permanently".to_string()
        } else {
            "removed permanently".to_string()
        };
    }
    if !items.is_empty() && !util::is_root() {
        warnings.push(
            "system caches and logs require sudo; `cmm clean system --yes` will ask for your password"
                .to_string(),
        );
    }
    (items, warnings)
}

fn scan_xcode(opts: &ScanOptions) -> (Vec<Item>, Vec<String>) {
    let home = fsx::home();
    let dev = home.join("Library/Developer");
    let mut paths: Vec<(PathBuf, Risk, &'static str)> = Vec::new();

    let derived = dev.join("Xcode/DerivedData");
    for path in children(&derived) {
        paths.push((
            path,
            Risk::Safe,
            "build products and indexes; regenerated by Xcode",
        ));
    }
    for folder in [
        "Xcode/iOS DeviceSupport",
        "Xcode/macOS DeviceSupport",
        "Xcode/watchOS DeviceSupport",
        "Xcode/tvOS DeviceSupport",
    ] {
        for path in children(&dev.join(folder)) {
            paths.push((path, Risk::Safe, "debug symbols for old device versions"));
        }
    }
    for folder in ["Xcode/DocumentationCache", "Xcode/UserData/Previews"] {
        for path in children(&dev.join(folder)) {
            paths.push((path, Risk::Safe, "Xcode cache"));
        }
    }
    for path in children(&dev.join("CoreSimulator/Caches")) {
        paths.push((path, Risk::Safe, "CoreSimulator cache"));
    }
    if opts.xcode_archives {
        for path in children(&dev.join("Xcode/Archives")) {
            paths.push((
                path,
                Risk::Caution,
                "archived builds may be needed for App Store uploads",
            ));
        }
    }
    if opts.include_simulators {
        for path in children(&dev.join("CoreSimulator/Devices")) {
            paths.push((path, Risk::Caution, "simulator device data"));
        }
    }

    let all: Vec<PathBuf> = paths.iter().map(|(p, _, _)| p.clone()).collect();
    let sizes = fsx::sizes_for_paths(&all);
    let mut items = Vec::new();
    for (path, risk, note) in paths {
        let size = sizes.get(&path).copied().unwrap_or(0);
        items.push(
            Item::new(Category::Xcode, "Xcode Junk", path, size)
                .risk(risk)
                .note(note),
        );
    }
    let mut warnings = Vec::new();
    if !opts.xcode_archives && dev.join("Xcode/Archives").is_dir() {
        warnings.push(
            "Xcode Archives were skipped (user data). Add --xcode-archives to include them."
                .to_string(),
        );
    }
    (items, warnings)
}

fn scan_backups(opts: &ScanOptions) -> (Vec<Item>, Vec<String>) {
    let root = fsx::home().join("Library/Application Support/MobileSync/Backup");
    let mut entries: Vec<(PathBuf, String, std::time::SystemTime, u64)> = Vec::new();
    for path in fsx::read_dir_paths(&root) {
        if !fsx::is_dir(&path) {
            continue;
        }
        let info = path.join("Info.plist");
        let mut device = path
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        let mut modified = fs::metadata(&path)
            .and_then(|m| m.modified())
            .unwrap_or(std::time::UNIX_EPOCH);
        if let Ok(value) = plist::Value::from_file(&info) {
            if let Some(dict) = value.as_dictionary() {
                if let Some(name) = dict.get("Device Name").and_then(|v| v.as_string()) {
                    device = name.to_string();
                }
                if let Ok(m) = fs::metadata(&info).and_then(|m| m.modified()) {
                    modified = m;
                }
            }
        }
        entries.push((path, device, modified, 0));
    }

    let mut latest: HashMap<String, std::time::SystemTime> = HashMap::new();
    for (_, device, modified, _) in &entries {
        let entry = latest.entry(device.clone()).or_insert(*modified);
        if *modified > *entry {
            *entry = *modified;
        }
    }

    let paths: Vec<PathBuf> = entries.iter().map(|(p, _, _, _)| p.clone()).collect();
    let sizes = fsx::sizes_for_paths(&paths);
    let mut items = Vec::new();
    for (path, device, modified, _) in entries {
        let size = sizes.get(&path).copied().unwrap_or(0);
        let is_latest = latest.get(&device).copied() == Some(modified);
        let note = format!(
            "{} backup from {}{}",
            device,
            util::format_time(modified),
            if is_latest {
                " (latest backup for this device)"
            } else {
                ""
            }
        );
        let mut item = Item::new(Category::Backups, "iOS Device Backups", path, size)
            .risk(Risk::Review)
            .note(note)
            .keep_latest(is_latest);
        if is_latest && !opts.include_latest_backups {
            item.note
                .push_str(" — skipped unless --include-latest is used");
        }
        items.push(item);
    }
    let mut warnings = Vec::new();
    if !opts.include_latest_backups {
        warnings.push(
            "the most recent backup for each device is protected. Add --include-latest to include it."
                .to_string(),
        );
    }
    (items, warnings)
}

fn scan_ai() -> Vec<Item> {
    let home = fsx::home();
    let mut candidates: Vec<(PathBuf, &'static str, Risk, &'static str)> = Vec::new();
    let electron_caches = [
        "Cache",
        "Code Cache",
        "GPUCache",
        "DawnCache",
        "DawnGraphiteCache",
        "DawnWebGPUCache",
        "GrShaderCache",
        "GraphiteDawnCache",
        "CachedData",
        "Service Worker/CacheStorage",
        "component_crx_cache",
        "extensions_crx_cache",
    ];
    let bases = [
        home.join("Library/Application Support/Claude"),
        home.join("Library/Application Support/Codex"),
        home.join("Library/Application Support/Cursor"),
        home.join("Library/Application Support/Antigravity"),
        home.join("Library/Application Support/Gemini"),
    ];
    for base in &bases {
        for sub in electron_caches {
            let path = base.join(sub);
            if path.exists() {
                candidates.push((path, "AI Junk Files", Risk::Safe, "Electron/browser cache"));
            }
        }
        let logs = base.join("logs");
        if logs.exists() {
            candidates.push((logs, "AI Junk Files", Risk::Safe, "application logs"));
        }
    }

    let gemini_profile = home.join(".gemini/antigravity-browser-profile");
    for sub in electron_caches {
        let path = gemini_profile.join(sub);
        if path.exists() {
            candidates.push((
                path,
                "AI Junk Files",
                Risk::Safe,
                "Antigravity browser cache",
            ));
        }
        let path = gemini_profile.join("Default").join(sub);
        if path.exists() {
            candidates.push((
                path,
                "AI Junk Files",
                Risk::Safe,
                "Antigravity browser cache",
            ));
        }
    }
    let chrome_profile = home.join(".cache/chrome-devtools-mcp/chrome-profile");
    for sub in electron_caches {
        let path = chrome_profile.join("Default").join(sub);
        if path.exists() {
            candidates.push((
                path,
                "AI Junk Files",
                Risk::Safe,
                "Chrome DevTools MCP cache",
            ));
        }
        let path = chrome_profile.join(sub);
        if path.exists() {
            candidates.push((
                path,
                "AI Junk Files",
                Risk::Safe,
                "Chrome DevTools MCP cache",
            ));
        }
    }

    for (path, note) in [
        (home.join("Library/Logs/Claude"), "Claude logs"),
        (home.join("Library/Logs/Cursor"), "Cursor logs"),
        (home.join("Library/Logs/Antigravity"), "Antigravity logs"),
        (home.join(".codex/cache"), "Codex cache"),
        (home.join(".codex/log"), "Codex logs"),
        (home.join(".codex/tmp"), "Codex temporary files"),
        (
            home.join(".claude/shell-snapshots"),
            "Claude shell snapshots",
        ),
        (home.join(".claude/telemetry"), "Claude telemetry"),
        (
            home.join(".claude/plugins/install-counts-cache.json"),
            "Claude plugin cache metadata",
        ),
        (home.join(".claude/stats-cache.json"), "Claude stats cache"),
        (
            home.join(".claude/mcp-needs-auth-cache.json"),
            "Claude MCP cache metadata",
        ),
        (home.join(".cache/claude-cli-nodejs"), "Claude CLI cache"),
    ] {
        if path.exists() {
            candidates.push((path, "AI Junk Files", Risk::Safe, note));
        }
    }

    // Stale CLI versions: keep the newest directory in each version store.
    for store in [
        home.join(".local/share/claude/versions"),
        home.join(".local/share/cursor-agent/versions"),
    ] {
        let mut versions = fsx::read_dir_paths(&store);
        versions.sort();
        if versions.len() > 1 {
            for old in versions.iter().take(versions.len() - 1) {
                candidates.push((
                    old.clone(),
                    "AI Stale Versions",
                    Risk::Review,
                    "older CLI version; newest version is kept",
                ));
            }
        }
    }

    let paths: Vec<PathBuf> = candidates.iter().map(|(p, _, _, _)| p.clone()).collect();
    let sizes = fsx::sizes_for_paths(&paths);
    let mut items = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for (path, group, risk, note) in candidates {
        if !seen.insert(path.clone()) {
            continue;
        }
        let size = sizes.get(&path).copied().unwrap_or(0);
        if size == 0 {
            continue;
        }
        items.push(
            Item::new(Category::Ai, group, path, size)
                .risk(risk)
                .note(note),
        );
    }
    items
}

fn scan_mail() -> Vec<Item> {
    let root = fsx::home().join("Library/Containers/com.apple.mail/Data/Library/Mail Downloads");
    let paths = if root.is_dir() {
        children(&root)
    } else {
        Vec::new()
    };
    items_from_paths(
        Category::Mail,
        "Mail Attachments",
        paths,
        Risk::Review,
        false,
    )
}

fn scan_trash() -> Vec<Item> {
    let home = fsx::home();
    let uid = fsx::real_uid().to_string();
    let mut out = Vec::new();

    let local = home.join(".Trash");
    for path in fsx::read_dir_paths(&local) {
        out.push(
            Item::new(Category::Trash, "Trash Bins", path, 0)
                .permanent(true)
                .note("already in Trash; cleaned permanently"),
        );
    }

    let volumes = Path::new("/Volumes");
    for volume in fsx::read_dir_paths(volumes) {
        if !volume.is_dir() {
            continue;
        }
        let vol_name = volume
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        for trash in [volume.join(".Trashes").join(&uid), volume.join(".Trash")] {
            if !trash.is_dir() {
                continue;
            }
            for path in fsx::read_dir_paths(&trash) {
                out.push(
                    Item::new(Category::Trash, "Mounted Trash Bins", path, 0)
                        .permanent(true)
                        .note(format!("on volume {vol_name}; cleaned permanently")),
                );
            }
        }
    }

    for icloud in [
        home.join("Library/Mobile Documents/.Trash"),
        home.join("Library/Mobile Documents/com~apple~CloudDocs/.Trash"),
    ] {
        for path in fsx::read_dir_paths(&icloud) {
            out.push(
                Item::new(Category::Trash, "Trash Bins", path, 0)
                    .permanent(true)
                    .note("iCloud Drive trash; cleaned permanently"),
            );
        }
    }

    let paths: Vec<PathBuf> = out.iter().map(|i| i.path.clone()).collect();
    let sizes = fsx::sizes_for_paths(&paths);
    for item in &mut out {
        item.size = sizes.get(&item.path).copied().unwrap_or(0);
    }
    out.retain(|i| i.size > 0);
    out
}

fn scan_downloads(opts: &ScanOptions) -> Vec<Item> {
    let root = fsx::home().join("Downloads");
    let mut installers = Vec::new();
    let mut archives = Vec::new();
    let mut other = Vec::new();
    for path in children(&root) {
        let meta = match fs::symlink_metadata(&path) {
            Ok(m) => m,
            Err(_) => continue,
        };
        if !meta.is_file() || meta.len() < opts.downloads_min_size {
            continue;
        }
        let modified = match meta.modified() {
            Ok(m) => m,
            Err(_) => continue,
        };
        let age = util::age_days(modified);
        if age < opts.downloads_older_days {
            continue;
        }
        let ext = path
            .extension()
            .map(|s| s.to_string_lossy().to_ascii_lowercase())
            .unwrap_or_default();
        let item = Item::new(Category::Downloads, "", path.clone(), meta.len())
            .risk(Risk::Review)
            .note(format!("{} days old", age));
        match ext.as_str() {
            "dmg" | "pkg" | "mpkg" | "iso" => installers.push(item),
            "zip" | "rar" | "7z" | "tar" | "gz" | "tgz" | "bz2" | "xz" | "zst" => {
                archives.push(item)
            }
            _ => other.push(item),
        }
    }
    for item in installers.iter_mut() {
        item.group = "Downloads — Installers".to_string();
    }
    for item in archives.iter_mut() {
        item.group = "Downloads — Archives".to_string();
    }
    for item in other.iter_mut() {
        item.group = "Downloads — Other".to_string();
    }
    let mut all = installers;
    all.extend(archives);
    all.extend(other);
    all
}

fn should_skip_large_dir(entry: &DirEntry) -> bool {
    if !entry.file_type().is_dir() {
        return false;
    }
    let name = entry.file_name().to_string_lossy();
    if entry.depth() > 0 && name.starts_with('.') {
        return true;
    }
    matches!(
        name.as_ref(),
        "Library"
            | "Applications"
            | "node_modules"
            | "Caches"
            | ".Trash"
            | ".Trashes"
            | "Photos Library.photoslibrary"
            | "Music Library.musiclibrary"
            | "TV Library.tvlibrary"
            | "System"
            | "Volumes"
            | "private"
            | "usr"
            | "bin"
            | "sbin"
    )
}

fn scan_large(opts: &ScanOptions) -> Vec<Item> {
    let root = opts.large_path.clone().unwrap_or_else(fsx::home);
    let mut found: Vec<(PathBuf, u64, std::time::SystemTime)> = Vec::new();
    for entry in WalkDir::new(&root)
        .follow_links(false)
        .into_iter()
        .filter_entry(|e| !should_skip_large_dir(e))
        .filter_map(|e| e.ok())
    {
        if !entry.file_type().is_file() {
            continue;
        }
        let meta = match entry.metadata() {
            Ok(m) => m,
            Err(_) => continue,
        };
        if meta.len() < opts.large_min_size {
            continue;
        }
        let modified = match meta.modified() {
            Ok(m) => m,
            Err(_) => continue,
        };
        if util::age_days(modified) < opts.large_older_days {
            continue;
        }
        found.push((entry.path().to_path_buf(), meta.len(), modified));
    }
    found.sort_by_key(|f| std::cmp::Reverse(f.1));
    found.truncate(opts.large_limit);
    found
        .into_iter()
        .map(|(path, size, modified)| {
            Item::new(Category::Large, "Large & Old Files", path, size)
                .risk(Risk::Review)
                .note(format!(
                    "last modified {} ({} days ago)",
                    util::format_time(modified),
                    util::age_days(modified)
                ))
        })
        .collect()
}

fn scan_quarantine() -> Vec<Item> {
    let path = fsx::home().join("Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2");
    items_from_paths(
        Category::Quarantine,
        "Quarantine Events",
        vec![path],
        Risk::Safe,
        false,
    )
}

fn scan_broken() -> Vec<Item> {
    let home = fsx::home();
    let mut paths: Vec<(PathBuf, bool)> = Vec::new();
    let roots = [
        (home.join("Library/LaunchAgents"), false),
        (PathBuf::from("/Library/LaunchAgents"), true),
        (PathBuf::from("/Library/LaunchDaemons"), true),
    ];
    for (dir, root) in roots {
        for path in fsx::read_dir_paths(&dir) {
            if path.extension().map(|e| e == "plist").unwrap_or(false)
                && launch_plist_is_broken(&path)
            {
                paths.push((path, root));
            }
        }
    }

    let sizes = fsx::sizes_for_paths(&paths.iter().map(|(p, _)| p.clone()).collect::<Vec<_>>());
    let mut items = Vec::new();
    for (path, root) in paths {
        let size = sizes.get(&path).copied().unwrap_or(0);
        items.push(
            Item::new(Category::Broken, "Broken Login Items", path, size)
                .risk(Risk::Review)
                .root(root)
                .note("points to a missing program"),
        );
    }

    // Preferences that cannot be parsed are usually corrupt and can be recreated.
    let prefs = home.join("Library/Preferences");
    for path in fsx::read_dir_paths(&prefs) {
        if !path.extension().map(|e| e == "plist").unwrap_or(false) {
            continue;
        }
        // Permission-denied files (TCC/full-disk-access) are not corrupt.
        let data = match fs::read(&path) {
            Ok(d) => d,
            Err(_) => continue,
        };
        if plist::Value::from_reader(std::io::Cursor::new(data)).is_err() {
            let size = fsx::du_size(&path);
            items.push(
                Item::new(Category::Broken, "Broken Preferences", path, size)
                    .risk(Risk::Caution)
                    .note("corrupt preference file; deleting may reset an app's settings"),
            );
        }
    }
    items
}

fn launch_plist_is_broken(path: &Path) -> bool {
    let data = match fs::read(path) {
        Ok(d) => d,
        Err(_) => return false,
    };
    let value = match plist::Value::from_reader(std::io::Cursor::new(data)) {
        Ok(v) => v,
        Err(_) => return true,
    };
    let dict = match value.as_dictionary() {
        Some(d) => d,
        None => return true,
    };
    let program = dict
        .get("Program")
        .and_then(|v| v.as_string())
        .map(|s| s.to_string())
        .or_else(|| {
            dict.get("ProgramArguments")
                .and_then(|v| v.as_array())
                .and_then(|a| a.first())
                .and_then(|v| v.as_string())
                .map(|s| s.to_string())
        });
    match program {
        Some(p) if p.starts_with('/') => !Path::new(&p).exists(),
        Some(_) => false,
        None => true,
    }
}

fn scan_languages(opts: &ScanOptions) -> (Vec<Item>, Vec<String>) {
    let home = fsx::home();
    let current = Command::new("defaults")
        .args(["read", "-g", "AppleLocale"])
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().split('_').next().unwrap_or("en").to_string())
        .unwrap_or_else(|| "en".to_string());
    let mut keep: std::collections::HashSet<String> = ["Base", "en", current.as_str()]
        .iter()
        .map(|s| s.to_string())
        .collect();
    for k in &opts.languages_keep {
        keep.insert(k.clone());
    }

    let mut paths = Vec::new();
    let user_apps = home.join("Applications");
    for apps in [Path::new("/Applications"), user_apps.as_path()] {
        for app in children(apps) {
            if app.extension().map(|e| e == "app").unwrap_or(false) {
                let resources = app.join("Contents/Resources");
                for entry in fsx::read_dir_paths(&resources) {
                    if entry.extension().map(|e| e == "lproj").unwrap_or(false) {
                        let stem = entry
                            .file_stem()
                            .map(|s| s.to_string_lossy().to_string())
                            .unwrap_or_default();
                        if !keep.contains(&stem) {
                            paths.push(entry);
                        }
                    }
                }
            }
        }
    }
    let mut items = items_from_paths(
        Category::Languages,
        "Language Files",
        paths,
        Risk::Caution,
        true,
    );
    for item in &mut items {
        item.note = "modifies a signed app bundle; the app may need to be reinstalled or re-signed"
            .to_string();
    }
    let warnings = vec![
        "Language removal is opt-in and off by default because it breaks code signatures."
            .to_string(),
    ];
    (items, warnings)
}

fn scan_binaries() -> Vec<Item> {
    let home = fsx::home();
    let roots = crate::thin::app_roots();
    let running = crate::debris::Running::now();
    let mut items = Vec::new();
    let user_apps = home.join("Applications");
    for apps in [Path::new("/Applications"), user_apps.as_path()] {
        for app in children(apps) {
            if !app.extension().map(|e| e == "app").unwrap_or(false) {
                continue;
            }
            let plist = app.join("Contents/Info.plist");
            let exe_name = plist::Value::from_file(&plist).ok().and_then(|v| {
                v.as_dictionary()
                    .and_then(|d| d.get("CFBundleExecutable"))
                    .and_then(|v| v.as_string())
                    .map(|s| s.to_string())
            });
            let exe = match exe_name {
                Some(name) => app.join("Contents/MacOS").join(name),
                None => continue,
            };
            if !exe.is_file() {
                continue;
            }
            let output = Command::new("lipo").args(["-archs"]).arg(&exe).output();
            let arches = match output {
                Ok(o) if o.status.success() => {
                    String::from_utf8_lossy(&o.stdout).trim().to_string()
                }
                _ => continue,
            };
            if arches.contains("arm64") && arches.contains("x86_64") {
                // What removing the Intel part frees, not the size of the whole executable.
                let size =
                    crate::thin::slice_size(&exe, "x86_64").unwrap_or_else(|| fsx::du_size(&exe));
                if size < 1_000_000 {
                    continue; // a launcher stub, nothing worth reclaiming
                }
                let item = Item::new(Category::Binaries, "Universal Binaries", exe.clone(), size);
                items.push(match crate::thin::blocker(&exe, &roots, running.as_ref()) {
                    None => item.risk(Risk::Review).note(format!(
                        "{arches}; removes the Intel part, the app stays signed. The original executable goes to the Trash"
                    )),
                    Some(why) => item
                        .risk(Risk::Caution)
                        .note(format!("{arches}; listing only: {why}")),
                });
            }
        }
    }
    items
}
