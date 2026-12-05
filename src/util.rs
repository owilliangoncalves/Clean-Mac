use crate::model::{Item, ScanReport};
use anyhow::{bail, Context, Result};
use std::collections::BTreeMap;
use std::io::{self, BufRead, IsTerminal, Write};
use std::path::Path;
use std::process::Command;
use std::time::{Duration, SystemTime};

pub fn euid() -> u32 {
    unsafe { libc::geteuid() }
}

pub fn is_root() -> bool {
    euid() == 0
}

pub fn human_size(bytes: u64) -> String {
    const UNITS: [&str; 6] = ["B", "KB", "MB", "GB", "TB", "PB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit < UNITS.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }
    if unit == 0 {
        format!("{bytes} B")
    } else if value >= 100.0 {
        format!("{value:.0} {}", UNITS[unit])
    } else if value >= 10.0 {
        format!("{value:.1} {}", UNITS[unit])
    } else {
        format!("{value:.2} {}", UNITS[unit])
    }
}

pub fn parse_size(input: &str) -> Result<u64> {
    let s = input.trim().to_ascii_lowercase().replace(' ', "");
    if s.is_empty() {
        bail!("empty size");
    }
    let mut digits = String::new();
    let mut suffix = String::new();
    for ch in s.chars() {
        if ch.is_ascii_digit() || ch == '.' {
            if !suffix.is_empty() {
                bail!("invalid size '{input}'");
            }
            digits.push(ch);
        } else {
            suffix.push(ch);
        }
    }
    let value: f64 = digits
        .parse()
        .with_context(|| format!("invalid size '{input}'"))?;
    let multiplier: f64 = match suffix.as_str() {
        "" | "b" => 1.0,
        "k" | "kb" | "kib" => 1024.0,
        "m" | "mb" | "mib" => 1024.0 * 1024.0,
        "g" | "gb" | "gib" => 1024.0 * 1024.0 * 1024.0,
        "t" | "tb" | "tib" => 1024.0 * 1024.0 * 1024.0 * 1024.0,
        other => bail!("unknown size suffix '{other}' (use B, KB, MB, GB, TB)"),
    };
    Ok((value * multiplier) as u64)
}

pub fn age_days(modified: SystemTime) -> u64 {
    SystemTime::now()
        .duration_since(modified)
        .unwrap_or(Duration::ZERO)
        .as_secs()
        / 86_400
}

pub fn format_time(t: SystemTime) -> String {
    let dt: chrono::DateTime<chrono::Local> = t.into();
    dt.format("%Y-%m-%d").to_string()
}

pub fn color(text: &str, code: &str, enabled: bool) -> String {
    if enabled {
        format!("\x1b[{code}m{text}\x1b[0m")
    } else {
        text.to_string()
    }
}

pub fn print_scan(report: &ScanReport, no_color: bool, show_all: bool) {
    let color_on = !no_color && io::stdout().is_terminal();
    let mut by_group: BTreeMap<&str, Vec<&Item>> = BTreeMap::new();
    for item in &report.items {
        by_group.entry(item.group.as_str()).or_default().push(item);
    }

    println!();
    println!("{}", color("CleanMac RS — scan results", "1;36", color_on));
    println!(
        "{}",
        color(
            "Nothing has been deleted. Review, then run `cmm clean ...`.",
            "2",
            color_on
        )
    );
    println!();

    for (group, items) in &by_group {
        let total: u64 = items.iter().map(|i| i.size).sum();
        println!(
            "{}  {}",
            color(group, "1;33", color_on),
            color(&format!("({})", human_size(total)), "2", color_on)
        );
        let shown = if show_all {
            items.len()
        } else {
            items.len().min(12)
        };
        for item in items.iter().take(shown) {
            let mut tags = Vec::new();
            match item.risk {
                crate::model::Risk::Safe => {}
                crate::model::Risk::Review => tags.push(color("review", "33", color_on)),
                crate::model::Risk::Caution => tags.push(color("caution", "1;31", color_on)),
            }
            if item.needs_root {
                tags.push(color("root", "35", color_on));
            }
            let tag_text = if tags.is_empty() {
                String::new()
            } else {
                format!(" [{}]", tags.join(","))
            };
            println!(
                "  {:>9}  {}{}",
                human_size(item.size),
                display_path(&item.path),
                tag_text
            );
            if !item.note.is_empty() {
                println!("             {}", color(&item.note, "2", color_on));
            }
        }
        if shown < items.len() {
            println!(
                "             {}",
                color(
                    &format!("… and {} more (use --all to list)", items.len() - shown),
                    "2",
                    color_on
                )
            );
        }
        println!();
    }

    println!(
        "{} {}",
        color("Total reclaimable:", "1", color_on),
        color(&human_size(report.total_size), "1;32", color_on)
    );
    for warning in &report.warnings {
        println!("{} {}", color("note:", "33", color_on), warning);
    }
    if report.total_size == 0 && report.items.is_empty() {
        println!(
            "{}",
            color("Nothing matched. Your Mac is already tidy.", "32", color_on)
        );
    }
    println!();
}

pub fn display_path(path: &Path) -> String {
    let home = crate::fsx::home();
    if let Ok(stripped) = path.strip_prefix(&home) {
        if stripped.as_os_str().is_empty() {
            return "~".to_string();
        }
        return format!("~/{}", stripped.display());
    }
    path.display().to_string()
}

pub fn confirm(prompt: &str) -> bool {
    if !io::stdin().is_terminal() {
        return false;
    }
    print!(
        "{} {} [y/N] ",
        color("?", "1;33", io::stdout().is_terminal()),
        prompt
    );
    let _ = io::stdout().flush();
    let mut line = String::new();
    if io::stdin().lock().read_line(&mut line).is_err() {
        return false;
    }
    matches!(line.trim().to_ascii_lowercase().as_str(), "y" | "yes")
}

pub fn print_json<T: serde::Serialize>(value: &T) -> Result<()> {
    println!("{}", serde_json::to_string_pretty(value)?);
    Ok(())
}

pub fn run_command(program: &str, args: &[String], use_sudo: bool) -> Result<()> {
    let mut cmdline = Vec::new();
    if use_sudo && !is_root() {
        cmdline.push("sudo".to_string());
    }
    cmdline.push(program.to_string());
    cmdline.extend(args.iter().cloned());
    println!("$ {}", cmdline.join(" "));

    if use_sudo && !is_root() && !io::stdin().is_terminal() {
        bail!(
            "this task needs administrator rights; run it from a terminal so sudo can prompt, or run:\n  {}",
            cmdline.join(" ")
        );
    }

    let mut cmd = if use_sudo && !is_root() {
        let mut c = Command::new("sudo");
        c.arg(program).args(args);
        c
    } else {
        let mut c = Command::new(program);
        c.args(args);
        c
    };
    let status = cmd
        .status()
        .with_context(|| format!("failed to run {program}"))?;
    if !status.success() {
        bail!("{program} exited with {status}");
    }
    Ok(())
}
