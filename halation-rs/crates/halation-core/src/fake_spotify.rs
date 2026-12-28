use crate::spotify::{NowPlaying, PlayState, SpotifyCommand, SpotifyLink, SpotifyState};
use serde::Deserialize;
use std::time::{SystemTime, UNIX_EPOCH};

/// Plays scripted songs from a file, so the app can be tested without Spotify.
pub struct FakeSpotifyLink {
    songs: Vec<FakeSong>,
    now: Box<dyn Fn() -> f64 + Send>,
    index: usize,
    base: f64,
    since: f64,
    is_playing: bool,
    started: bool,
    fixed: Option<SpotifyState>,
    pending: Option<SpotifyState>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct FakeSong {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    #[serde(rename = "albumArtist")]
    pub album_artist: String,
    pub length: f64,
    pub cover: Option<String>,
}

impl FakeSpotifyLink {
    pub fn new(songs: Vec<FakeSong>) -> Self {
        Self::with_clock(songs, default_now)
    }

    pub fn with_clock(songs: Vec<FakeSong>, now: impl Fn() -> f64 + Send + 'static) -> Self {
        let since = now();
        Self {
            songs,
            now: Box::new(now),
            index: 0,
            base: 0.0,
            since,
            is_playing: true,
            started: false,
            fixed: None,
            pending: None,
        }
    }

    pub fn from_json(text: &str) -> Result<Self, serde_json::Error> {
        Ok(Self::new(serde_json::from_str(text)?))
    }

    /// Shows this instead of a song, for trying out every message.
    pub fn show(&mut self, state: Option<SpotifyState>) {
        self.fixed = state;
        self.publish();
    }

    /// Publishes a reading. The real timer does this about once a second.
    pub fn publish(&mut self) {
        self.pending = Some(self.snapshot());
    }

    pub fn snapshot(&self) -> SpotifyState {
        if let Some(fixed) = &self.fixed {
            return fixed.clone();
        }
        if self.songs.is_empty() {
            return SpotifyState::Nothing;
        }
        let mut index = self.index;
        let mut position = self.position();
        while position >= self.songs[index].length {
            position -= self.songs[index].length;
            index = (index + 1) % self.songs.len();
        }
        let song = &self.songs[index];
        SpotifyState::Item(NowPlaying {
            id: song.id.clone(),
            title: song.title.clone(),
            artist: song.artist.clone(),
            album: song.album.clone(),
            album_artist: song.album_artist.clone(),
            length: song.length,
            cover_url: song.cover.clone(),
            state: if self.is_playing {
                PlayState::Playing
            } else {
                PlayState::Paused
            },
            position,
            read_at: (self.now)(),
        })
    }

    fn set(&mut self, position: f64) {
        self.base = position;
        self.since = (self.now)();
    }

    fn position(&self) -> f64 {
        self.base + if self.is_playing {
            (self.now)() - self.since
        } else {
            0.0
        }
    }

    fn wrap_if_needed(&mut self) {
        if self.songs.is_empty() {
            return;
        }
        while self.position() >= self.songs[self.index].length {
            let extra = self.position() - self.songs[self.index].length;
            self.index = (self.index + 1) % self.songs.len();
            self.set(extra);
        }
    }
}

impl SpotifyLink for FakeSpotifyLink {
    fn start(&mut self) {
        self.started = true;
        self.publish();
    }

    fn stop(&mut self) {
        self.started = false;
    }

    fn ask_permission(&mut self) {
        if self.fixed == Some(SpotifyState::NotAsked) {
            self.fixed = None
        }
        self.publish();
    }

    fn send(&mut self, command: SpotifyCommand) {
        self.wrap_if_needed();
        let place = self.position();
        match command {
            SpotifyCommand::PlayPause => {
                self.is_playing = !self.is_playing;
                self.set(place);
            }
            SpotifyCommand::Play => {
                self.is_playing = true;
                self.set(place);
            }
            SpotifyCommand::Pause => {
                self.is_playing = false;
                self.set(place);
            }
            SpotifyCommand::Next => {
                if !self.songs.is_empty() {
                    self.index = (self.index + 1) % self.songs.len();
                }
                self.set(0.0);
            }
            SpotifyCommand::Previous => {
                if place <= 3.0 && !self.songs.is_empty() {
                    self.index = (self.index + self.songs.len() - 1) % self.songs.len();
                }
                self.set(0.0);
            }
            SpotifyCommand::Jump(to) => self.set(to),
        }
        self.publish();
    }

    fn take_reading(&mut self) -> Option<SpotifyState> {
        self.pending.take()
    }
}

fn default_now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}
