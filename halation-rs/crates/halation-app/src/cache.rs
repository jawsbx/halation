use std::fs;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

pub const LYRIC_LIMIT: u64 = 50_000_000;
pub const COVER_LIMIT: u64 = 500_000_000;

struct Item {
    path: PathBuf,
    modified: SystemTime,
    size: u64,
}

/// Removes the oldest files once they pass the limit. Keeps at least one.
pub fn tidy_files(folder: &Path, limit: u64, extension: &str) {
    let Ok(entries) = fs::read_dir(folder) else {
        return;
    };
    let mut items: Vec<Item> = entries
        .flatten()
        .filter(|entry| entry.path().extension().and_then(|ext| ext.to_str()) == Some(extension))
        .filter_map(|entry| {
            let meta = entry.metadata().ok()?;
            Some(Item {
                path: entry.path(),
                modified: meta.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                size: meta.len(),
            })
        })
        .collect();
    trim(&mut items, limit, |path| {
        let _ = fs::remove_file(path);
    });
}

/// Removes the oldest cover folders once they pass the limit. Only touches 32-character names.
pub fn tidy_folders(folder: &Path, limit: u64) {
    let Ok(entries) = fs::read_dir(folder) else {
        return;
    };
    let mut items: Vec<Item> = entries
        .flatten()
        .filter(|entry| entry.file_name().to_string_lossy().len() == 32)
        .filter_map(|entry| {
            let meta = entry.metadata().ok()?;
            if !meta.is_dir() {
                return None;
            }
            Some(Item {
                path: entry.path(),
                modified: meta.modified().unwrap_or(SystemTime::UNIX_EPOCH),
                size: folder_size(&entry.path()),
            })
        })
        .collect();
    trim(&mut items, limit, |path| {
        let _ = fs::remove_dir_all(path);
    });
}

fn folder_size(path: &Path) -> u64 {
    let Ok(entries) = fs::read_dir(path) else {
        return 0;
    };
    entries
        .flatten()
        .map(|entry| entry.metadata().map(|meta| meta.len()).unwrap_or(0))
        .sum()
}

fn trim(items: &mut Vec<Item>, limit: u64, remove: impl Fn(&Path)) {
    let mut total: u64 = items.iter().map(|item| item.size).sum();
    items.sort_by_key(|item| item.modified);
    while total > limit && items.len() > 1 {
        let old = items.remove(0);
        remove(&old.path);
        total = total.saturating_sub(old.size);
    }
}
