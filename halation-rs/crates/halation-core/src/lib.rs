//! Portable Halation types and logic.
//!
//! Timing, lyrics, scenes, colour, beat math, and the fake Spotify link live
//! here. Windowing, HTTP, and OS adapters belong in `halation-app`.

mod beat;
mod clock;
mod color;
mod director;
mod fake_spotify;
mod hand;
mod layout;
mod light;
mod lyric_match;
mod lyrics;
mod lyrics_reader;
mod names;
mod pace;
mod phrase_cutter;
mod pixels;
mod scene;
mod sound;
mod spotify;
mod word_motion;
mod word_timer;

pub use beat::{Beat, BeatFinder};
pub use clock::{Correction, SongClock};
pub use color::{AlbumColors, ColorPicker};
pub use director::{CoverTurns, Fade, Ring, RingMaker, RoomContent, RoomDirector, Showing};
pub use fake_spotify::{FakeSong, FakeSpotifyLink};
pub use hand::Hand;
pub use layout::{ArtShape, Edges, Place, Rect, RoomLayout, RoomScene};
pub use light::{EdgeLight, LightColor, LightInput, LightLook, LightMode, LightWhat};
pub use lyric_match::{Choice, LyricMatch, LyricRecord, LyricSong};
pub use lyrics::{LyricMoment, LyricSheet, LyricWord, Phrase, PhraseSize, Timing};
pub use lyrics_reader::{LyricsReader, TimedLine, TimedPart};
pub use names::{clean_album, plain};
pub use pace::{time_text, Pace};
pub use phrase_cutter::PhraseCutter;
pub use pixels::Pixels;
pub use scene::{ScenePlan, Step, WordsWait};
pub use sound::{SoundDelay, SoundFrame};
pub use spotify::{ItemKind, NowPlaying, PlayState, SpotifyCommand, SpotifyLink, SpotifyState};
pub use word_motion::{LineLook, LyricStyle, WordLook, WordMotion};
pub use word_timer::WordTimer;

/// Crate identity used by the app binary during scaffolding.
pub fn crate_name() -> &'static str {
    "halation-core"
}
