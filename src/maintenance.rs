use crate::fsx;
use crate::util;
use anyhow::{bail, Result};
use clap::ValueEnum;
use serde::Serialize;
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
    pub const ALL: [Task; 7] = [
        Task::Dns,
        Task::Spotlight,
        Task::Periodic,
        Task::Permissions,
        Task::Purgeable,
        Task::Ram,
        Task::Weekly,
    ];

    pub fn id(self) -> String {
        format!("{:?}", self).to_lowercase()
    }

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
    for task in Task::ALL {
        println!("  {:<12} {}", task.id(), task.description());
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

struct Step {
    program: &'static str,
    args: Vec<String>,
    sudo: bool,
}

fn step(program: &'static str, args: &[&str], sudo: bool) -> Step {
    Step {
        program,
        args: args.iter().map(|a| a.to_string()).collect(),
        sudo,
    }
}

fn steps(task: Task, purge_size: u64) -> Vec<Step> {
    let periodic = || step("periodic", &["daily", "weekly", "monthly"], true);
    let flush = || step("dscacheutil", &["-flushcache"], false);
    let hup = || step("killall", &["-HUP", "mDNSResponder"], true);
    match task {
        Task::Dns => vec![flush(), hup()],
        Task::Spotlight => vec![step("mdutil", &["-E", "/"], true)],
        Task::Periodic => vec![periodic()],
        Task::Permissions => {
            // Under sudo the real uid is 0; resetting root's permissions is not what was asked.
            let uid = fsx::real_uid().to_string();
            vec![step("diskutil", &["resetUserPermissions", "/", &uid], true)]
        }
        Task::Purgeable => {
            let bytes = purge_size.max(1024 * 1024 * 1024).to_string();
            vec![step(
                "tmutil",
                &["thinlocalsnapshots", "/", &bytes, "4"],
                true,
            )]
        }
        Task::Ram => vec![step("purge", &[], true)],
        Task::Weekly => vec![periodic(), flush(), hup()],
    }
}

pub fn run(task: Task, yes: bool, purge_size: u64) -> Result<()> {
    confirm_or_fail(task.description(), yes)?;
    if task == Task::Purgeable {
        list_snapshots()?;
    }
    for s in steps(task, purge_size) {
        util::run_command(s.program, &s.args, s.sudo)?;
    }
    println!("Done.");
    Ok(())
}

#[derive(Debug, Serialize)]
pub struct TaskInfo {
    pub id: String,
    pub description: &'static str,
    pub needs_root: bool,
}

pub fn task_infos() -> Vec<TaskInfo> {
    Task::ALL
        .iter()
        .map(|t| TaskInfo {
            id: t.id(),
            description: t.description(),
            needs_root: steps(*t, 0).iter().any(|s| s.sudo),
        })
        .collect()
}

#[derive(Debug, Serialize)]
pub struct StepResult {
    pub command: String,
    pub ok: bool,
    /// Not run because it needs administrator rights and `cmm` is not root.
    pub skipped: bool,
    pub needs_root: bool,
    pub error: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct Outcome {
    pub task: String,
    pub ok: bool,
    pub steps: Vec<StepResult>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub snapshots: Option<Vec<String>>,
}

/// Non-interactive variant for `--json`: output is captured, and steps that
/// need root are reported as skipped instead of prompting for a password.
pub fn run_json(task: Task, yes: bool, purge_size: u64) -> Result<Outcome> {
    if !yes {
        bail!("--json requires --yes when running maintenance");
    }
    let snapshots = (task == Task::Purgeable).then(snapshot_lines).flatten();
    let mut results = Vec::new();
    for s in steps(task, purge_size) {
        let command = std::iter::once(s.program.to_string())
            .chain(s.args.iter().cloned())
            .collect::<Vec<_>>()
            .join(" ");
        if s.sudo && !util::is_root() {
            results.push(StepResult {
                command,
                ok: false,
                skipped: true,
                needs_root: true,
                error: Some("needs administrator rights".to_string()),
            });
            continue;
        }
        let (ok, error) = match std::process::Command::new(s.program).args(&s.args).output() {
            Ok(o) if o.status.success() => (true, None),
            Ok(o) => {
                let stderr = String::from_utf8_lossy(&o.stderr).trim().to_string();
                (
                    false,
                    Some(if stderr.is_empty() {
                        o.status.to_string()
                    } else {
                        stderr
                    }),
                )
            }
            Err(e) => (false, Some(e.to_string())),
        };
        results.push(StepResult {
            command,
            ok,
            skipped: false,
            needs_root: s.sudo,
            error,
        });
    }
    Ok(Outcome {
        task: task.id(),
        ok: results.iter().all(|r| r.ok),
        steps: results,
        snapshots,
    })
}

fn snapshot_lines() -> Option<Vec<String>> {
    let o = std::process::Command::new("tmutil")
        .args(["listlocalsnapshots", "/"])
        .output()
        .ok()?;
    o.status.success().then(|| {
        String::from_utf8_lossy(&o.stdout)
            .lines()
            .map(|l| l.trim().to_string())
            .filter(|l| !l.is_empty())
            .collect()
    })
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn permissions_targets_the_invoking_user() {
        let step = &steps(Task::Permissions, 0)[0];
        assert_eq!(step.args.last().unwrap(), &fsx::real_uid().to_string());
    }

    #[test]
    fn every_task_is_listed_with_a_unique_id() {
        let ids: std::collections::HashSet<String> =
            task_infos().into_iter().map(|t| t.id).collect();
        assert_eq!(ids.len(), Task::ALL.len());
    }
}
