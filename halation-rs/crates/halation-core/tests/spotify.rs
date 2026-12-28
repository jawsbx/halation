use halation_core::{
    time_text, FakeSong, FakeSpotifyLink, ItemKind, NowPlaying, PlayState, SpotifyCommand, SpotifyLink,
    SpotifyState,
};
use std::sync::{Arc, Mutex};

fn song(id: &str, title: &str) -> FakeSong {
    FakeSong {
        id: id.into(),
        title: title.into(),
        artist: "A".into(),
        album: "".into(),
        album_artist: "".into(),
        length: 60.0,
        cover: None,
    }
}

#[test]
fn kinds_come_from_the_id() {
    assert_eq!(ItemKind::from_id("spotify:track:123"), ItemKind::Song);
    assert_eq!(ItemKind::from_id("spotify:ad:123"), ItemKind::Advert);
    assert_eq!(ItemKind::from_id("spotify:episode:123"), ItemKind::Podcast);
    assert_eq!(
        ItemKind::from_id("spotify:local:Artist:Album:Song:200"),
        ItemKind::LocalFile
    );
    assert_eq!(ItemKind::from_id(""), ItemKind::Song);
}

#[test]
fn pretend_spotify_follows_every_command() {
    let clock = Arc::new(Mutex::new(0.0));
    let tick = clock.clone();
    let mut link = FakeSpotifyLink::with_clock(
        vec![song("spotify:track:1", "One"), song("spotify:track:2", "Two")],
        move || *tick.lock().unwrap(),
    );
    let after = |link: &mut FakeSpotifyLink, command: SpotifyCommand| {
        link.send(command);
        match link.take_reading() {
            Some(SpotifyState::Item(item)) => item,
            other => panic!("no item: {other:?}"),
        }
    };
    let now = after(&mut link, SpotifyCommand::Jump(30.0));
    assert!((now.position - 30.0).abs() < 0.1);
    let now = after(&mut link, SpotifyCommand::Pause);
    assert_eq!(now.state, PlayState::Paused);
    let now = after(&mut link, SpotifyCommand::Play);
    assert_eq!(now.state, PlayState::Playing);
    let now = after(&mut link, SpotifyCommand::Next);
    assert_eq!(now.title, "Two");
    let now = after(&mut link, SpotifyCommand::Previous);
    assert_eq!(now.title, "One");
}

#[test]
fn time_text_formats_clock() {
    assert_eq!(time_text(64.9), "1:04");
    assert_eq!(time_text(3725.0), "1:02:05");
    assert_eq!(time_text(-1.0), "0:00");
}

#[test]
fn pretend_songs_file_is_readable() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Halation/Spotify/PretendSongs.json");
    let text = std::fs::read_to_string(path).unwrap();
    let songs: Vec<FakeSong> = serde_json::from_str(&text).unwrap();
    assert_eq!(songs.len(), 6);
    let mut link = FakeSpotifyLink::new(songs);
    link.start();
    match link.take_reading() {
        Some(SpotifyState::Item(NowPlaying { title, .. })) => assert_eq!(title, "Soft Heat"),
        other => panic!("{other:?}"),
    }
}
