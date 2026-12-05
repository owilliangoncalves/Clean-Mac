use crate::fsx;
use crate::model::{Category, Item, RemovalResult, Risk};
use anyhow::{bail, Result};
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use walkdir::WalkDir;

#[derive(Debug, Clone)]
struct OllamaModel {
    name: String,
    manifest: PathBuf,
    blobs: Vec<(String, PathBuf, u64)>,
    size: u64,
}

#[derive(Debug, Deserialize)]
struct OllamaManifest {
    #[serde(default)]
    config: Option<OllamaLayer>,
    #[serde(default)]
    layers: Vec<OllamaLayer>,
}

#[derive(Debug, Deserialize)]
struct OllamaLayer {
    digest: String,
    #[serde(default)]
    size: u64,
}

fn ollama_models() -> Vec<OllamaModel> {
    let home = fsx::home();
    let root = home.join(".ollama/models");
    let manifests = root.join("manifests");
    let blobs = root.join("blobs");
    let mut out = Vec::new();
    if !manifests.is_dir() {
        return out;
    }
    for entry in WalkDir::new(&manifests)
        .follow_links(false)
        .into_iter()
        .filter_map(|e| e.ok())
    {
        if !entry.file_type().is_file() {
            continue;
        }
        let manifest_path = entry.path().to_path_buf();
        let data = match fs::read(&manifest_path) {
            Ok(d) => d,
            Err(_) => continue,
        };
        let manifest: OllamaManifest = match serde_json::from_slice(&data) {
            Ok(m) => m,
            Err(_) => continue,
        };
        let rel = match manifest_path.strip_prefix(&manifests) {
            Ok(r) => r,
            Err(_) => continue,
        };
        let parts: Vec<String> = rel
            .components()
            .map(|c| c.as_os_str().to_string_lossy().to_string())
            .collect();
        let name = if parts.len() >= 4 {
            let model = &parts[parts.len() - 2];
            let tag = &parts[parts.len() - 1];
            let namespace = &parts[parts.len() - 3];
            if namespace == "library" {
                format!("{model}:{tag}")
            } else {
                format!("{namespace}/{model}:{tag}")
            }
        } else {
            parts.join("/")
        };

        let mut seen = HashSet::new();
        let mut model_blobs = Vec::new();
        let mut size = 0u64;
        for layer in manifest.config.into_iter().chain(manifest.layers) {
            if !seen.insert(layer.digest.clone()) {
                continue;
            }
            let file = blobs.join(layer.digest.replace(':', "-"));
            let actual = fs::metadata(&file).map(|m| m.len()).unwrap_or(layer.size);
            size = size.saturating_add(actual);
            model_blobs.push((layer.digest, file, actual));
        }
        out.push(OllamaModel {
            name,
            manifest: manifest_path,
            blobs: model_blobs,
            size,
        });
    }
    out.sort_by(|a, b| a.name.cmp(&b.name));
    out
}

fn lmstudio_items() -> Vec<Item> {
    let home = fsx::home();
    let roots = [
        home.join(".lmstudio/models"),
        home.join(".cache/lm-studio/models"),
        home.join(".cache/lm-studio/hub"),
        home.join(".cache/lm-studio"),
    ];
    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for root in roots {
        if !root.is_dir() {
            continue;
        }
        for entry in WalkDir::new(&root)
            .max_depth(6)
            .follow_links(false)
            .into_iter()
            .filter_map(|e| e.ok())
        {
            if !entry.file_type().is_file() {
                continue;
            }
            let path = entry.path().to_path_buf();
            let ext = path
                .extension()
                .map(|s| s.to_string_lossy().to_ascii_lowercase())
                .unwrap_or_default();
            if !matches!(ext.as_str(), "gguf" | "safetensors" | "bin" | "onnx") {
                continue;
            }
            let size = entry.metadata().map(|m| m.len()).unwrap_or(0);
            if size < 50 * 1024 * 1024 || !seen.insert(path.clone()) {
                continue;
            }
            let name = path
                .strip_prefix(&root)
                .map(|p| p.display().to_string())
                .unwrap_or_else(|_| path.display().to_string());
            items.push(
                Item::new(Category::Models, "Local Models — LM Studio", path, size)
                    .risk(Risk::Review)
                    .note(name),
            );
        }
    }
    items
}

#[derive(Debug, Clone)]
struct HfModel {
    name: String,
    dir: PathBuf,
    blobs: Vec<(PathBuf, u64)>,
    size: u64,
}

