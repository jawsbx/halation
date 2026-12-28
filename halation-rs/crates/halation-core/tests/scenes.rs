use halation_core::{
    ArtShape, CoverTurns, Fade, Hand, LyricSheet, LyricWord, Phrase, Rect, RoomContent, RoomDirector,
    RoomLayout, RoomScene, ScenePlan, Showing, Timing, WordsWait,
};

fn sheet(starts: &[f64]) -> LyricSheet {
    LyricSheet::new(
        Timing::Words,
        starts
            .iter()
            .map(|start| {
                Phrase::new(vec![
                    LyricWord::new("leave", *start, start + 1.0),
                    LyricWord::new("it", start + 1.0, start + 2.0),
                ])
            })
            .collect(),
    )
}

fn steps(sheet: Option<&LyricSheet>, length: f64) -> Vec<String> {
    ScenePlan::new(sheet, length)
        .steps
        .iter()
        .map(|step| format!("{} {:.1}", step.scene.raw(), (step.start * 10.0).round() / 10.0))
        .collect()
}

#[test]
fn long_intro() {
    assert_eq!(steps(Some(&sheet(&[30.0, 33.0, 36.0])), 40.0), ["Cover 0.0", "Words 27.6"]);
}

#[test]
fn singing_starts_at_once() {
    let plan = ScenePlan::new(Some(&sheet(&[1.0, 4.0, 7.0])), 12.0);
    assert_eq!(
        plan.steps,
        [halation_core::Step {
            start: 0.0,
            scene: RoomScene::Words
        }]
    );
    assert_eq!(plan.scrap(0.0), 1.0);
    assert_eq!(plan.scrap(5.4), 1.0);
    assert_eq!(plan.scrap(6.0), 0.0);
    assert_eq!(ScenePlan::new(Some(&sheet(&[7.5])), 12.0).scrap_until, Some(7.5));
    assert!(ScenePlan::new(Some(&sheet(&[8.5])), 12.0).scrap_until.is_none());
}

#[test]
fn solos() {
    assert_eq!(
        steps(Some(&sheet(&[20.0, 50.0, 53.0])), 58.0),
        ["Cover 0.0", "Words 17.6", "Collage 27.0", "Words 47.6"]
    );
    assert_eq!(steps(Some(&sheet(&[20.0, 35.9])), 40.0), ["Cover 0.0", "Words 17.6"]);
    assert_eq!(
        steps(Some(&sheet(&[20.0])), 60.0),
        ["Cover 0.0", "Words 17.6", "Collage 27.0"]
    );
}

#[test]
fn no_lyrics() {
    assert_eq!(
        steps(None, 180.0),
        ["Cover 0.0", "Collage 30.0", "Cover 75.0", "Collage 105.0", "Cover 150.0"]
    );
    assert_eq!(steps(None, 35.0), ["Cover 0.0"]);
    assert!(steps(None, 0.0).len() > 10);
    assert_eq!(ScenePlan::cover_only().scene(500.0), RoomScene::Cover);
}

#[test]
fn every_rule_on_many_songs() {
    for seed in 0..400 {
        let mut at = Hand::roll(seed) * 25.0;
        let mut k = 0;
        let mut starts = Vec::new();
        while at < 180.0 {
            k += 1;
            starts.push(at);
            let r = Hand::roll(seed * 97 + k);
            at += 2.0 + if r > 0.85 { r * 30.0 } else { r * 5.0 };
        }
        let sheet = LyricSheet::new(
            Timing::Words,
            starts
                .iter()
                .map(|start| Phrase::new(vec![LyricWord::new("a", *start, start + 2.0)]))
                .collect(),
        );
        let plan = ScenePlan::new(Some(&sheet), 200.0);
        for pair in plan.steps.windows(2) {
            assert!(pair[1].start - pair[0].start >= ScenePlan::FADE + ScenePlan::HOLD);
            assert_ne!(pair[0].scene, pair[1].scene);
        }
        for start in &starts {
            for t in [*start, start + 1.0, start + 1.99] {
                assert_eq!(plan.scene(t), RoomScene::Words, "{seed} {t}");
            }
            if *start > 8.4 {
                assert_eq!(plan.scene(start - 2.3), RoomScene::Words);
            }
        }
        let mut step = 0.0;
        while step < 200.0 {
            if plan
                .cover_wait(step, plan.scene(step), true, Some(&sheet))
                .is_some()
            {
                assert!(step >= 30.0);
                if plan.scene(step) == RoomScene::Words {
                    assert!(!starts.iter().any(|s| *s < step + 3.4 && *s + 2.0 > step));
                }
            }
            step += 0.5;
        }
    }
}

#[test]
fn other_cover_waits() {
    let song = sheet(&[20.0, 25.0, 50.0, 53.0]);
    let plan = ScenePlan::new(Some(&song), 200.0);
    assert!(plan.cover_wait(29.0, RoomScene::Collage, true, Some(&song)).is_none());
    assert_eq!(plan.cover_wait(38.0, RoomScene::Collage, true, Some(&song)), Some(30.0));
    assert!(plan.cover_wait(191.0, RoomScene::Collage, true, Some(&song)).is_none());
    assert!(plan.cover_wait(44.0, RoomScene::Collage, true, Some(&song)).is_none());
    assert!(plan.cover_wait(51.0, RoomScene::Words, true, Some(&song)).is_none());
    assert_eq!(plan.cover_wait(51.0, RoomScene::Cover, false, Some(&song)), Some(45.0));
}

