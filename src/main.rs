mod clean;
mod debris;
mod fsx;
mod maintenance;
mod model;
mod models;
mod protect;
mod scanners;
mod status;
mod uninstall;
mod util;

use anyhow::{bail, Result};
use clap::{Args, Parser, Subcommand};
use model::{Category, Item, Risk, ScanReport};
use std::path::PathBuf;

#[derive(Parser)]
#[command(
    name = "cmm",
    version,
    about = "A safe, native Rust cleaner for macOS",
    long_about = "CleanMac RS is a from-scratch Rust implementation of the useful cleaning workflows. It never talks to a server, never asks for a license, and defaults to moving files to Trash."
)]
struct Cli {
    /// Machine-readable JSON output.
    #[arg(long, global = true)]
    json: bool,
    /// Disable ANSI colors.
    #[arg(long, global = true)]
    no_color: bool,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Scan for removable files without changing anything.
    Scan {
        /// Categories: junk, cache, logs, system, xcode, backups, ai, models, mail, trash, downloads, large, quarantine, broken, languages, binaries, all, everything.
        #[arg(value_name = "CATEGORY")]
        categories: Vec<String>,
        /// Show every item, not just the first 12 per group.
        #[arg(long)]
        all: bool,
        #[command(flatten)]
        opts: ScanOpts,
    },
    /// Scan and then remove files. Defaults to moving items to Trash.
    Clean {
        #[arg(value_name = "CATEGORY")]
        categories: Vec<String>,
        /// Do not prompt.
        #[arg(long)]
        yes: bool,
        /// Delete permanently instead of moving to Trash.
        #[arg(long)]
        permanent: bool,
        /// Show what would be removed.
        #[arg(long)]
        dry_run: bool,
        /// Allow caution-level items (Xcode archives, languages, etc.).
        #[arg(long)]
        force: bool,
        /// Clean only these scanned paths (repeatable); anything the scan did not list is ignored.
        #[arg(long = "only", value_name = "PATH")]
        only: Vec<PathBuf>,
        #[command(flatten)]
        opts: ScanOpts,
    },
    /// Show disk usage and common cleanup locations.
    Status,
    /// Find large and old user files.
    Large {
        #[arg(long, default_value = "500MB")]
        min_size: String,
        #[arg(long, default_value = "180")]
        older_than: u64,
        #[arg(long)]
        path: Option<PathBuf>,
        #[arg(long, default_value_t = 50)]
        limit: usize,
        #[arg(long)]
        clean: bool,
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        permanent: bool,
        #[arg(long)]
        dry_run: bool,
    },
    /// List installed applications with sizes.
    Apps {
        #[arg(long)]
        unused: bool,
        #[arg(long)]
        system: bool,
        #[arg(long, default_value_t = 180)]
        unused_days: u64,
    },
    /// Uninstall an application and its related files.
    Uninstall {
        /// App name, bundle identifier or path.
        app: String,
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        permanent: bool,
        #[arg(long)]
        dry_run: bool,
        /// Keep related files and remove only the .app bundle.
        #[arg(long)]
        keep_leftovers: bool,
        /// Quit the app before removing it.
        #[arg(long)]
        quit: bool,
        /// Remove only these listed paths (repeatable); anything else is ignored.
        #[arg(long = "only", value_name = "PATH")]
        only: Vec<PathBuf>,
    },
    /// Find files left behind by applications that are no longer installed.
    Leftovers {
        #[arg(long)]
        clean: bool,
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        permanent: bool,
        #[arg(long)]
        dry_run: bool,
    },
    /// List or remove local AI models (Ollama, LM Studio, Hugging Face).
    Models {
        #[command(subcommand)]
        action: Option<ModelsAction>,
    },
    /// Run macOS maintenance tasks.
    Maintenance {
        #[arg(value_enum)]
        task: Option<maintenance::Task>,
        #[arg(long)]
        yes: bool,
        #[arg(long, default_value = "5GB")]
        size: String,
    },
    /// Heuristic protection check (known adware names, launch items, native hosts).
    Protect {
        #[arg(long)]
        deep: bool,
    },
}

#[derive(Subcommand)]
enum ModelsAction {
    /// List local models (default).
    List,
    /// Remove a model by name or path substring.
    Remove {
        /// Model name or path substring. Omit when using --all.
        query: Option<String>,
        /// Remove every model in every store.
        #[arg(long)]
        all: bool,
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        permanent: bool,
    },
}