/// Hugging Face stores weights as symlinks into a shared top-level `blobs`
/// directory, so a plain `du` undercounts a model. Resolve the links and sum
/// the unique targets instead.
fn hf_model_blobs(dir: &Path) -> Vec<(PathBuf, u64)> {
    let mut map: HashMap<PathBuf, u64> = HashMap::new();
    for entry in WalkDir::new(dir)
        .follow_links(false)
        .into_iter()
        .filter_map(|e| e.ok())
    {
        if !entry.file_type().is_file() && !entry.file_type().is_symlink() {
            continue;
        }
        // fs::metadata follows a symlink; entry.metadata() may not.
        let meta = match fs::metadata(entry.path()) {
            Ok(m) => m,
            Err(_) => continue,
        };
        if !meta.is_file() {
            continue;
        }
        let canonical = entry
            .path()
            .canonicalize()
            .unwrap_or_else(|_| entry.path().to_path_buf());
        map.entry(canonical).or_insert(meta.len());
    }
    let mut out: Vec<(PathBuf, u64)> = map.into_iter().collect();
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

fn hf_models() -> Vec<HfModel> {
    let root = fsx::home().join(".cache/huggingface/hub");
    let mut out = Vec::new();
    if !root.is_dir() {
        return out;
    }
    for dir in fsx::read_dir_paths(&root) {
        if !fsx::is_dir(&dir) {
            continue;
        }
        let dir_name = dir
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .to_string();
        if !dir_name.starts_with("models--") {
            continue;
        }
        let blobs = hf_model_blobs(&dir);
        let size = blobs.iter().map(|(_, s)| *s).sum();
        out.push(HfModel {
            name: dir_name.replace("models--", "").replace("--", "/"),
            dir,
            blobs,
            size,
        });
    }
    out.sort_by_key(|m| std::cmp::Reverse(m.size));
    out
}

fn huggingface_items() -> Vec<Item> {
    hf_models()
        .into_iter()
        .map(|model| {
            Item::new(
                Category::Models,
                "Local Models — Hugging Face",
                model.dir,
                model.size,
            )
            .risk(Risk::Review)
            .note(format!(
                "{} (unique blob bytes; shared blobs may be counted once per model)",
                model.name
            ))
        })
        .collect()
}

pub fn scan_local_models() -> (Vec<Item>, Vec<String>) {
    let mut items = Vec::new();
    for model in ollama_models() {
        items.push(
            Item::new(
                Category::Models,
                "Local Models — Ollama",
                model.manifest.clone(),
                model.size,
            )
            .risk(Risk::Review)
            .note(format!("{} ({} blobs)", model.name, model.blobs.len())),
        );
    }
    items.extend(lmstudio_items());
    items.extend(huggingface_items());
    let warnings = vec![
        "Local models can be several GB each. Removal is permanent-ish (moved to Trash) and models must be re-downloaded."
            .to_string(),
    ];
    (items, warnings)
}

/// Remove one local model by case-insensitive substring match.
pub fn remove_model(query: &str, permanent: bool) -> Result<Vec<RemovalResult>> {
    let mut results = Vec::new();
    let q = query.to_ascii_lowercase();

    let mut ollama = ollama_models();
    let mut matched: Vec<usize> = ollama
        .iter()
        .enumerate()
        .filter(|(_, m)| {
            m.name.to_ascii_lowercase().contains(&q)
                || m.manifest
                    .to_string_lossy()
                    .to_ascii_lowercase()
                    .contains(&q)
        })
        .map(|(i, _)| i)
        .collect();
    // A full path from `cmm models` must win over longer names that contain it.
    let exact: Vec<usize> = matched
        .iter()
        .copied()
        .filter(|i| ollama[*i].manifest.to_string_lossy() == query)
        .collect();
    if !exact.is_empty() {
        matched = exact;
    }
    if matched.len() > 1 {
        let names: Vec<&str> = matched.iter().map(|i| ollama[*i].name.as_str()).collect();
        bail!(
            "'{query}' matches {} Ollama models: {}. Be more specific.",
            names.len(),
            names.join(", ")
        );
    }
    if let Some(index) = matched.first().copied() {
        let model = ollama.remove(index);
        let mut refs: HashMap<String, usize> = HashMap::new();
        for other in &ollama {
            for (digest, _, _) in &other.blobs {
                *refs.entry(digest.clone()).or_insert(0) += 1;
            }
        }
        let manifest_size = fs::metadata(&model.manifest).map(|m| m.len()).unwrap_or(0);
        let action = fsx::remove_one(&model.manifest, permanent)?;
        results.push(RemovalResult {
            path: model.manifest.clone(),
            size: manifest_size,
            ok: true,
            action: action.to_string(),
            error: None,
        });
        for (digest, path, size) in model.blobs {
            if refs.get(&digest).copied().unwrap_or(0) > 0 {
                continue;
            }
            if !path.exists() {
                continue;
            }
            match fsx::remove_one(&path, permanent) {
                Ok(action) => results.push(RemovalResult {
                    path,
                    size,
                    ok: true,
                    action: action.to_string(),
                    error: None,
                }),
                Err(err) => results.push(RemovalResult {
                    path,
                    size,
                    ok: false,
                    action: "failed".to_string(),
                    error: Some(format!("{err:#}")),
                }),
            }
        }
        return Ok(results);
    }

    // LM Studio file match.
    let lm = lmstudio_items();
    let mut matched: Vec<&Item> = lm
        .iter()
        .filter(|i| i.path.to_string_lossy().to_ascii_lowercase().contains(&q))
        .collect();
    let exact: Vec<&Item> = matched
        .iter()
        .copied()
        .filter(|i| i.path.to_string_lossy() == query)
        .collect();
    if !exact.is_empty() {
        matched = exact;
    }
    if matched.len() > 1 {
        bail!(
            "'{query}' matches {} LM Studio files. Be more specific.",
            matched.len()
        );
    }
    if let Some(item) = matched.first() {
        let action = fsx::remove_one(&item.path, permanent)?;
        results.push(RemovalResult {
            path: item.path.clone(),
            size: item.size,
            ok: true,
            action: action.to_string(),
            error: None,
        });
        return Ok(results);
    }

    // Hugging Face cache directory match. Weights live in a shared blob store,
    // so remove the model directory and then any of its blobs that are no
    // longer referenced by another model.
    let hf = hf_models();
    let mut matched: Vec<usize> = hf
        .iter()
        .enumerate()
        .filter(|(_, m)| {
            m.name.to_ascii_lowercase().contains(&q)
                || m.dir.to_string_lossy().to_ascii_lowercase().contains(&q)
        })
        .map(|(i, _)| i)
        .collect();
    let exact: Vec<usize> = matched
        .iter()
        .copied()
        .filter(|i| hf[*i].dir.to_string_lossy() == query)
        .collect();
    if !exact.is_empty() {
        matched = exact;
    }
    if matched.len() > 1 {
        let names: Vec<&str> = matched.iter().map(|i| hf[*i].name.as_str()).collect();
        bail!(
            "'{query}' matches {} Hugging Face caches: {}. Be more specific.",
            names.len(),
            names.join(", ")
        );
    }
    if let Some(index) = matched.first().copied() {
        let target = hf[index].clone();
        let other_refs: HashSet<PathBuf> = hf
            .iter()
            .enumerate()
            .filter(|(i, _)| *i != index)
            .flat_map(|(_, m)| m.blobs.iter().map(|(p, _)| p.clone()))
            .collect();
        let action = fsx::remove_one(&target.dir, permanent)?;
        results.push(RemovalResult {
            path: target.dir.clone(),
            size: target.size,
            ok: true,
            action: action.to_string(),
            error: None,
        });
        for (blob, size) in target.blobs {
            if other_refs.contains(&blob) || !blob.exists() {
                continue;
            }
            match fsx::remove_one(&blob, permanent) {
                Ok(action) => results.push(RemovalResult {
                    path: blob,
                    size,
                    ok: true,
                    action: action.to_string(),
                    error: None,
                }),
                Err(err) => results.push(RemovalResult {
                    path: blob,
                    size,
                    ok: false,
                    action: "failed".to_string(),
                    error: Some(format!("{err:#}")),
                }),
            }
        }
        return Ok(results);
    }

    bail!("no local model matched '{query}'. Run `cmm models` to list them.")
}

/// Remove every model store. Used by `cmm models remove --all`.
pub fn remove_all_models(permanent: bool) -> Result<Vec<RemovalResult>> {
    let home = fsx::home();
    let stores = [
        home.join(".ollama/models"),
        home.join(".lmstudio/models"),
        home.join(".cache/lm-studio"),
        home.join(".cache/huggingface/hub"),
    ];
    let mut results = Vec::new();
    for store in stores {
        if !store.exists() {
            continue;
        }
        let size = fsx::du_size(&store);
        match fsx::remove_one(&store, permanent) {
            Ok(action) => results.push(RemovalResult {
                path: store,
                size,
                ok: true,
                action: action.to_string(),
                error: None,
            }),
            Err(err) => results.push(RemovalResult {
                path: store,
                size,
                ok: false,
                action: "failed".to_string(),
                error: Some(format!("{err:#}")),
            }),
        }
    }
    Ok(results)
}

pub fn model_store_size() -> u64 {
    let home = fsx::home();
    [
        home.join(".ollama/models"),
        home.join(".lmstudio/models"),
        home.join(".cache/lm-studio"),
        home.join(".cache/huggingface/hub"),
    ]
    .iter()
    .filter(|p| p.exists())
    .map(|p| fsx::du_size(p))
    .sum()
}

pub fn describe_store() -> Vec<(PathBuf, u64)> {
    let home = fsx::home();
    [
        home.join(".ollama/models"),
        home.join(".lmstudio/models"),
        home.join(".cache/lm-studio"),
        home.join(".cache/huggingface/hub"),
    ]
    .into_iter()
    .filter(|p| p.exists())
    .map(|p| {
        let s = fsx::du_size(&p);
        (p, s)
    })
    .collect()
}
