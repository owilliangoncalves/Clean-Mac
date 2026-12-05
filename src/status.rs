use crate::fsx;
use crate::maintenance;
use crate::models;
use crate::util;
use serde::Serialize;
use std::io::IsTerminal;
use std::path::PathBuf;

#[derive(Serialize)]
struct DiskInfo {
    total: u64,
    free: u64,
    used: u64,
}

#[derive(Serialize)]
struct Location {
    name: String,
    path: String,
    size: u64,
}

#[derive(Serialize)]
struct StatusReport {
    disk: Option<DiskInfo>,
    cleanup_locations: Vec<Location>,
    models_size: u64,
    reclaimable: u64,
    home_folders: Vec<Location>,
}

fn collect() -> StatusReport {
    let home = fsx::home();

    let disk = maintenance::disk_free().map(|(total, free)| DiskInfo {
        total,
        free,
        used: total.saturating_sub(free),
    });

    let candidates: Vec<(&str, PathBuf)> = vec![
        ("Trash", home.join(".Trash")),
        ("User caches", home.join("Library/Caches")),
        ("User logs", home.join("Library/Logs")),
        (
            "Xcode DerivedData",
            home.join("Library/Developer/Xcode/DerivedData"),
        ),
        (
            "iOS backups",
            home.join("Library/Application Support/MobileSync/Backup"),
        ),
        (
            "Mail attachments",
            home.join("Library/Containers/com.apple.mail/Data/Library/Mail Downloads"),
        ),
        ("Downloads", home.join("Downloads")),
    ];
    let existing: Vec<(&str, PathBuf)> =
        candidates.into_iter().filter(|(_, p)| p.exists()).collect();
    let sizes = fsx::sizes_for_paths(&existing.iter().map(|(_, p)| p.clone()).collect::<Vec<_>>());
    let mut reclaimable = 0u64;
    let mut cleanup_locations = Vec::new();
    for (name, path) in &existing {
        let size = sizes.get(path).copied().unwrap_or(0);
        reclaimable = reclaimable.saturating_add(size);
        cleanup_locations.push(Location {
            name: name.to_string(),
            path: util::display_path(path),
            size,
        });
    }
    let models_size = models::model_store_size();
    reclaimable = reclaimable.saturating_add(models_size);

    let folders = [
        "Desktop",
        "Documents",
        "Downloads",
        "Movies",
        "Music",
        "Pictures",
        "Library",
        "Applications",
    ];
    let paths: Vec<PathBuf> = folders
        .iter()
        .map(|f| home.join(f))
        .filter(|p| p.exists())
        .collect();
    let sizes = fsx::sizes_for_paths(&paths);
    let home_folders = folders
        .iter()
        .map(|f| (f.to_string(), home.join(f)))
        .filter(|(_, p)| p.exists())
        .map(|(name, path)| Location {
            size: sizes.get(&path).copied().unwrap_or(0),
            path: util::display_path(&path),
            name,
        })
        .collect();

    StatusReport {
        disk,
        cleanup_locations,
        models_size,
        reclaimable,
        home_folders,
    }
}

pub fn print_status(no_color: bool) -> anyhow::Result<()> {
    let color_on = !no_color && std::io::stdout().is_terminal();
    let report = collect();

    println!();
    println!("{}", util::color("CleanMac RS — status", "1;36", color_on));
    println!();

    if let Some(disk) = &report.disk {
        println!(
            "Disk: {} used of {}, {} free",
            util::human_size(disk.used),
            util::human_size(disk.total),
            util::human_size(disk.free)
        );
    }

    println!();
    println!(
        "{}",
        util::color("Common cleanup locations", "1;33", color_on)
    );
    for location in &report.cleanup_locations {
        println!(
            "  {:<22} {:>10}",
            location.name,
            util::human_size(location.size)
        );
    }
    println!(
        "  {:<22} {:>10}",
        "Local AI models",
        util::human_size(report.models_size)
    );
    println!();
    println!(
        "{} {}",
        util::color("Potentially reclaimable:", "1", color_on),
        util::color(&util::human_size(report.reclaimable), "1;32", color_on)
    );

    println!();
    println!("{}", util::color("Home folders", "1;33", color_on));
    for folder in &report.home_folders {
        println!(
            "  {:<22} {:>10}",
            folder.name,
            util::human_size(folder.size)
        );
    }
    println!();
    println!("Run `cmm scan` to inspect what can be removed.");
    Ok(())
}

pub fn print_status_json() -> anyhow::Result<()> {
    util::print_json(&collect())
}
