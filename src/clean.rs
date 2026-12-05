use crate::fsx;
use crate::model::{Category, Item, RemovalResult};
use crate::util;
use anyhow::{bail, Result};
use serde::Serialize;
use std::io::{self, IsTerminal, Write};

#[derive(Debug, Clone, Default)]
pub struct CleanOptions {
    pub yes: bool,
    pub permanent: bool,
    pub dry_run: bool,
    pub include_latest: bool,
    pub force_caution: bool,
    /// Suppress human-readable output for `--json` callers.
    pub quiet: bool,
}

#[derive(Debug, Serialize)]
pub struct CleanOutcome {
    pub results: Vec<RemovalResult>,
    #[serde(rename = "skipped_latest")]
    pub skipped: usize,
    pub skipped_root: usize,
    pub freed: u64,
}

impl CleanOutcome {
    pub fn failed(&self) -> usize {
        self.results.iter().filter(|r| !r.ok).count()
    }
}

pub fn clean_items(items: &[Item], opts: &CleanOptions) -> Result<CleanOutcome> {
    let mut selected: Vec<&Item> = items.iter().collect();
    if !opts.include_latest {
        selected.retain(|i| !i.keep_if_latest);
    }
    let skipped_latest = items.len() - selected.len();

    let mut skipped_root = 0;
    if !util::is_root() && !opts.dry_run {
        let root_count = selected.iter().filter(|i| i.needs_root).count();
        if root_count > 0 {
            if root_count == selected.len() {
                bail!(
                    "this selection needs administrator rights. Re-run it with sudo, e.g. `sudo cmm clean system --yes`"
                );
            }
            selected.retain(|i| !i.needs_root);
            skipped_root = root_count;
            if !opts.quiet {
                println!(
                    "Skipping {} item(s) that need administrator rights. Re-run with sudo to include them.",
                    root_count
                );
            }
        }
    }

    if selected.is_empty() {
        if !opts.quiet {
            println!("Nothing to clean.");
        }
        return Ok(CleanOutcome {
            results: Vec::new(),
            skipped: skipped_latest,
            skipped_root,
            freed: 0,
        });
    }

    let caution: Vec<&&Item> = selected
        .iter()
        .filter(|i| matches!(i.risk, crate::model::Risk::Caution))
        .collect();
    if !caution.is_empty() && !opts.force_caution {
        let names: Vec<String> = caution
            .iter()
            .take(8)
            .map(|i| i.path.display().to_string())
            .collect();
        bail!(
            "{} caution-level item(s) require --force:\n  {}",
            caution.len(),
            names.join("\n  ")
        );
    }

    let total: u64 = selected.iter().map(|i| i.size).sum();
    if !opts.quiet {
        println!();
        println!(
            "About to clean {} item(s), {}.",
            selected.len(),
            util::human_size(total)
        );
        println!(
            "Mode: {}",
            if opts.permanent {
                "permanent delete"
            } else {
                "move to Trash"
            }
        );
    }

    if opts.dry_run {
        let preview = selected
            .iter()
            .map(|item| RemovalResult {
                path: item.path.clone(),
                size: item.size,
                ok: true,
                action: "would remove".to_string(),
                error: None,
            })
            .collect();
        if !opts.quiet {
            for item in &selected {
                println!(
                    "  would remove {} ({})",
                    item.path.display(),
                    util::human_size(item.size)
                );
            }
            println!("Dry run: nothing was changed.");
        }
        return Ok(CleanOutcome {
            results: preview,
            skipped: skipped_latest,
            skipped_root,
            freed: 0,
        });
    }

    if !opts.yes {
        if opts.quiet {
            bail!("--json requires --yes when removing files");
        }
        if !io::stdin().is_terminal() {
            bail!("refusing to delete without --yes in a non-interactive session");
        }
        print!("Proceed? [y/N] ");
        let _ = io::stdout().flush();
        let mut line = String::new();
        io::stdin().read_line(&mut line)?;
        if !matches!(line.trim().to_ascii_lowercase().as_str(), "y" | "yes") {
            bail!("cancelled");
        }
    }

    // Universal binaries are thinned in place, not moved to the Trash.
    let (thinned, selected): (Vec<&Item>, Vec<&Item>) = selected
        .into_iter()
        .partition(|i| i.category == Category::Binaries);

    // One Finder request per batch is far faster than one per item, and it is what
    // records the original location so "Put Back" works in the Trash.
    let to_trash: Vec<std::path::PathBuf> = selected
        .iter()
        .filter(|i| !(opts.permanent || i.permanent_only))
        .map(|i| i.path.clone())
        .collect();
    let trashed = fsx::trash_with_finder(&to_trash);

    let mut results = Vec::new();
    let mut freed = 0u64;
    if !thinned.is_empty() {
        let roots = crate::thin::app_roots();
        let running = crate::debris::Running::now();
        for item in thinned {
            match crate::thin::thin(&item.path, &roots, running.as_ref()) {
                Ok(bytes) => {
                    freed = freed.saturating_add(bytes);
                    results.push(RemovalResult {
                        path: item.path.clone(),
                        size: bytes,
                        ok: true,
                        action: "thinned to arm64".to_string(),
                        error: None,
                    });
                }
                Err(err) => results.push(RemovalResult {
                    path: item.path.clone(),
                    size: item.size,
                    ok: false,
                    action: "failed".to_string(),
                    error: Some(format!("{err:#}")),
                }),
            }
        }
    }
    for item in selected {
        let permanent = opts.permanent || item.permanent_only;
        let outcome = if trashed.contains(&item.path) {
            Ok("moved to Trash")
        } else {
            fsx::remove_one(&item.path, permanent)
        };
        match outcome {
            Ok(action) => {
                freed = freed.saturating_add(item.size);
                for extra in &item.extra_paths {
                    if extra.exists() {
                        let _ = fsx::remove_one(extra, permanent);
                    }
                }
                results.push(RemovalResult {
                    path: item.path.clone(),
                    size: item.size,
                    ok: true,
                    action: action.to_string(),
                    error: None,
                });
            }
            Err(err) => results.push(RemovalResult {
                path: item.path.clone(),
                size: item.size,
                ok: false,
                action: "failed".to_string(),
                error: Some(format!("{err:#}")),
            }),
        }
    }

    let failed = results.iter().filter(|r| !r.ok).count();
    let removed = results.len() - failed;
    if !opts.quiet {
        println!();
        println!(
            "{} {} across {} item(s){}.",
            if opts.permanent { "Freed" } else { "Moved" },
            util::human_size(freed),
            removed,
            if failed > 0 {
                format!("; {failed} failed")
            } else {
                String::new()
            }
        );
        for result in results.iter().filter(|r| !r.ok) {
            println!(
                "  {}: {}",
                result.path.display(),
                result.error.as_deref().unwrap_or("unknown error")
            );
        }
        if !opts.permanent && removed > 0 {
            println!("Items were moved to Trash. Empty the Trash to reclaim the space.");
        }
    }

    Ok(CleanOutcome {
        results,
        skipped: skipped_latest,
        skipped_root,
        freed,
    })
}
