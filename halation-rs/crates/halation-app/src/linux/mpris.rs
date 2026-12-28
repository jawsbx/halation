use crate::spotify::{now_seconds, state_from_mpris, MprisMetadata};
use halation_core::{SpotifyCommand, SpotifyState};
use std::collections::HashMap;
use std::process::Command;
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::OwnedValue;

const BUS: &str = "org.mpris.MediaPlayer2.spotify";
const PATH: &str = "/org/mpris/MediaPlayer2";
const PLAYER: &str = "org.mpris.MediaPlayer2.Player";

pub fn read_spotify() -> Option<SpotifyState> {
    let Ok(connection) = Connection::session() else {
        return Some(if spotify_installed() {
            SpotifyState::Closed
        } else {
            SpotifyState::Missing
        });
    };
    if !name_taken(&connection) {
        return Some(if spotify_installed() {
            SpotifyState::Closed
        } else {
            SpotifyState::Missing
        });
    }
    let Ok(proxy) = Proxy::new(&connection, BUS, PATH, PLAYER) else {
        return None;
    };
    let playback: String = proxy.get_property("PlaybackStatus").unwrap_or_default();
    let position: i64 = proxy.get_property("Position").unwrap_or(0);
    let metadata: HashMap<String, OwnedValue> = proxy.get_property("Metadata").unwrap_or_default();
    Some(state_from_mpris(
        &playback,
        &metadata_from_map(&metadata),
        position,
        now_seconds(),
    ))
}

pub fn send_spotify(command: SpotifyCommand) {
    let Ok(connection) = Connection::session() else {
        return;
    };
    let Ok(proxy) = Proxy::new(&connection, BUS, PATH, PLAYER) else {
        return;
    };
    let _ = match command {
        SpotifyCommand::PlayPause => proxy.call_method("PlayPause", &()),
        SpotifyCommand::Play => proxy.call_method("Play", &()),
        SpotifyCommand::Pause => proxy.call_method("Pause", &()),
        SpotifyCommand::Next => proxy.call_method("Next", &()),
        SpotifyCommand::Previous => proxy.call_method("Previous", &()),
        SpotifyCommand::Jump(position) => {
            let track = current_track(&proxy).unwrap_or_else(|| "/org/mpris/MediaPlayer2/TrackList/NoTrack".into());
            let micros = (position.max(0.0) * 1_000_000.0) as i64;
            proxy.call_method("SetPosition", &(track, micros))
        }
    };
}

fn name_taken(connection: &Connection) -> bool {
    let Ok(proxy) = Proxy::new(
        connection,
        "org.freedesktop.DBus",
        "/org/freedesktop/DBus",
        "org.freedesktop.DBus",
    ) else {
        return false;
    };
    proxy
        .call_method("NameHasOwner", &(BUS))
        .ok()
        .and_then(|reply| reply.body().deserialize::<bool>().ok())
        .unwrap_or(false)
}

fn current_track(proxy: &Proxy<'_>) -> Option<String> {
    let metadata: HashMap<String, OwnedValue> = proxy.get_property("Metadata").ok()?;
    string_value(metadata.get("mpris:trackid")?)
}

fn metadata_from_map(map: &HashMap<String, OwnedValue>) -> MprisMetadata {
    MprisMetadata {
        track_id: map
            .get("mpris:trackid")
            .and_then(string_value)
            .unwrap_or_default(),
        title: map
            .get("xesam:title")
            .and_then(string_value)
            .unwrap_or_default(),
        artist: map
            .get("xesam:artist")
            .and_then(first_string)
            .unwrap_or_default(),
        album: map
            .get("xesam:album")
            .and_then(string_value)
            .unwrap_or_default(),
        album_artist: map
            .get("xesam:albumArtist")
            .and_then(first_string)
            .unwrap_or_default(),
        length_us: map.get("mpris:length").and_then(i64_value).unwrap_or(0),
        art_url: map.get("mpris:artUrl").and_then(string_value),
    }
}

fn string_value(value: &OwnedValue) -> Option<String> {
    if let Ok(text) = <&str>::try_from(value) {
        return Some(text.to_string());
    }
    None
}

fn first_string(value: &OwnedValue) -> Option<String> {
    if let Ok(list) = value.downcast_ref::<zbus::zvariant::Array>() {
        if let Ok(Some(item)) = list.get::<&zbus::zvariant::Value>(0) {
            if let Ok(text) = <&str>::try_from(item) {
                return Some(text.to_string());
            }
        }
    }
    string_value(value)
}

fn i64_value(value: &OwnedValue) -> Option<i64> {
    i64::try_from(value)
        .ok()
        .or_else(|| u64::try_from(value).ok().map(|v| v as i64))
        .or_else(|| i32::try_from(value).ok().map(|v| v as i64))
}

fn spotify_installed() -> bool {
    Command::new("sh")
        .args(["-c", "command -v spotify >/dev/null || command -v spotify-launcher >/dev/null"])
        .status()
        .map(|status| status.success())
        .unwrap_or(false)
}
