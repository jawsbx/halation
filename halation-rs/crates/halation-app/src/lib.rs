//! Platform adapters for Halation.
//!
//! Spotify, sound capture, settings, and caches sit behind traits so the
//! portable core stays free of OS details. The window draws the room with wgpu.

mod print;
mod renderer;
mod room;
mod tail;
mod text;
mod window;

mod cache;
mod capture;
mod cover_store;
pub mod http;
mod lyrics_finder;
mod other_covers;
mod paths;
mod settings;
mod sound;
mod spotify;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "macos")]
mod macos;

pub use cache::{tidy_files, tidy_folders, COVER_LIMIT, LYRIC_LIMIT};
pub use capture::AudioNode;
pub use capture::{open_capture, AudioCapture, CaptureError, CaptureKind, LINUX_BEAT_FALLBACK_NOTE};
pub use cover_store::{cache_name, CoverStore, StoredCover};
pub use lyrics_finder::{FoundLyrics, LyricsFinder};
pub use other_covers::{AlbumKey, OtherCovers, Shape};
pub use paths::Paths;
pub use settings::{MarksAmount, Settings};
pub use sound::{SoundAnalyzer, SoundState, SoundTap};
pub use spotify::{open_spotify, MprisMetadata, RealSpotifyLink};

pub use capture::choose_linux_node;
pub use halation_core::{SpotifyCommand, SpotifyLink, SpotifyState};
pub use spotify::state_from_mpris;

pub use room::UiAction;
pub use window::run;

pub mod print_for_tests {
    pub use crate::print::{paper_print, torn_print};
}

/// Test helper so adapter tests can fake HTTP answers.
pub fn test_http(code: u16, data: Vec<u8>) -> http::HttpAnswer {
    http::HttpAnswer {
        data,
        code,
        retry_after: None,
    }
}
