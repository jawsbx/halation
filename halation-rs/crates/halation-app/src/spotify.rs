use halation_core::{NowPlaying, PlayState, SpotifyCommand, SpotifyLink, SpotifyState};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// Shared polling link. Platform code fills in one reading at a time.
pub struct RealSpotifyLink {
    inner: Arc<Mutex<Inner>>,
}

struct Inner {
    running: bool,
    may_ask: bool,
    pending: Option<SpotifyState>,
    command: Option<SpotifyCommand>,
}

impl RealSpotifyLink {
    pub fn new() -> Self {
        Self {
            inner: Arc::new(Mutex::new(Inner {
                running: false,
                may_ask: false,
                pending: None,
                command: None,
            })),
        }
    }
}

impl Default for RealSpotifyLink {
    fn default() -> Self {
        Self::new()
    }
}

impl SpotifyLink for RealSpotifyLink {
    fn start(&mut self) {
        {
            let mut inner = self.inner.lock().unwrap();
            if inner.running {
                return;
            }
            inner.running = true;
        }
        let inner = Arc::clone(&self.inner);
        thread::spawn(move || poll(inner));
    }

    fn stop(&mut self) {
        self.inner.lock().unwrap().running = false;
    }

    fn ask_permission(&mut self) {
        self.inner.lock().unwrap().may_ask = true;
    }

    fn send(&mut self, command: SpotifyCommand) {
        self.inner.lock().unwrap().command = Some(command);
    }

    fn take_reading(&mut self) -> Option<SpotifyState> {
        self.inner.lock().unwrap().pending.take()
    }
}

fn poll(inner: Arc<Mutex<Inner>>) {
    let mut last = SpotifyState::Closed;
    while inner.lock().unwrap().running {
        let (may_ask, command) = {
            let mut guard = inner.lock().unwrap();
            (guard.may_ask, guard.command.take())
        };
        if let Some(command) = command {
            platform_send(command);
            thread::sleep(Duration::from_millis(400));
        }
        if let Some(state) = platform_read(may_ask) {
            if may_ask {
                inner.lock().unwrap().may_ask = false;
            }
            last = state.clone();
            inner.lock().unwrap().pending = Some(state);
        }
        let wait = match &last {
            SpotifyState::Item(item) if item.state == PlayState::Playing => 1,
            _ => 3,
        };
        let started = Instant::now();
        while started.elapsed() < Duration::from_secs(wait) {
            if !inner.lock().unwrap().running {
                return;
            }
            if inner.lock().unwrap().command.is_some() || inner.lock().unwrap().may_ask {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
    }
}

fn platform_read(ask: bool) -> Option<SpotifyState> {
    #[cfg(target_os = "macos")]
    {
        crate::macos::read_spotify(ask)
    }
    #[cfg(target_os = "linux")]
    {
        let _ = ask;
        crate::linux::read_spotify()
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    {
        let _ = ask;
        Some(SpotifyState::Missing)
    }
}

fn platform_send(command: SpotifyCommand) {
    #[cfg(target_os = "macos")]
    crate::macos::send_spotify(command);
    #[cfg(target_os = "linux")]
    crate::linux::send_spotify(command);
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    let _ = command;
}

pub fn open_spotify() -> Box<dyn SpotifyLink> {
    Box::new(RealSpotifyLink::new())
}

pub fn now_seconds() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

/// Fields read from the Spotify desktop client over MPRIS.
#[derive(Clone, Debug, Default)]
pub struct MprisMetadata {
    pub track_id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub album_artist: String,
    pub length_us: i64,
    pub art_url: Option<String>,
}

pub fn state_from_mpris(
    playback: &str,
    metadata: &MprisMetadata,
    position_us: i64,
    read_at: f64,
) -> SpotifyState {
    let state = match playback {
        "Playing" => PlayState::Playing,
        "Paused" => PlayState::Paused,
        _ => return SpotifyState::Nothing,
    };
    if metadata.title.is_empty() && metadata.track_id.is_empty() {
        return SpotifyState::Nothing;
    }
    let id = spotify_id(&metadata.track_id);
    SpotifyState::Item(NowPlaying {
        id,
        title: metadata.title.clone(),
        artist: metadata.artist.clone(),
        album: metadata.album.clone(),
        album_artist: if metadata.album_artist.is_empty() {
            metadata.artist.clone()
        } else {
            metadata.album_artist.clone()
        },
        length: metadata.length_us as f64 / 1_000_000.0,
        cover_url: metadata.art_url.clone(),
        state,
        position: position_us as f64 / 1_000_000.0,
        read_at,
    })
}

fn spotify_id(track_id: &str) -> String {
    if let Some(rest) = track_id.rsplit('/').next() {
        if track_id.contains("/com/spotify/track/") {
            return format!("spotify:track:{rest}");
        }
        if track_id.contains("/com/spotify/ad/") {
            return format!("spotify:ad:{rest}");
        }
        if track_id.contains("/com/spotify/episode/") {
            return format!("spotify:episode:{rest}");
        }
        if track_id.contains("/com/spotify/local/") {
            return format!("spotify:local:{rest}");
        }
    }
    if track_id.starts_with("spotify:") {
        track_id.to_string()
    } else if track_id.is_empty() {
        "spotify:track:unknown".into()
    } else {
        format!("spotify:track:{track_id}")
    }
}
