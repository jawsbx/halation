use halation_app::{
    cache_name, choose_linux_node, state_from_mpris, AudioNode, CaptureKind, CoverStore,
    LyricsFinder, MarksAmount, MprisMetadata, Paths, Settings, Shape, SoundAnalyzer,
    LINUX_BEAT_FALLBACK_NOTE,
};
use halation_core::{LyricSong, Pixels, PlayState, SpotifyState};
use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

fn temp(name: &str) -> PathBuf {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let path = std::env::temp_dir().join(format!("halation-{name}-{stamp}"));
    fs::create_dir_all(&path).unwrap();
    path
}

#[test]
fn linux_paths_use_xdg_names() {
    if cfg!(target_os = "macos") {
        return;
    }
    let paths = Paths::system();
    assert!(paths.config.ends_with("halation") || paths.config.ends_with("Halation"));
    assert!(paths.cache.to_string_lossy().contains("halation") || paths.cache.to_string_lossy().contains("Halation"));
}

#[test]
fn settings_round_trip() {
    let root = temp("settings");
    let paths = Paths {
        config: root.join("config"),
        cache: root.join("cache"),
    };
    let mut settings = Settings::load(&paths);
    assert!(!settings.follows_beat());
    assert!(settings.looks_up_lyrics());
    assert_eq!(settings.marks(), MarksAmount::Full);
    settings.set_follows_beat(true);
    settings.set_glow(9.0);
    settings.set_has_set_up(true);
    let again = Settings::load(&paths);
    assert!(again.follows_beat());
    assert_eq!(again.glow(), Settings::MOST_GLOW);
    assert!(again.has_set_up());
}

#[test]
fn mpris_reading_matches_spotify_fields() {
    let state = state_from_mpris(
        "Playing",
        &MprisMetadata {
            track_id: "/com/spotify/track/abc".into(),
            title: "Kiln".into(),
            artist: "Ada".into(),
            album: "Kiln".into(),
            album_artist: "Ada".into(),
            length_us: 180_000_000,
            art_url: Some("https://i.scdn.co/image/kiln".into()),
        },
        12_500_000,
        10.0,
    );
    match state {
        SpotifyState::Item(item) => {
            assert_eq!(item.id, "spotify:track:abc");
            assert_eq!(item.title, "Kiln");
            assert_eq!(item.state, PlayState::Playing);
            assert!((item.position - 12.5).abs() < 0.001);
            assert!((item.length - 180.0).abs() < 0.001);
        }
        other => panic!("{other:?}"),
    }
}

#[test]
fn pipewire_prefers_spotify_then_falls_back() {
    let nodes = vec![
        AudioNode {
            id: 3,
            name: "alsa_output".into(),
            application: String::new(),
            media_class: "Audio/Sink".into(),
        },
        AudioNode {
            id: 9,
            name: "spotify".into(),
            application: "Spotify".into(),
            media_class: "Stream/Output/Audio".into(),
        },
    ];
    assert_eq!(
        choose_linux_node(&nodes),
        Some((9, CaptureKind::SpotifyStream))
    );
    assert_eq!(
        choose_linux_node(&nodes[..1]),
        Some((3, CaptureKind::SinkMonitor))
    );
    assert!(LINUX_BEAT_FALLBACK_NOTE.contains("default output"));
}

#[test]
fn silence_makes_no_beats() {
    let mut analyzer = SoundAnalyzer::new(48000.0);
    analyzer.feed(&vec![0.0; 48000 * 2]);
    assert_eq!(analyzer.beats, 0);
    assert_eq!(analyzer.frame.bands.iter().cloned().fold(0.0, f32::max), 0.0);
}

#[test]
fn tones_land_in_the_right_bands() {
    for (frequency, expected) in [(50.0, 0..=2), (440.0, 8..=11), (3000.0, 16..=19), (12000.0, 22..=23)]
    {
        let mut analyzer = SoundAnalyzer::new(48000.0);
        let samples: Vec<f32> = (0..48000 * 2)
            .map(|i| (0.3 * (2.0 * std::f64::consts::PI * frequency * i as f64 / 48000.0).sin()) as f32)
            .collect();
        analyzer.feed(&samples);
        let peak = expected
            .clone()
            .map(|band| analyzer.frame.bands[band])
            .fold(0.0, f32::max);
        assert!(peak > 0.5, "{frequency} Hz peak {peak}");
    }
}