#[test]
fn new_song_waits_briefly_for_its_words() {
    let mut wait = WordsWait::default();
    assert!(!wait.step("1", false, 1.0));
    for _ in 0..17 {
        assert!(wait.step("2", true, 0.1));
    }
    assert!(!wait.step("2", false, 0.1));
    for _ in 0..14 {
        let _ = wait.step("2", true, 0.1);
    }
    assert!(!wait.step("2", true, 0.1));
    assert!(wait.step("1", true, 0.1));
}

#[test]
fn short_collages_open_on_the_face() {
    let mut art = ArtShape::default();
    assert_eq!(RoomLayout::pan_lead(&art, 6.0), 0.0);
    art.has_cutout = true;
    art.title_box = Some(Rect::new(60.0, 60.0, 1160.0, 260.0));
    art.face = Some(Rect::new(480.0, 620.0, 300.0, 360.0));
    art.box_ = Rect::new(60.0, 60.0, 1160.0, 1220.0);
    assert_eq!(RoomLayout::pan_lead(&art, 13.0), 0.0);
    assert_eq!(RoomLayout::pan_lead(&art, 11.0), RoomLayout::FACE_REACHED);
    for (w, h) in [(1920.0, 1080.0), (3024.0, 1964.0)] {
        let layout = RoomLayout::new(w, h);
        let bottom = |t: f64| layout.pan(&art, t, t) + layout.height;
        let face = art.face.unwrap().max_y() * layout.full();
        assert!(bottom(RoomLayout::FACE_REACHED) >= face);
        assert!(bottom(RoomLayout::FACE_DONE) >= face);
    }
}

#[test]
fn mashing_the_buttons() {
    let mut director = RoomDirector::default();
    let mut last = 1.0;
    let mut swaps = 0;
    let press = |scene: RoomScene, seconds: f64, director: &mut RoomDirector, last: &mut f64, swaps: &mut i32| {
        for _ in 0..(seconds * 120.0) as i32 {
            let before = director.fade.value;
            let swapped = director.step(
                Showing {
                    content: RoomContent::Song {
                        id: "1".into(),
                        title: "".into(),
                        artist: "".into(),
                    },
                    scene,
                    art: None,
                },
                None,
                1.0 / 120.0,
                |_| true,
            );
            if swapped && *swaps > 0 {
                assert!(before < 0.02);
            }
            if swapped {
                *swaps += 1;
            } else {
                assert!((director.fade.value - *last).abs() < 0.05);
            }
            *last = director.fade.value;
        }
    };
    press(RoomScene::Cover, 4.0, &mut director, &mut last, &mut swaps);
    for i in 0..60 {
        press(
            RoomScene::ALL[(Hand::roll(i) * 2.99) as usize],
            0.05 + Hand::roll(i + 99) * 0.3,
            &mut director,
            &mut last,
            &mut swaps,
        );
    }
    press(RoomScene::Collage, 5.0, &mut director, &mut last, &mut swaps);
    assert_eq!(director.shown.as_ref().unwrap().scene, RoomScene::Collage);
    assert_eq!(director.fade.value, 1.0);
    assert!(director.settled > 1.0);
}

#[test]
fn other_covers_take_turns() {
    let mut turns = CoverTurns::default();
    let others = vec!["p".into(), "q".into()];
    let at = |turns: &mut CoverTurns, seconds: i32, others: &[String], song: &str, playing: bool, wait: Option<f64>| {
        let mut out = None;
        for _ in 0..seconds * 10 {
            out = turns.step(song, others, playing, 0.1, wait);
        }
        out
    };
    assert!(at(&mut turns, 40, &others, "1", true, Some(45.0)).is_none());
    assert!(at(&mut turns, 300, &others, "1", false, Some(45.0)).is_none());
    assert!(at(&mut turns, 60, &others, "1", true, None).is_none());
    turns.reset();
    assert!(at(&mut turns, 40, &others, "1", true, Some(45.0)).is_none());
    assert_eq!(at(&mut turns, 10, &others, "1", true, Some(45.0)).as_deref(), Some("p"));
    assert_eq!(at(&mut turns, 45, &others, "1", true, Some(45.0)).as_deref(), Some("q"));
    assert!(at(&mut turns, 1, &["p".into()], "1", true, Some(45.0)).is_none());
    assert!(at(&mut turns, 1, &others, "2", true, Some(45.0)).is_none());
    assert!(at(&mut turns, 200, &[], "2", true, Some(45.0)).is_none());
}

#[test]
fn design_size_is_exact() {
    let layout = RoomLayout::new(1920.0, 1080.0);
    let print = layout.print(&ArtShape::default());
    assert!((layout.width - 1280.0).abs() < 0.001);
    assert_eq!(layout.scale, 1.5);
    assert!((layout.tear() - 604.0).abs() < 0.001);
    assert_eq!(print, Rect::new(560.0, 0.0, 720.0, 720.0));
}

#[test]
fn fade_starts_at_zero() {
    let fade = Fade::new(0.0);
    assert_eq!(fade.value, 0.0);
}
