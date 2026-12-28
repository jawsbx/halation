use halation_core::{Correction, NowPlaying, PlayState, SongClock};

fn item(position: f64, at: f64) -> NowPlaying {
    item_full(position, at, "spotify:track:a", PlayState::Playing, 240.0)
}

fn item_full(position: f64, at: f64, id: &str, state: PlayState, length: f64) -> NowPlaying {
    NowPlaying {
        id: id.into(),
        title: "Soft Heat".into(),
        artist: "Odd Marrow".into(),
        album: "KILN".into(),
        album_artist: "Odd Marrow".into(),
        length,
        cover_url: None,
        state,
        position,
        read_at: at,
    }
}

fn started() -> SongClock {
    let mut clock = SongClock::new();
    assert_eq!(clock.read(&item(10.0, 100.0)), Correction::Started);
    clock
}

#[test]
fn runs_between_readings() {
    assert!((started().position(100.75) - 10.75).abs() < 1e-9);
}

#[test]
fn ignores_small_errors() {
    let mut clock = started();
    assert_eq!(clock.read(&item(11.02, 101.0)), Correction::Ignored);
    assert!((clock.position(101.0) - 11.0).abs() < 1e-9);
}

#[test]
fn eases_medium_errors_without_a_jump() {
    for error in [0.2, -0.35, 0.05] {
        let mut clock = started();
        match clock.read(&item(11.0 + error, 101.0)) {
            Correction::Eased(amount) => assert!((amount - error).abs() < 1e-9),
            other => panic!("{error} should ease, got {other:?}"),
        }
        assert!((clock.position(101.0) - 11.0).abs() < 1e-9);
        let mut last = clock.position(101.0);
        for step in 1..=120 {
            let next = clock.position(101.0 + step as f64 / 60.0);
            assert!(next > last, "never goes backwards");
            assert!(next - last < 1.0 / 60.0 * 1.41);
            last = next;
        }
        assert!((clock.position(102.0) - (12.0 + error)).abs() < 1e-9);
    }
}

#[test]
fn jumps_on_large_errors() {
    let mut clock = started();
    assert!(matches!(clock.read(&item(95.0, 101.0)), Correction::Jumped(_)));
    assert!((clock.position(101.5) - 95.5).abs() < 1e-9);
}

#[test]
fn pause_holds_still_and_resumes() {
    let mut clock = started();
    clock.read(&item_full(11.0, 101.0, "spotify:track:a", PlayState::Paused, 240.0));
    assert!((clock.position(160.0) - 11.0).abs() < 1e-9);
    clock.read(&item(11.0, 161.0));
    assert!((clock.position(162.0) - 12.0).abs() < 1e-9);
}

#[test]
fn dragging_while_paused_is_followed() {
    let mut clock = started();
    clock.read(&item_full(11.0, 101.0, "spotify:track:a", PlayState::Paused, 240.0));
    clock.read(&item_full(80.0, 104.0, "spotify:track:a", PlayState::Paused, 240.0));
    assert!((clock.position(105.0) - 80.0).abs() < 1e-9);
}

#[test]
fn new_song_starts_fresh() {
    let mut clock = started();
    assert_eq!(
        clock.read(&item_full(0.1, 101.0, "spotify:track:b", PlayState::Playing, 240.0)),
        Correction::Started
    );
    assert!((clock.position(101.0) - 0.1).abs() < 1e-9);
}

#[test]
fn stops_at_the_end() {
    assert_eq!(started().position(9999.0), 240.0);
}

#[test]
fn stays_within_50_milliseconds() {
    let mut clock = SongClock::new();
    let mut worst: f64 = 0.0;
    let mut seed = 1u64;
    let mut rand = |lo: f64, hi: f64| {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        lo + (hi - lo) * ((seed >> 11) as f64 / ((1u64 << 53) as f64))
    };
    for second in 0..238 {
        let time = 500.0 + second as f64 + rand(0.0, 0.04);
        let truth = (time - 500.0) * 1.0002;
        clock.read(&item(truth + rand(-0.008, 0.008), time));
        for part in 0..20 {
            let t = time + part as f64 / 20.0;
            worst = worst.max((clock.position(t) - (t - 500.0) * 1.0002).abs());
        }
    }
    assert!(worst < 0.050, "worst {worst}");
}
