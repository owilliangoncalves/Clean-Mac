use crate::fsx;
use crate::util;
use anyhow::{bail, Result};
use clap::ValueEnum;
use std::io::{self, IsTerminal, Write};

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum Task {
    /// Flush the DNS cache.
    Dns,
    /// Rebuild the Spotlight index.
    Spotlight,
    /// Run the macOS daily, weekly and monthly maintenance scripts.
    Periodic,
    /// Repair permissions on the current user's home folder.
    Permissions,
    /// Thin local APFS snapshots to reclaim purgeable space.
    Purgeable,
    /// Ask macOS to purge inactive memory.
    Ram,
    /// Periodic scripts plus DNS flush.
    Weekly,
}

impl Task {
    pub fn description(self) -> &'static str {
        match self {
            Task::Dns => "Flush DNS cache",
            Task::Spotlight => "Reindex Spotlight",
            Task::Periodic => "Run periodic scripts",
            Task::Permissions => "Repair home folder permissions",
            Task::Purgeable => "Free purgeable space (thin APFS snapshots)",
            Task::Ram => "Free inactive RAM (purge)",
            Task::Weekly => "Weekly maintenance (periodic + DNS)",
        }
    }
}

pub fn print_tasks() {
    println!("Maintenance tasks:");
    for task in [
        Task::Dns,
        Task::Spotlight,
        Task::Periodic,
        Task::Permissions,
        Task::Purgeable,
        Task::Ram,
        Task::Weekly,
    ] {
        println!(
            "  {:<12} {}",
            format!("{:?}", task).to_lowercase(),
            task.description()
        );
    }
    println!();
    println!("Example: cmm maintenance dns --yes");
}

fn confirm_or_fail(description: &str, yes: bool) -> Result<()> {
    println!();
    println!("Task: {description}");
    if yes {
        return Ok(());
    }
    if !io::stdin().is_terminal() {
        bail!("refusing to run maintenance without --yes in a non-interactive session");
    }
    print!("Run this task? [y/N] ");
    let _ = io::stdout().flush();
    let mut line = String::new();
    io::stdin().read_line(&mut line)?;
    if matches!(line.trim().to_ascii_lowercase().as_str(), "y" | "yes") {
        Ok(())
    } else {
        bail!("cancelled");
    }
}

pub fn run(task: Task, yes: bool, purge_size: u64) -> Result<()> {
    confirm_or_fail(task.description(), yes)?;
    match task {
        Task::Dns => {
            util::run_command("dscacheutil", &["-flushcache".to_string()], false)?;
            util::run_command(
                "killall",
                &["-HUP".to_string(), "mDNSResponder".to_string()],
                true,
            )?;
        }
        Task::Spotlight => {
            util::run_command("mdutil", &["-E".to_string(), "/".to_string()], true)?;
        }
        Task::Periodic => {
            util::run_command(
                "periodic",
                &[
                    "daily".to_string(),
                    "weekly".to_string(),
                    "monthly".to_string(),
                ],
                true,
            )?;
        }
        Task::Permissions => {
            let uid = unsafe { libc::getuid() }.to_string();
            util::run_command(
                "diskutil",
                &["resetUserPermissions".to_string(), "/".to_string(), uid],
                true,
            )?;
        }
        Task::Purgeable => {
            list_snapshots()?;
            let bytes = purge_size.max(1024 * 1024 * 1024).to_string();
            util::run_command(
                "tmutil",
                &[
                    "thinlocalsnapshots".to_string(),
                    "/".to_string(),
                    bytes,
                    "4".to_string(),
                ],
                true,
            )?;
        }
        Task::Ram => {
            util::run_command("purge", &[], true)?;
        }
        Task::Weekly => {
            util::run_command(
                "periodic",
                &[
                    "daily".to_string(),
                    "weekly".to_string(),
                    "monthly".to_string(),
                ],
                true,
            )?;
            util::run_command("dscacheutil", &["-flushcache".to_string()], false)?;
            util::run_command(
                "killall",
                &["-HUP".to_string(), "mDNSResponder".to_string()],
                true,
            )?;
        }
    }
    println!("Done.");
    Ok(())
}

fn list_snapshots() -> Result<()> {
    println!();
    println!("Local APFS snapshots:");
    let output = std::process::Command::new("tmutil")
        .args(["listlocalsnapshots", "/"])
        .output();
    match output {
        Ok(o) if o.status.success() => {
            let text = String::from_utf8_lossy(&o.stdout);
            if text.trim().is_empty() {
                println!("  (none)");
            } else {
                for line in text.lines() {
                    println!("  {line}");
                }
            }
        }
        _ => println!("  (could not list snapshots)"),
    }
    Ok(())
}

pub fn disk_free() -> Option<(u64, u64)> {
    let path = std::ffi::CString::new(fsx::home().to_string_lossy().as_bytes()).ok()?;
    let mut stat: libc::statfs = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::statfs(path.as_ptr(), &mut stat) };
    if rc != 0 {
        return None;
    }
    let block = stat.f_bsize as u64;
    Some((stat.f_blocks as u64 * block, stat.f_bavail as u64 * block))
}
