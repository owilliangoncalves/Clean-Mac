use crate::fsx;
use anyhow::Result;
use serde::Serialize;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Debug, Clone, Serialize)]
pub struct Finding {
    pub path: PathBuf,
    pub kind: String,
    pub severity: String,
    pub note: String,
}

const ADWARE_NAMES: &[&str] = &[
    "mackeeper",
    "advanced mac cleaner",
    "mac cleaner pro",
    "macbooster",
    "mac booster",
    "macfly pro",
    "genieo",
    "vsearch",
    "searchprotect",
    "conduit",
    "slick savings",
    "mplayerx",
    "zipcloud",
    "pirrit",
    "shlayer",
    "bundlore",
    "adload",
    "tarmac",
    "installcore",
    "yontoo",
    "trovi",
    "wizzcaster",
    "crossrider",
    "opencandy",
];

fn contains_adware(text: &str) -> bool {
    let lower = text.to_ascii_lowercase();
    ADWARE_NAMES.iter().any(|n| lower.contains(n))
}

pub fn scan(deep: bool) -> Result<(Vec<Finding>, Vec<String>)> {
    let mut findings = Vec::new();
    let mut warnings = vec![
        "This is a heuristic check, not a malware scanner. It looks for known adware names, suspicious launch items and broken native-messaging manifests. It does not use Moonlock/YARA signatures."
            .to_string(),
    ];

    let home = fsx::home();
    let user_apps = home.join("Applications");
    for dir in [Path::new("/Applications"), user_apps.as_path()] {
        for app in fsx::read_dir_paths(dir) {
            let app = if app.extension().map(|e| e == "app").unwrap_or(false) {
                app
            } else if app.is_dir() {
                let found = fsx::read_dir_paths(&app)
                    .into_iter()
                    .find(|p| p.extension().map(|e| e == "app").unwrap_or(false));
                match found {
                    Some(p) => p,
                    None => continue,
                }
            } else {
                continue;
            };
            let name = app
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();
            if contains_adware(&name) {
                findings.push(Finding {
                    path: app.clone(),
                    kind: "application".to_string(),
                    severity: "high".to_string(),
                    note: "name matches a known adware/PUP family".to_string(),
                });
            }
            if deep {
                if let Some(finding) = signature_finding(&app) {
                    findings.push(finding);
                }
            }
        }
    }

    let launch_roots = [
        (home.join("Library/LaunchAgents"), false),
        (PathBuf::from("/Library/LaunchAgents"), true),
        (PathBuf::from("/Library/LaunchDaemons"), true),
    ];
    for (dir, root) in launch_roots {
        for path in fsx::read_dir_paths(&dir) {
            if path.extension().map(|e| e != "plist").unwrap_or(true) {
                continue;
            }
            let label = path
                .file_name()
                .unwrap_or_default()
                .to_string_lossy()
                .to_string();
            let mut suspicious = contains_adware(&label);
            let mut note = if suspicious {
                "launch item name matches adware".to_string()
            } else {
                String::new()
            };
            if let Ok(value) = plist::Value::from_file(&path) {
                if let Some(dict) = value.as_dictionary() {
                    if dict.is_empty() {
                        suspicious = true;
                        note = "empty launch item (no program or label)".to_string();
                    }
                    if let Some(l) = dict.get("Label").and_then(|v| v.as_string()) {
                        if contains_adware(l) {
                            suspicious = true;
                            note = "launch item label matches adware".to_string();
                        }
                    }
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
                    if let Some(program) = program {
                        let lower = program.to_ascii_lowercase();
                        if program.starts_with('/') && !Path::new(&program).exists() {
                            suspicious = true;
                            note = format!("points to missing program: {program}");
                        } else if lower.contains("/tmp/")
                            || lower.starts_with("/private/tmp")
                            || lower.contains("/downloads/")
                            || lower.contains("/users/shared/")
                        {
                            suspicious = true;
                            note = format!("runs from a suspicious location: {program}");
                        }
                    }
                }
            } else {
                suspicious = true;
                note = "launch item plist cannot be parsed".to_string();
            }
            if suspicious {
                findings.push(Finding {
                    path,
                    kind: "launch-item".to_string(),
                    severity: if note.contains("adware") {
                        "high"
                    } else {
                        "medium"
                    }
                    .to_string(),
                    note,
                });
            }
            let _ = root;
        }
    }

    // Native messaging manifests: a missing executable path is a common leftover.
    let native_dirs = [
        home.join("Library/Application Support/Google/Chrome/NativeMessagingHosts"),
        home.join("Library/Application Support/Chromium/NativeMessagingHosts"),
        home.join("Library/Application Support/Microsoft Edge/NativeMessagingHosts"),
        home.join("Library/Application Support/Mozilla/NativeMessagingHosts"),
        PathBuf::from("/Library/Google/Chrome/NativeMessagingHosts"),
        PathBuf::from("/Library/Application Support/Mozilla/NativeMessagingHosts"),
    ];
    for dir in native_dirs {
        for path in fsx::read_dir_paths(&dir) {
            if path.extension().map(|e| e != "json").unwrap_or(true) {
                continue;
            }
            let text = fs::read_to_string(&path).unwrap_or_default();
            let value: serde_json::Value = match serde_json::from_str(&text) {
                Ok(v) => v,
                Err(_) => {
                    findings.push(Finding {
                        path,
                        kind: "native-messaging".to_string(),
                        severity: "medium".to_string(),
                        note: "invalid native-messaging manifest".to_string(),
                    });
                    continue;
                }
            };
            if let Some(program) = value.get("path").and_then(|v| v.as_str()) {
                if program.starts_with('/') && !Path::new(program).exists() {
                    findings.push(Finding {
                        path,
                        kind: "native-messaging".to_string(),
                        severity: "medium".to_string(),
                        note: format!("native host executable is missing: {program}"),
                    });
                }
            }
        }
    }

    // Adware often leaves launch items behind after the app is gone. The
    // leftover scanner covers that separately, so keep this pass bounded.
    findings.sort_by(|a, b| a.path.cmp(&b.path));
    findings.dedup_by(|a, b| a.path == b.path);
    if findings.is_empty() {
        warnings.push(
            "No heuristic findings. This does not prove the Mac is malware-free.".to_string(),
        );
    }
    Ok((findings, warnings))
}

fn signature_finding(app: &Path) -> Option<Finding> {
    let output = Command::new("codesign")
        .args(["-dv", "--verbose=4"])
        .arg(app)
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&output.stderr);
    if !output.status.success() {
        if app.to_string_lossy().contains("/Applications/") {
            return Some(Finding {
                path: app.to_path_buf(),
                kind: "signature".to_string(),
                severity: "low".to_string(),
                note: "codesign cannot validate this app (damaged signature or unsigned)"
                    .to_string(),
            });
        }
        return None;
    }
    let has_authority = text.lines().any(|l| l.starts_with("Authority="));
    let has_team = text
        .lines()
        .any(|l| l.starts_with("TeamIdentifier=") && !l.contains("not set"));
    if !has_authority && !has_team {
        return Some(Finding {
            path: app.to_path_buf(),
            kind: "signature".to_string(),
            severity: "low".to_string(),
            note: "ad-hoc/unsigned app; normal for local builds, worth reviewing for downloads"
                .to_string(),
        });
    }
    None
}
