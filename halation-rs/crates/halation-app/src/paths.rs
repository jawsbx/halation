use std::env;
use std::path::PathBuf;

/// Where settings and caches live. Tests can point this at a temporary folder.
#[derive(Clone, Debug)]
pub struct Paths {
    pub config: PathBuf,
    pub cache: PathBuf,
}

impl Paths {
    pub fn system() -> Self {
        Self {
            config: config_dir(),
            cache: cache_dir(),
        }
    }

    pub fn settings_file(&self) -> PathBuf {
        self.config.join("settings.json")
    }

    pub fn lyrics_dir(&self) -> PathBuf {
        self.cache.join("lyrics")
    }

    pub fn covers_dir(&self) -> PathBuf {
        self.cache.join("covers")
    }

    pub fn albums_dir(&self) -> PathBuf {
        self.covers_dir().join("albums")
    }
}

fn home() -> PathBuf {
    env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

fn config_dir() -> PathBuf {
    if cfg!(target_os = "macos") {
        home().join("Library/Application Support/Halation")
    } else if let Some(xdg) = env::var_os("XDG_CONFIG_HOME") {
        PathBuf::from(xdg).join("halation")
    } else {
        home().join(".config/halation")
    }
}

fn cache_dir() -> PathBuf {
    if cfg!(target_os = "macos") {
        home().join("Library/Caches/Halation")
    } else if let Some(xdg) = env::var_os("XDG_CACHE_HOME") {
        PathBuf::from(xdg).join("halation")
    } else {
        home().join(".cache/halation")
    }
}
