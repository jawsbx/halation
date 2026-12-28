use halation_core::{
    EdgeLight, LightColor, LightInput, LightLook, LightMode, LightWhat, Pace, SoundDelay, SoundFrame,
};

fn run(light: &mut EdgeLight, input: &mut LightInput, seconds: f64, moving: bool) -> LightLook {
    let mut look = LightLook::default();
    for _ in 0..(seconds * 120.0) as i32 {
        if moving && input.is_playing {
            input.position = (input.position + 1.0 / 120.0).min(input.length);
        }
        look = light.step(input, 1.0 / 120.0);
    }
    look
}

fn song_input() -> LightInput {
    LightInput {
        what: LightWhat::Song("a".into()),
        position: 0.0,
        length: 200.0,
        is_playing: true,
        beat: 0.0,
        mode: LightMode::Lap,
        color: None,
        reduces_motion: false,
    }
}

#[test]
fn late_color_blends_without_a_fade() {
    let mut light = EdgeLight::new();
    let mut input = song_input();
    input.position = 100.0;
    assert_eq!(run(&mut light, &mut input, 3.0, true).color, LightColor::UNKNOWN);
    input.color = Some(LightColor::from_hex(0xFF0000));
    let mut last = LightColor::UNKNOWN;
    for _ in 0..240 {
        let look = light.step(&input, 1.0 / 120.0);
        assert!(look.strength > 0.99);
        assert!((look.color.green - last.green).abs() < 0.05);
        last = look.color;
    }
    assert_eq!(last, LightColor::from_hex(0xFF0000));
}

#[test]
fn halfway_is_bottom_centre() {
    let mut light = EdgeLight::new();
    let mut input = song_input();
    input.position = 98.0;
    let look = run(&mut light, &mut input, 2.0, true);
    assert!((look.head - 0.5).abs() < 0.0001);
    assert!((look.reach - 0.5).abs() < 0.0001);
    assert!((look.strength - 1.0).abs() < 0.02);
}

#[test]
fn pausing_rests() {
    let mut light = EdgeLight::new();
    let mut input = song_input();
    input.position = 50.0;
    input.beat = 1.0;
    assert!(run(&mut light, &mut input, 3.0, true).beat > 0.99);
    input.is_playing = false;
    let look = run(&mut light, &mut input, 3.0, true);
    assert!(look.beat < 0.01);
    assert!((look.strength - 0.55).abs() < 0.01);
    assert_eq!(run(&mut light, &mut input, 1.0, true), look);
}

#[test]
fn reduce_motion_has_no_beats() {
    let mut light = EdgeLight::new();
    let mut input = song_input();
    input.beat = 1.0;
    input.reduces_motion = true;
    assert_eq!(run(&mut light, &mut input, 3.0, true).beat, 0.0);
}

fn lit_at(delay: f64) -> f64 {
    let mut late = SoundDelay::default();
    for i in 0..240 {
        let t = i as f64 / 120.0;
        let out = late.step(
            SoundFrame {
                beat: if t >= 1.0 { 1.0 } else { 0.0 },
                beats: if t >= 1.0 { 1 } else { 0 },
                ..SoundFrame::default()
            },
            t,
            delay,
        );
        if out.beat == 1.0 {
            assert_eq!(out.beats, 1);
            return t;
        }
    }
    f64::INFINITY
}

#[test]
fn beat_waits_for_bluetooth() {
    assert!((lit_at(0.017) - 1.0).abs() < 0.001);
    assert!((lit_at(0.2) - 1.18).abs() < 0.01);
    assert!((lit_at(3.0) - 1.5).abs() < 0.01);
}

#[test]
fn pace_picks_full_calm_and_still() {
    assert_eq!(
        Pace::pick(true, 60.0, false, 0.0, true, 60.0),
        Pace::Full
    );
    assert_eq!(Pace::pick(false, 0.7, false, 0.0, true, 0.0), Pace::Full);
    assert_eq!(Pace::pick(false, 60.0, false, 0.0, false, 60.0), Pace::Calm);
    assert_eq!(Pace::pick(false, 60.0, true, 0.0, true, 60.0), Pace::Full);
    assert_eq!(Pace::pick(false, 60.0, false, 0.0, true, 0.0), Pace::Calm);
    assert_eq!(Pace::pick(false, 60.0, false, 0.0, true, 5.0), Pace::Still);
    assert_eq!(Pace::pick(false, 60.0, false, 2.0, true, 0.0), Pace::Still);
    assert_eq!(Pace::Calm.rate(120.0), 60.0);
    assert_eq!(Pace::Calm.rate(110.0), 55.0);
}