#[derive(Args, Clone)]
struct ScanOpts {
    #[arg(long, default_value = "30")]
    downloads_older_days: u64,
    #[arg(long, default_value = "10MB")]
    downloads_min_size: String,
    #[arg(long, default_value = "500MB")]
    large_min_size: String,
    #[arg(long, default_value = "180")]
    large_older_days: u64,
    #[arg(long, default_value_t = 50)]
    large_limit: usize,
    #[arg(long)]
    path: Option<PathBuf>,
    #[arg(long)]
    xcode_archives: bool,
    #[arg(long)]
    include_latest: bool,
    #[arg(long)]
    include_simulators: bool,
    #[arg(long = "keep-language")]
    keep_language: Vec<String>,
}

impl ScanOpts {
    fn to_options(&self) -> Result<scanners::ScanOptions> {
        Ok(scanners::ScanOptions {
            downloads_older_days: self.downloads_older_days,
            downloads_min_size: util::parse_size(&self.downloads_min_size)?,
            large_min_size: util::parse_size(&self.large_min_size)?,
            large_older_days: self.large_older_days,
            large_limit: self.large_limit,
            large_path: self.path.clone(),
            xcode_archives: self.xcode_archives,
            include_latest_backups: self.include_latest,
            include_simulators: self.include_simulators,
            languages_keep: self.keep_language.clone(),
        })
    }
}

