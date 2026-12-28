use halation_core::{Beat, BeatFinder};
use serde::Deserialize;

#[derive(Deserialize)]
struct Recording {
    loudness: Vec<f32>,
    bands: Vec<Vec<f32>>,
    strong: Vec<i32>,
}

#[test]
fn finds_the_same_beats_in_a_real_song() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../Halation/Tests/RealSong.json");
    let song: Recording = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let mut finder = BeatFinder::new();
    let mut found = Vec::new();
    for i in 0..song.loudness.len() {
        if finder.step(&song.bands[i], song.loudness[i], i as f64 * 512.0 / 48000.0) == Beat::Strong {
            found.push(i as i32);
        }
    }
    let expected: Vec<i32> = song.strong.iter().copied().filter(|b| *b > 150).collect();
    let matched = expected
        .iter()
        .filter(|beat| found.iter().any(|f| (f - *beat).abs() <= 1))
        .count();
    assert!(expected.len() > 15);
    assert!(
        matched as f64 > expected.len() as f64 * 0.9,
        "{matched} of {}",
        expected.len()
    );
    assert!((found.len() as f64) < song.strong.len() as f64 * 1.15);
}

#[test]
fn never_more_than_three_strong_pulses_a_second() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../Halation/Tests/RealSong.json");
    let song: Recording = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let mut finder = BeatFinder::new();
    let mut strong = Vec::new();
    for i in 0..song.loudness.len() {
        if finder.step(&song.bands[i], song.loudness[i], i as f64 * 512.0 / 48000.0) == Beat::Strong {
            strong.push(i as f64 * 512.0 / 48000.0);
        }
    }
    for pair in strong.windows(2) {
        assert!(pair[1] - pair[0] >= 1.0 / 3.0 - 1e-9);
    }
}
