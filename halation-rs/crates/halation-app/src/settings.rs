use crate::paths::Paths;
use halation_core::{LightMode, LyricStyle};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum MarksAmount {
    Full,
    Light,
    Off,
}

impl MarksAmount {
    pub fn share(self) -> f64 {
        match self {
            Self::Full => 1.0,
            Self::Light => 0.5,
            Self::Off => 0.0,
        }
    }
}

/// Choices remembered between launches. No account data.
#[derive(Clone, Debug)]
pub struct Settings {
    path: PathBuf,
    data: Stored,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
struct Stored {
    display_id: Option<String>,
    is_wallpaper: bool,
    light_mode: String,
    marks: String,
    other_covers: bool,
    hidden_covers: Vec<String>,
    album_colors: HashMap<String, i32>,
    looks_up_lyrics: bool,
    lyric_style: String,
    lyric_nudges: HashMap<String, f64>,
    lyric_choices: HashMap<String, i32>,
    brighter_core: bool,
    glow: f64,
    has_set_up: bool,
    follows_beat: bool,
}

impl Default for Stored {
    fn default() -> Self {
        Self {
            display_id: None,
            is_wallpaper: false,
            light_mode: "Lap".into(),
            marks: "Full".into(),
            other_covers: true,
            hidden_covers: Vec::new(),
            album_colors: HashMap::new(),
            looks_up_lyrics: true,
            lyric_style: "Rise".into(),
            lyric_nudges: HashMap::new(),
            lyric_choices: HashMap::new(),
            brighter_core: false,
            glow: 1.0,
            has_set_up: false,
            follows_beat: false,
        }
    }
}

impl Settings {
    pub const MOST_GLOW: f64 = 1.5;

    pub fn load(paths: &Paths) -> Self {
        let path = paths.settings_file();
        let data = fs::read(&path)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        Self { path, data }
    }

    pub fn display_id(&self) -> Option<&str> {
        self.data.display_id.as_deref()
    }
    pub fn set_display_id(&mut self, value: Option<String>) {
        self.data.display_id = value;
        self.save();
    }

    pub fn is_wallpaper(&self) -> bool {
        self.data.is_wallpaper
    }
    pub fn set_wallpaper(&mut self, value: bool) {
        self.data.is_wallpaper = value;
        self.save();
    }

    pub fn light_mode(&self) -> LightMode {
        match self.data.light_mode.as_str() {
            "Drift" => LightMode::Drift,
            "Still" => LightMode::Still,
            _ => LightMode::Lap,
        }
    }
    pub fn set_light_mode(&mut self, value: LightMode) {
        self.data.light_mode = match value {
            LightMode::Lap => "Lap",
            LightMode::Drift => "Drift",
            LightMode::Still => "Still",
        }
        .into();
        self.save();
    }

    pub fn marks(&self) -> MarksAmount {
        match self.data.marks.as_str() {
            "Light" => MarksAmount::Light,
            "Off" => MarksAmount::Off,
            _ => MarksAmount::Full,
        }
    }
    pub fn set_marks(&mut self, value: MarksAmount) {
        self.data.marks = match value {
            MarksAmount::Full => "Full",
            MarksAmount::Light => "Light",
            MarksAmount::Off => "Off",
        }
        .into();
        self.save();
    }

    pub fn shows_other_covers(&self) -> bool {
        self.data.other_covers
    }
    pub fn set_shows_other_covers(&mut self, value: bool) {
        self.data.other_covers = value;
        self.save();
    }

    pub fn hidden_covers(&self) -> &[String] {
        &self.data.hidden_covers
    }
    pub fn set_hidden_covers(&mut self, value: Vec<String>) {
        self.data.hidden_covers = value;
        self.save();
    }

    pub fn album_colors(&self) -> &HashMap<String, i32> {
        &self.data.album_colors
    }
    pub fn set_album_colors(&mut self, value: HashMap<String, i32>) {
        self.data.album_colors = value;
        self.save();
    }

    pub fn looks_up_lyrics(&self) -> bool {
        self.data.looks_up_lyrics
    }
    pub fn set_looks_up_lyrics(&mut self, value: bool) {
        self.data.looks_up_lyrics = value;
        self.save();
    }

    pub fn lyric_style(&self) -> LyricStyle {
        match self.data.lyric_style.as_str() {
            "Pop" => LyricStyle::Pop,
            "Sweep" => LyricStyle::Sweep,
            _ => LyricStyle::Rise,
        }
    }
    pub fn set_lyric_style(&mut self, value: LyricStyle) {
        self.data.lyric_style = match value {
            LyricStyle::Rise => "Rise",
            LyricStyle::Pop => "Pop",
            LyricStyle::Sweep => "Sweep",
        }
        .into();
        self.save();
    }

    pub fn lyric_nudges(&self) -> &HashMap<String, f64> {
        &self.data.lyric_nudges
    }
    pub fn set_lyric_nudges(&mut self, value: HashMap<String, f64>) {
        self.data.lyric_nudges = value;
        self.save();
    }

    pub fn lyric_choices(&self) -> &HashMap<String, i32> {
        &self.data.lyric_choices
    }
    pub fn set_lyric_choices(&mut self, value: HashMap<String, i32>) {
        self.data.lyric_choices = value;
        self.save();
    }

    pub fn brighter_core(&self) -> bool {
        self.data.brighter_core
    }
    pub fn set_brighter_core(&mut self, value: bool) {
        self.data.brighter_core = value;
        self.save();
    }

    pub fn glow(&self) -> f64 {
        self.data.glow
    }
    pub fn set_glow(&mut self, value: f64) {
        self.data.glow = value.clamp(0.0, Self::MOST_GLOW);
        self.save();
    }

    pub fn has_set_up(&self) -> bool {
        self.data.has_set_up
    }
    pub fn set_has_set_up(&mut self, value: bool) {
        self.data.has_set_up = value;
        self.save();
    }

    pub fn follows_beat(&self) -> bool {
        self.data.follows_beat
    }
    pub fn set_follows_beat(&mut self, value: bool) {
        self.data.follows_beat = value;
        self.save();
    }

    fn save(&self) {
        if let Some(parent) = self.path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if let Ok(bytes) = serde_json::to_vec_pretty(&self.data) {
            let _ = fs::write(&self.path, bytes);
        }
    }
}
