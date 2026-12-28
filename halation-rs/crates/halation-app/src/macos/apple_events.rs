use crate::spotify::now_seconds;
use halation_core::{NowPlaying, PlayState, SpotifyCommand, SpotifyState};
use std::process::Command;

/// Reads the Spotify Mac app with Apple Events, through `osascript`.
/// Never launches Spotify: the script checks that it is already running.
pub fn read_spotify(ask: bool) -> Option<SpotifyState> {
    if !spotify_running() {
        return Some(if spotify_installed() {
            SpotifyState::Closed
        } else {
            SpotifyState::Missing
        });
    }
    if !ask {
        // The first real read is what makes macOS ask. Until then the app stays quiet.
    }
    let script = r#"
        tell application "System Events"
            if not (exists process "Spotify") then return "closed"
        end tell
        tell application "Spotify"
            if player state is stopped then return "nothing"
            set s to player state as string
            set t to current track
            set tid to id of t
            set nm to name of t
            set ar to artist of t
            set al to album of t
            set aa to album artist of t
            set du to duration of t
            set au to artwork url of t
            set po to player position
            return s & "\n" & tid & "\n" & nm & "\n" & ar & "\n" & al & "\n" & aa & "\n" & du & "\n" & au & "\n" & po
        end tell
    "#;
    match run(script) {
        Ok(text) if text.trim() == "closed" => Some(SpotifyState::Closed),
        Ok(text) if text.trim() == "nothing" => Some(SpotifyState::Nothing),
        Ok(text) => parse_reading(&text),
        Err(error) if error.contains("-1743") || error.contains("Not authorized") => {
            Some(if ask {
                SpotifyState::Refused
            } else {
                SpotifyState::NotAsked
            })
        }
        Err(_) => None,
    }
}

pub fn send_spotify(command: SpotifyCommand) {
    if !spotify_running() {
        return;
    }
    let script = match command {
        SpotifyCommand::PlayPause => "tell application \"Spotify\" to playpause".to_string(),
        SpotifyCommand::Play => "tell application \"Spotify\" to play".to_string(),
        SpotifyCommand::Pause => "tell application \"Spotify\" to pause".to_string(),
        SpotifyCommand::Next => "tell application \"Spotify\" to next track".to_string(),
        SpotifyCommand::Previous => "tell application \"Spotify\" to previous track".to_string(),
        SpotifyCommand::Jump(position) => format!(
            "tell application \"Spotify\" to set player position to {}",
            position.max(0.0)
        ),
    };
    let _ = run(&script);
}

fn parse_reading(text: &str) -> Option<SpotifyState> {
    let mut lines = text.lines();
    let state = match lines.next()?.trim() {
        "playing" => PlayState::Playing,
        "paused" => PlayState::Paused,
        _ => return Some(SpotifyState::Nothing),
    };
    let id = lines.next()?.trim().to_string();
    if id.is_empty() {
        return Some(SpotifyState::Nothing);
    }
    let title = lines.next().unwrap_or("").to_string();
    let artist = lines.next().unwrap_or("").to_string();
    let album = lines.next().unwrap_or("").to_string();
    let album_artist = lines.next().unwrap_or("").to_string();
    // Spotify's dictionary says seconds, but it sends milliseconds.
    let length = lines.next().unwrap_or("0").trim().parse::<f64>().unwrap_or(0.0) / 1000.0;
    let cover = lines.next().unwrap_or("").trim();
    let position = lines.next().unwrap_or("0").trim().parse::<f64>().unwrap_or(0.0);
    Some(SpotifyState::Item(NowPlaying {
        id,
        title,
        artist: artist.clone(),
        album,
        album_artist: if album_artist.is_empty() {
            artist
        } else {
            album_artist
        },
        length,
        cover_url: if cover.is_empty() {
            None
        } else {
            Some(cover.to_string())
        },
        state,
        position,
        read_at: now_seconds(),
    }))
}

fn run(script: &str) -> Result<String, String> {
    let output = Command::new("osascript")
        .arg("-e")
        .arg(script)
        .output()
        .map_err(|error| error.to_string())?;
    if output.status.success() {
        Ok(String::from_utf8_lossy(&output.stdout).to_string())
    } else {
        Err(String::from_utf8_lossy(&output.stderr).to_string())
    }
}

fn spotify_running() -> bool {
    Command::new("osascript")
        .args([
            "-e",
            "tell application \"System Events\" to (name of processes) contains \"Spotify\"",
        ])
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).contains("true"))
        .unwrap_or(false)
}

fn spotify_installed() -> bool {
    std::path::Path::new("/Applications/Spotify.app").exists()
}
