use serde::Serialize;
use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Category {
    Cache,
    Logs,
    System,
    Xcode,
    Backups,
    Ai,
    Models,
    Mail,
    Trash,
    Downloads,
    Large,
    Quarantine,
    Broken,
    Languages,
    Binaries,
    Apps,
    Leftovers,
    Debris,
    Protection,
}

impl Category {
    pub fn default_selection() -> Vec<Category> {
        vec![
            Category::Cache,
            Category::Logs,
            Category::Xcode,
            Category::Ai,
            Category::Debris,
            Category::Mail,
            Category::Trash,
            Category::Downloads,
            Category::Quarantine,
            Category::Broken,
        ]
    }

    pub fn all_selection() -> Vec<Category> {
        vec![
            Category::Cache,
            Category::Logs,
            Category::System,
            Category::Xcode,
            Category::Backups,
            Category::Ai,
            Category::Debris,
            Category::Models,
            Category::Mail,
            Category::Trash,
            Category::Downloads,
            Category::Large,
            Category::Quarantine,
            Category::Broken,
            Category::Languages,
            Category::Binaries,
        ]
    }

    pub fn parse_list(names: &[String]) -> anyhow::Result<Vec<Category>> {
        if names.is_empty() {
            return Ok(Self::default_selection());
        }
        let mut out = Vec::new();
        for raw in names {
            let name = raw.to_ascii_lowercase();
            let mut add = |c| {
                if !out.contains(&c) {
                    out.push(c);
                }
            };
            match name.as_str() {
                "all" | "safe" => {
                    for c in Self::default_selection() {
                        add(c);
                    }
                    add(Category::System);
                    add(Category::Backups);
                }
                "everything" => {
                    for c in Self::all_selection() {
                        add(c);
                    }
                }
                "junk" => {
                    for c in [
                        Category::Cache,
                        Category::Logs,
                        Category::Xcode,
                        Category::Debris,
                        Category::Backups,
                        Category::Quarantine,
                        Category::Broken,
                    ] {
                        add(c);
                    }
                }
                "cache" | "caches" => add(Category::Cache),
                "log" | "logs" => add(Category::Logs),
                "system" => add(Category::System),
                "xcode" => add(Category::Xcode),
                "backup" | "backups" | "ios" => add(Category::Backups),
                "ai" | "ai-junk" | "aijunk" => add(Category::Ai),
                "model" | "models" => add(Category::Models),
                "mail" | "attachments" => add(Category::Mail),
                "trash" | "bin" => add(Category::Trash),
                "download" | "downloads" => add(Category::Downloads),
                "large" | "old" | "large-old" => add(Category::Large),
                "quarantine" => add(Category::Quarantine),
                "broken" => add(Category::Broken),
                "language" | "languages" => add(Category::Languages),
                "binary" | "binaries" | "universal" => add(Category::Binaries),
                "apps" | "applications" => add(Category::Apps),
                "leftover" | "leftovers" => add(Category::Leftovers),
                "debris" | "detritos" => add(Category::Debris),
                "protect" | "protection" | "malware" => add(Category::Protection),
                other => anyhow::bail!(
                    "unknown category '{other}'. Try: junk, cache, logs, system, xcode, backups, ai, debris, models, mail, trash, downloads, large, quarantine, broken, languages, binaries"
                ),
            }
        }
        Ok(out)
    }

    pub fn label(self) -> &'static str {
        match self {
            Category::Cache => "User Cache",
            Category::Logs => "User Logs",
            Category::System => "System Cache & Logs",
            Category::Xcode => "Xcode",
            Category::Backups => "iOS Backups",
            Category::Ai => "AI Clutter",
            Category::Models => "Local Models",
            Category::Mail => "Mail Attachments",
            Category::Trash => "Trash Bins",
            Category::Downloads => "Downloads",
            Category::Large => "Large & Old Files",
            Category::Quarantine => "Quarantine",
            Category::Broken => "Broken Items",
            Category::Languages => "Language Files",
            Category::Binaries => "Universal Binaries",
            Category::Apps => "Applications",
            Category::Leftovers => "App Leftovers",
            Category::Debris => "App Debris",
            Category::Protection => "Protection",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Risk {
    /// Routine, regenerable data.
    Safe,
    /// User data or cache that may be needed; review before deleting.
    Review,
    /// Removing this can break software, invalidate signatures, or lose data.
    Caution,
}

#[derive(Debug, Clone, Serialize)]
pub struct Item {
    #[serde(skip)]
    pub category: Category,
    pub group: String,
    pub path: PathBuf,
    pub size: u64,
    pub risk: Risk,
    pub needs_root: bool,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub note: String,
    /// Items that are already inside a Trash bin are deleted permanently when cleaned.
    #[serde(skip)]
    pub permanent_only: bool,
    /// Keep the newest backup unless explicitly requested.
    #[serde(skip)]
    pub keep_if_latest: bool,
    /// Extra paths removed together with the main path (e.g. Ollama model blobs).
    #[serde(skip)]
    pub extra_paths: Vec<PathBuf>,
}

impl Item {
    pub fn new(category: Category, group: &str, path: PathBuf, size: u64) -> Self {
        Self {
            category,
            group: group.to_string(),
            path,
            size,
            risk: Risk::Safe,
            needs_root: false,
            note: String::new(),
            permanent_only: false,
            keep_if_latest: false,
            extra_paths: Vec::new(),
        }
    }

    pub fn risk(mut self, risk: Risk) -> Self {
        self.risk = risk;
        self
    }

    pub fn root(mut self, needs_root: bool) -> Self {
        self.needs_root = needs_root;
        self
    }

    pub fn note(mut self, note: impl Into<String>) -> Self {
        self.note = note.into();
        self
    }

    pub fn permanent(mut self, permanent: bool) -> Self {
        self.permanent_only = permanent;
        self
    }

    pub fn keep_latest(mut self, keep: bool) -> Self {
        self.keep_if_latest = keep;
        self
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct ScanReport {
    pub generated_at: String,
    pub items: Vec<Item>,
    pub total_size: u64,
    pub warnings: Vec<String>,
}

impl ScanReport {
    pub fn new(mut items: Vec<Item>, warnings: Vec<String>) -> Self {
        dedupe_and_sort(&mut items);
        let total_size = items.iter().map(|i| i.size).sum();
        Self {
            generated_at: chrono::Local::now().to_rfc3339(),
            items,
            total_size,
            warnings,
        }
    }
}

pub fn dedupe_and_sort(items: &mut Vec<Item>) {
    let mut seen = std::collections::HashSet::new();
    items.retain(|i| seen.insert(i.path.clone()));
    items.sort_by(|a, b| {
        a.category
            .label()
            .cmp(b.category.label())
            .then_with(|| a.group.cmp(&b.group))
            .then_with(|| b.size.cmp(&a.size))
    });
}

#[derive(Debug, Clone, Serialize)]
pub struct RemovalResult {
    pub path: PathBuf,
    pub size: u64,
    pub ok: bool,
    pub action: String,
    pub error: Option<String>,
}