#[test]
fn made_up_song_finds_beats() {
    let (samples, beats) = made_up(120.0, 48000.0, 8.0);
    let mut analyzer = SoundAnalyzer::new(48000.0);
    analyzer.feed(&samples);
    let truth: Vec<f64> = beats.into_iter().filter(|beat| *beat > 2.0).collect();
    let found: Vec<f64> = analyzer
        .beat_times
        .iter()
        .copied()
        .filter(|beat| *beat > 1.9)
        .collect();
    let late = truth
        .iter()
        .filter(|beat| {
            found
                .iter()
                .any(|heard| *heard - **beat > -0.02 && *heard - **beat < 0.08)
        })
        .count();
    assert!(late as f64 > truth.len() as f64 * 0.7, "matched {late} of {}", truth.len());
    let gaps: Vec<f64> = analyzer
        .strong_beats
        .windows(2)
        .map(|pair| pair[1] - pair[0])
        .collect();
    if let Some(min) = gaps.into_iter().reduce(f64::min) {
        assert!(min >= 1.0 / 3.0 - 0.001);
    }
}

#[test]
fn lyrics_cache_round_trip_without_network() {
    let folder = temp("lyrics");
    let mut finder = LyricsFinder::with_fetch(
        folder.clone(),
        Box::new(|url| {
            if url.contains("/api/get") {
                Ok(halation_app::test_http(
                    200,
                    br#"{"id":7,"trackName":"Kiln","artistName":"Ada","albumName":"Kiln","duration":180.0,"instrumental":false,"syncedLyrics":"[00:01.00]Hello"}"#.to_vec(),
                ))
            } else {
                Ok(halation_app::test_http(200, b"[]".to_vec()))
            }
        }),
    );
    let song = LyricSong {
        id: "spotify:track:kiln".into(),
        title: "Kiln".into(),
        artist: "Ada".into(),
        album: "Kiln".into(),
        length: 180.0,
    };
    let found = finder.find(&song).unwrap();
    assert!(!found.choices.is_empty());
    let saved = finder.saved(&song).unwrap();
    assert_eq!(saved.choices[0].record, found.choices[0].record);
    assert_eq!(cache_name(&song.id).len(), 32);
}

#[test]
fn cover_cache_reads_a_pretend_cover() {
    let folder = temp("covers");
    let cover = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Halation/Spotify/PretendCovers/kiln.jpg");
    let bytes = fs::read(&cover).expect("pretend cover");
    let store = CoverStore::with_fetch(folder, Box::new(move |_| Ok(bytes.clone())));
    let art = store.load("https://example.test/kiln.jpg", 0).unwrap();
    assert!(art.width > 40);
    let again = store.load("https://example.test/kiln.jpg", 0).unwrap();
    assert_eq!(again.colors, art.colors);
}

#[test]
fn same_cover_shape_matches_itself() {
    let mut red = vec![0.1; 24 * 24];
    let mut green = vec![0.2; 24 * 24];
    let mut blue = vec![0.3; 24 * 24];
    for i in 0..24 * 24 {
        red[i] = (i % 24) as f32 / 24.0;
        green[i] = (i / 24) as f32 / 24.0;
    }
    let pixels = Pixels::new(24, red, green, blue);
    let shape = Shape::from_pixels(&pixels, 1.0).unwrap();
    assert!(shape.is_like(&shape));
    assert!(shape.is_clean_square());
}

fn made_up(bpm: f64, rate: f64, seconds: f64) -> (Vec<f32>, Vec<f64>) {
    let gap = 60.0 / bpm;
    let beats: Vec<f64> = (0..)
        .map(|i| i as f64 * gap)
        .take_while(|beat| *beat < seconds)
        .collect();
    let mut seed: u32 = 7;
    let mut noise = || {
        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
        seed as f64 / u32::MAX as f64 * 2.0 - 1.0
    };
    let samples = (0..(seconds * rate) as usize)
        .map(|i| {
            let t = i as f64 / rate;
            let p = t % gap;
            let h = t % (gap / 2.0);
            let kick = (2.0 * std::f64::consts::PI * (52.0 * p + 5.0 * (1.0 - (-p * 38.0).exp()))).sin()
                * (-p * 13.0).exp();
            let bass = (2.0 * std::f64::consts::PI * 82.0 * t).sin() * 0.15
                + (2.0 * std::f64::consts::PI * 164.0 * t).sin() * 0.075;
            let pad = (2.0 * std::f64::consts::PI * 330.0 * t).sin() * 0.06
                + (2.0 * std::f64::consts::PI * 495.0 * t).sin() * 0.05;
            (0.5 * (kick * 0.9 + bass + pad + noise() * (-h * 70.0).exp() * 0.16)) as f32
        })
        .collect();
    (samples, beats)
}