fn main() {
    // Rust ignores SIGPIPE by default, which turns `cmm ... | head` into a panic.
    // Restore the normal Unix behavior: exit quietly when the reader goes away.
    unsafe {
        libc::signal(libc::SIGPIPE, libc::SIG_DFL);
    }
    if let Err(err) = run() {
        eprintln!("error: {err:#}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let cli = Cli::parse();
    match cli.command {
        Command::Scan {
            categories,
            all,
            opts,
        } => {
            let cats = Category::parse_list(&categories)?;
            let scan_opts = opts.to_options()?;
            let output = scanners::scan_categories(&cats, &scan_opts)?;
            let report = ScanReport::new(output.items, output.warnings);
            if cli.json {
                util::print_json(&report)?;
            } else {
                util::print_scan(&report, cli.no_color, all);
            }
        }
        Command::Clean {
            categories,
            yes,
            permanent,
            dry_run,
            force,
            only,
            opts,
        } => {
            let mut cats = Category::parse_list(&categories)?;
            let requested: Vec<String> =
                categories.iter().map(|c| c.to_ascii_lowercase()).collect();
            if requested
                .iter()
                .any(|c| matches!(c.as_str(), "model" | "models"))
            {
                bail!(
                    "`clean models` is intentionally not bundled with other categories. Use `cmm models` to list, then `cmm models remove <name> --yes`."
                );
            }
            if requested
                .iter()
                .any(|c| matches!(c.as_str(), "binary" | "binaries" | "universal"))
            {
                bail!(
                    "universal binaries are listing-only. Removing an executable would break its app; thin it deliberately with `lipo` instead."
                );
            }
            if cats.contains(&Category::Models) {
                eprintln!("note: local models are skipped by `clean`; use `cmm models remove`.");
                cats.retain(|c| *c != Category::Models);
            }
            if cats.contains(&Category::Binaries) {
                eprintln!("note: universal binaries are listing-only and were skipped.");
                cats.retain(|c| *c != Category::Binaries);
            }
            let scan_opts = opts.to_options()?;
            let mut output = scanners::scan_categories(&cats, &scan_opts)?;
            if !only.is_empty() {
                let wanted: std::collections::HashSet<&PathBuf> = only.iter().collect();
                output.items.retain(|i| wanted.contains(&i.path));
            }
            let report = ScanReport::new(output.items, output.warnings);
            if !yes && !dry_run && !cli.json {
                util::print_scan(&report, cli.no_color, false);
            }
            let clean_opts = clean::CleanOptions {
                yes,
                permanent,
                dry_run,
                include_latest: opts.include_latest,
                force_caution: force,
                quiet: cli.json,
            };
            let outcome = clean::clean_items(&report.items, &clean_opts)?;
            if cli.json {
                util::print_json(&outcome)?;
            }
            if outcome.failed() > 0 {
                std::process::exit(1);
            }
        }
        Command::Status => {
            if cli.json {
                status::print_status_json()?;
            } else {
                status::print_status(cli.no_color)?;
            }
        }
        Command::Large {
            min_size,
            older_than,
            path,
            limit,
            clean,
            yes,
            permanent,
            dry_run,
        } => {
            let opts = scanners::ScanOptions {
                large_min_size: util::parse_size(&min_size)?,
                large_older_days: older_than,
                large_limit: limit,
                large_path: path,
                ..Default::default()
            };
            let output = scanners::scan_categories(&[Category::Large], &opts)?;
            let report = ScanReport::new(output.items, output.warnings);
            if cli.json {
                if clean {
                    let outcome = clean::clean_items(
                        &report.items,
                        &clean::CleanOptions {
                            yes,
                            permanent,
                            dry_run,
                            include_latest: false,
                            force_caution: true,
                            quiet: true,
                        },
                    )?;
                    util::print_json(&serde_json::json!({
                        "scan": report,
                        "clean": outcome,
                    }))?;
                    if outcome.failed() > 0 {
                        std::process::exit(1);
                    }
                } else {
                    util::print_json(&report)?;
                }
            } else {
                util::print_scan(&report, cli.no_color, true);
                if clean {
                    let outcome = clean::clean_items(
                        &report.items,
                        &clean::CleanOptions {
                            yes,
                            permanent,
                            dry_run,
                            include_latest: false,
                            force_caution: true,
                            quiet: false,
                        },
                    )?;
                    if outcome.failed() > 0 {
                        std::process::exit(1);
                    }
                }
            }
        }
        Command::Apps {
            unused,
            system,
            unused_days,
        } => {
            let apps = uninstall::installed_apps(system, true);
            let filtered: Vec<uninstall::AppMeta> = if unused {
                apps.into_iter()
                    .filter(|a| is_unused(a.last_used.as_deref(), unused_days))
                    .collect()
            } else {
                apps
            };
            if cli.json {
                util::print_json(&filtered)?;
            } else {
                println!();
                println!(
                    "{:>10}  {:<34} {:<12} LAST USED",
                    "SIZE", "APPLICATION", "VERSION"
                );
                for app in &filtered {
                    println!(
                        "{:>10}  {:<34} {:<12} {}",
                        util::human_size(app.size),
                        truncate(&app.name, 34),
                        truncate(app.version.as_deref().unwrap_or("-"), 12),
                        app.last_used.as_deref().unwrap_or("unknown")
                    );
                }
                println!();
                println!(
                    "{} application(s), {} total",
                    filtered.len(),
                    util::human_size(filtered.iter().map(|a| a.size).sum())
                );
                if unused {
                    println!("Filter: not used for at least {unused_days} days.");
                }
            }
        }
        Command::Uninstall {
            app,
            yes,
            permanent,
            dry_run,
            keep_leftovers,
            quit,
            only,
        } => {
            let meta = uninstall::resolve_app(&app)?;
            if meta.system {
                bail!(
                    "refusing to uninstall a system application: {}",
                    meta.path.display()
                );
            }
            let mut items =
                vec![
                    Item::new(Category::Apps, "Application", meta.path.clone(), meta.size)
                        .risk(Risk::Review)
                        .note(format!(
                            "{} {}{}",
                            meta.name,
                            meta.version.as_deref().unwrap_or(""),
                            meta.bundle_id
                                .as_deref()
                                .map(|b| format!(" ({b})"))
                                .unwrap_or_default()
                        )),
                ];
            if !keep_leftovers {
                items.extend(uninstall::find_app_leftovers(&meta));
            }
            if !only.is_empty() {
                let wanted: std::collections::HashSet<&PathBuf> = only.iter().collect();
                items.retain(|i| wanted.contains(&i.path));
            }
            let report = ScanReport::new(items, Vec::new());
            if dry_run {
                if cli.json {
                    util::print_json(&report)?;
                } else {
                    util::print_scan(&report, cli.no_color, true);
                }
                return Ok(());
            }
            if cli.json {
                if !yes {
                    bail!("--json requires --yes when uninstalling");
                }
            } else {
                util::print_scan(&report, cli.no_color, true);
                if !yes
                    && !util::confirm(&format!(
                        "Uninstall {} and {} related item(s)?",
                        meta.name,
                        report.items.len().saturating_sub(1)
                    ))
                {
                    println!("Cancelled.");
                    return Ok(());
                }
            }
            if quit {
                if uninstall::quit_app(&meta) {
                    if !cli.json {
                        println!("{} is not running.", meta.name);
                    }
                } else if !cli.json {
                    println!("{} is still running; continuing.", meta.name);
                }
            }
            let outcome = clean::clean_items(
                &report.items,
                &clean::CleanOptions {
                    yes: true,
                    permanent,
                    dry_run: false,
                    include_latest: false,
                    force_caution: true,
                    quiet: cli.json,
                },
            )?;
            if cli.json {
                util::print_json(&serde_json::json!({
                    "scan": report,
                    "clean": outcome,
                }))?;
            }
            if outcome.failed() > 0 {
                std::process::exit(1);
            }
        }
        Command::Leftovers {
            clean,
            yes,
            permanent,
            dry_run,
        } => {
            let (items, warnings) = uninstall::scan_leftovers();
            let report = ScanReport::new(items, warnings);
            if !cli.json {
                util::print_scan(&report, cli.no_color, false);
            }
            if clean {
                let outcome = clean::clean_items(
                    &report.items,
                    &clean::CleanOptions {
                        yes,
                        permanent,
                        dry_run,
                        include_latest: false,
                        force_caution: true,
                        quiet: cli.json,
                    },
                )?;
                if cli.json {
                    util::print_json(&serde_json::json!({
                        "scan": report,
                        "clean": outcome,
                    }))?;
                }
                if outcome.failed() > 0 {
                    std::process::exit(1);
                }
            } else if cli.json {
                util::print_json(&report)?;
            }
        }
        Command::Models { action } => match action.unwrap_or(ModelsAction::List) {
            ModelsAction::List => {
                let (items, warnings) = models::scan_local_models();
                let report = ScanReport::new(items, warnings);
                if cli.json {
                    util::print_json(&report)?;
                } else {
                    util::print_scan(&report, cli.no_color, true);
                    for (path, size) in models::describe_store() {
                        println!("store {}: {}", path.display(), util::human_size(size));
                    }
                    println!();
                }
            }
            ModelsAction::Remove {
                query,
                all,
                yes,
                permanent,
            } => {
                if !all && query.is_none() {
                    bail!(
                        "provide a model name or path substring, or use `cmm models remove --all` to remove every store"
                    );
                }
                if cli.json && !yes {
                    bail!("--json requires --yes when removing models");
                }
                if !yes {
                    let prompt = if all {
                        "Remove EVERY local AI model?".to_string()
                    } else {
                        format!(
                            "Remove local models matching '{}'?",
                            query.as_deref().unwrap_or_default()
                        )
                    };
                    if !util::confirm(&prompt) {
                        println!("Cancelled.");
                        return Ok(());
                    }
                }
                let results = if all {
                    models::remove_all_models(permanent)?
                } else {
                    models::remove_model(query.as_deref().unwrap_or_default(), permanent)?
                };
                if cli.json {
                    util::print_json(&results)?;
                } else {
                    let freed: u64 = results.iter().filter(|r| r.ok).map(|r| r.size).sum();
                    for result in &results {
                        if result.ok {
                            println!(
                                "{}: {} ({})",
                                result.action,
                                result.path.display(),
                                util::human_size(result.size)
                            );
                        } else {
                            println!(
                                "failed: {}: {}",
                                result.path.display(),
                                result.error.as_deref().unwrap_or("unknown error")
                            );
                        }
                    }
                    println!("Freed {}.", util::human_size(freed));
                }
            }
        },
        Command::Maintenance { task, yes, size } => {
            let purge_size = util::parse_size(&size)?;
            match (task, cli.json) {
                (Some(task), true) => {
                    let outcome = maintenance::run_json(task, yes, purge_size)?;
                    util::print_json(&outcome)?;
                    if !outcome.ok {
                        std::process::exit(1);
                    }
                }
                (Some(task), false) => maintenance::run(task, yes, purge_size)?,
                (None, true) => util::print_json(&maintenance::task_infos())?,
                (None, false) => maintenance::print_tasks(),
            }
        }
        Command::Protect { deep } => {
            let (findings, warnings) = protect::scan(deep)?;
            if cli.json {
                util::print_json(&serde_json::json!({
                    "findings": findings,
                    "warnings": warnings,
                }))?;
            } else {
                println!();
                println!(
                    "{}",
                    util::color("Protection check (heuristic)", "1;36", !cli.no_color)
                );
                if findings.is_empty() {
                    println!("No findings.");
                }
                for finding in &findings {
                    println!(
                        "[{}] {:<16} {}",
                        finding.severity,
                        finding.kind,
                        finding.path.display()
                    );
                    println!("    {}", finding.note);
                }
                for warning in warnings {
                    println!();
                    println!("{}", util::color(&warning, "2", !cli.no_color));
                }
                println!();
            }
        }
    }
    Ok(())
}

fn truncate(text: &str, width: usize) -> String {
    if text.chars().count() <= width {
        return text.to_string();
    }
    let mut out: String = text.chars().take(width.saturating_sub(1)).collect();
    out.push('…');
    out
}

fn is_unused(last_used: Option<&str>, days: u64) -> bool {
    let text = match last_used {
        Some(t) => t,
        None => return true,
    };
    let parsed = chrono::DateTime::parse_from_str(text, "%Y-%m-%d %H:%M:%S %z")
        .or_else(|_| chrono::DateTime::parse_from_rfc3339(text));
    match parsed {
        Ok(dt) => {
            let age = chrono::Utc::now().signed_duration_since(dt.with_timezone(&chrono::Utc));
            age.num_days() as u64 >= days
        }
        Err(_) => true,
    }
}
