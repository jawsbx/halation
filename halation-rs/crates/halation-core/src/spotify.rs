/// Playing or paused.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlayState {
    Playing,
    Paused,
}

/// What sort of thing is playing, told apart by the start of its Spotify ID.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ItemKind {
    Song,
    LocalFile,
    Advert,
    Podcast,
}

impl ItemKind {
    pub fn from_id(id: &str) -> Self {
        let mut parts = id.split(':');
        let first = parts.next().unwrap_or("");
        let second = parts.next().unwrap_or("");
        if first != "spotify" {
            return Self::Song;
        }
        match second {
            "ad" => Self::Advert,
            "episode" | "show" | "chapter" => Self::Podcast,
            "local" => Self::LocalFile,
            _ => Self::Song,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct NowPlaying {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub album_artist: String,
    pub length: f64,
    pub cover_url: Option<String>,
    pub state: PlayState,
    pub position: f64,
    pub read_at: f64,
}

impl NowPlaying {
    pub fn kind(&self) -> ItemKind {
        ItemKind::from_id(&self.id)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum SpotifyState {
    Missing,
    Closed,
    NotAsked,
    Asking,
    Refused,
    Nothing,
    Item(NowPlaying),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum SpotifyCommand {
    PlayPause,
    Play,
    Pause,
    Next,
    Previous,
    Jump(f64),
}

/// The only way the app talks to Spotify. The real link and the pretend one both follow it.
pub trait SpotifyLink {
    fn start(&mut self);
    fn stop(&mut self);
    fn ask_permission(&mut self);
    fn send(&mut self, command: SpotifyCommand);
    /// Latest reading, if one has been published since the last take.
    fn take_reading(&mut self) -> Option<SpotifyState>;
}
