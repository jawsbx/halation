use halation_core::{
    LineLook, LyricMatch, LyricRecord, LyricSheet, LyricSong, LyricStyle, LyricWord, LyricsReader,
    Phrase, PhraseCutter, PhraseSize, Timing, WordLook, WordMotion, WordTimer,
};

fn file(lines: &str) -> String {
    file_head(lines, "version: '1.0'\nmetadata:\n  title: Kiln\n")
}
fn file_head(lines: &str, head: &str) -> String {
    format!("{head}lines:\n{lines}")
}
fn word(text: &str, start: f64, end: f64, joins: bool, guess: bool) -> LyricWord {
    LyricWord {
        text: text.into(),
        start,
        end,
        is_estimated: guess,
        end_is_known: !guess,
        joins_next: joins,
    }
}
fn evenly(text: &str, from: f64, each: f64) -> Vec<LyricWord> {
    text.split(' ')
        .enumerate()
        .map(|(i, part)| word(part, from + i as f64 * each, from + (i + 1) as f64 * each, false, false))
        .collect()
}
fn said(p: &Phrase) -> String {
    p.words
        .iter()
        .map(|w| format!("{}{}", w.text, if w.joins_next { "" } else { " " }))
        .collect::<String>()
        .trim()
        .to_string()
}

#[test]
fn word_times() {
    let lines = LyricsReader::lyricsfile(&file(
        "- text: 'Leave the door, it''s open'
  start_ms: 1200
  end_ms: 3900
  words:
  - text: 'Leave '
    start_ms: 1200
  - text: 'the '
    start_ms: 1500
    end_ms: 1600
  - text: \"door, \"
    start_ms: 1700
  - text: 'it''s '
    start_ms: 2500
  - text: open
    start_ms: 2900
- text: On
  start_ms: 4000
plain: |
  lines:
  - text: not this
    start_ms: 1
",
    ));
    assert_eq!(lines.len(), 2);
    assert_eq!(lines[0].text, "Leave the door, it's open");
    assert_eq!(lines[0].start, 1.2);
    assert_eq!(lines[0].end, Some(3.9));
    assert_eq!(
        lines[0].parts.iter().map(|p| p.text.as_str()).collect::<Vec<_>>(),
        ["Leave ", "the ", "door, ", "it's ", "open"]
    );
    assert_eq!(lines[0].parts[1].end, Some(1.6));
    assert!(lines[0].parts[2].end.is_none());
    assert_eq!(lines[1].text, "On");
    assert!(lines[1].end.is_none());
}

#[test]
fn other_ways_of_writing_it() {
    let lines = LyricsReader::lyricsfile(&file_head(
        "  - start_ms: 1000
    text: \"Caf\\u00e9 \\\"lights\\\" \\ud83c\\udf19 \\x41\"
  - text: 'a line that runs
      over two rows'
    start_ms: 2000
    words: []
  - text: |-
      a block
    start_ms: 3000   # a note
  - start_ms: 4000
    text: ''
",
        "# made by hand\r\nversion: \"1.0\"\r\n",
    ));
    assert_eq!(
        lines.iter().map(|l| l.text.as_str()).collect::<Vec<_>>(),
        ["Café \"lights\" 🌙 A", "a line that runs over two rows", "a block", ""]
    );
    assert_eq!(lines.iter().map(|l| l.start).collect::<Vec<_>>(), [1.0, 2.0, 3.0, 4.0]);
}

#[test]
fn broken_files_give_nothing() {
    for text in [
        "",
        "lines:",
        "lines: []",
        "]]]",
        "version: '2.0'\nlines:\n- text: a\n  start_ms: 1\n",
        &file("- text: no time\n"),
        &file("- text: 'never closed\n  start_ms: 5\n"),
        &file("- text: bad\n  start_ms: -5\n"),
        &"- ".repeat(5000),
        "lines:\n- text: \"\\ud83c\\u\n  start_ms: 1",
    ] {
        assert!(
            LyricsReader::lyricsfile(text).iter().all(|l| l.text.is_empty()),
            "{text}"
        );
    }
    let lines = LyricsReader::lyricsfile(&file(
        "- text: a b\n  start_ms: 10\n  words:\n  - text: 'a '\n    start_ms: 10\n  - text: b\n    start_ms: x\n",
    ));
    assert_eq!(lines.len(), 1);
    assert!(lines[0].parts.is_empty());
}

#[test]
fn lrc() {
    let lines = LyricsReader::lrc("[ti:Kiln]\r\n[00:10.50]Leave the door\n[00:05]first\n[01:02.345][00:20.1] again\n\n[00:12.00]\nno time\n[offset:+500]");
    assert_eq!(
        lines.iter().map(|l| l.text.as_str()).collect::<Vec<_>>(),
        ["first", "Leave the door", "", "again", "again"]
    );
    for (a, b) in lines.iter().map(|l| l.start).zip([4.5, 10.0, 11.5, 19.6, 61.845]) {
        assert!((a - b).abs() < 0.001, "{a} vs {b}");
    }
    let words = LyricsReader::lrc("[00:01.00] <00:01.00> Leave <00:01.40> the <00:01.70> door <00:02.50>");
    assert_eq!(
        words[0].parts.iter().map(|p| p.start).collect::<Vec<_>>(),
        [1.0, 1.4, 1.7]
    );
    assert_eq!(words[0].parts.last().unwrap().end, Some(2.5));
    assert_eq!(words[0].text, "Leave  the  door");
}

#[test]
fn estimates_fill_the_line() {
    let (timing, lines) = WordTimer::words(
        &[
            halation_core::TimedLine::new("Remember a harbour", 10.0),
            halation_core::TimedLine::new("", 12.0),
            halation_core::TimedLine::new("later", 30.0),
        ],
        200.0,
    );
    assert_eq!(timing, Timing::Lines);
    let w = &lines[0];
    assert_eq!(w.iter().map(|x| x.text.as_str()).collect::<Vec<_>>(), ["Remember", "a", "harbour"]);
    assert_eq!(w[0].start, 10.0);
    assert!((w[2].end - 12.0).abs() < 0.001);
    assert!(w.iter().all(|x| x.is_estimated && !x.end_is_known));
    assert!(w[0].end - w[0].start > w[2].end - w[2].start);
    assert!(w[2].end - w[2].start > w[1].end - w[1].start);
    assert!((lines[1][0].end - (30.0 + 2.0 * 0.45)).abs() < 0.001);
}

#[test]
fn shortest_word_and_crowded_lines() {
    let long = WordTimer::share(
        &[("extraordinarily".into(), false), ("a".into(), false)],
        0.0,
        0.7,
    );
    assert!((long[1].end - long[1].start - 0.12).abs() < 0.0001);
    assert!((long[1].end - 0.7).abs() < 0.0001);
    let crowded = WordTimer::share(
        &[
            ("one".into(), false),
            ("two".into(), false),
            ("three".into(), false),
        ],
        5.0,
        5.1,
    );
    let max = crowded.iter().map(|w| w.end - w.start).fold(0.0, f64::max);
    assert!((max - 0.1 / 3.0).abs() < 0.0001);
}

#[test]
fn joined_parts_and_ends() {
    let line = halation_core::TimedLine {
        text: "la-la low".into(),
        start: 1.0,
        end: Some(5.0),
        parts: vec![
            halation_core::TimedPart { text: "la".into(), start: 1.0, end: None },
            halation_core::TimedPart { text: "-la ".into(), start: 1.5, end: None },
            halation_core::TimedPart { text: "low".into(), start: 2.0, end: None },
        ],
    };
    let (timing, lines) = WordTimer::words(
        &[
            line.clone(),
            halation_core::TimedLine {
                text: "next".into(),
                start: 5.01,
                end: None,
                parts: vec![halation_core::TimedPart { text: "next".into(), start: 5.01, end: None }],
            },
        ],
        60.0,
    );
    assert_eq!(timing, Timing::Words);
    assert_eq!(lines[0].iter().map(|w| w.joins_next).collect::<Vec<_>>(), [true, false, false]);
    assert!(!lines[0][1].end_is_known);
    assert!(!lines[0][2].end_is_known);
    assert!((lines[0][2].end - 2.45).abs() < 0.001);
    let mut held = line;
    held.end = Some(4.0);
    assert!(WordTimer::words(&[held, halation_core::TimedLine::new("next", 5.01)], 60.0).1[0][2].end_is_known);
}

#[test]
fn bunched_word_times_are_ignored() {
    let bunched = halation_core::TimedLine {
        text: "all at once here".into(),
        start: 1.0,
        end: Some(3.0),
        parts: ["all ", "at ", "once ", "here"]
            .iter()
            .enumerate()
            .map(|(i, text)| halation_core::TimedPart {
                text: (*text).into(),
                start: 1.0 + i as f64 * 0.01,
                end: None,
            })
            .collect(),
    };
    let (timing, lines) = WordTimer::words(&[bunched], 60.0);
    assert_eq!(timing, Timing::Lines);
    assert!(lines[0].iter().all(|w| w.is_estimated));
}

#[test]
fn other_alphabets_and_notes() {
    assert_eq!(
        WordTimer::pieces("静かな波が歌う")
            .iter()
            .map(|p| p.0.as_str())
            .collect::<String>(),
        "静かな波が歌う"
    );
    assert!(WordTimer::pieces("静かな波が歌う").len() > 2);
    assert_eq!(WordTimer::syllables("море"), 2.0);
    assert_eq!(WordTimer::syllables("사랑"), 2.0);
    assert_eq!(WordTimer::syllables("glide"), 1.0);
    assert_eq!(WordTimer::syllables("little"), 2.0);
    for text in ["♪", "[Chorus]", "...", "作曲：静かな波", "Written by: Odd Marrow"] {
        assert!(!WordTimer::is_sung(text), "{text}");
    }
    for text in ["(ooh)", "Written in the sand", "1, 2, 3", "أمواج"] {
        assert!(WordTimer::is_sung(text), "{text}");
    }
}

#[test]
fn cuts_at_the_pause() {
    let mut words = evenly("leave the door open for me", 0.0, 0.4);
    for i in 3..6 {
        words[i].start += 1.0;
        words[i].end += 1.0;
    }
    assert_eq!(
        PhraseCutter::cut(&words).iter().map(said).collect::<Vec<_>>(),
        ["leave the door", "open for me"]
    );
}

#[test]
fn never_loses_words_or_leaves_one_letter_alone() {
    for text in [
        "I want a little of the light you carry home with you",
        "a b c d e f g h i j k l m",
        "extraordinarily I incomprehensible a",
        "go",
    ] {
        for each in [0.12, 0.4, 1.3] {
            let words = evenly(text, 0.0, each);
            let cut = PhraseCutter::cut(&words);
            let flat: Vec<_> = cut.iter().flat_map(|p| p.words.clone()).collect();
            assert_eq!(flat, words);
            if text.len() > 2 {
                assert!(
                    !cut.iter().any(|p| p.words.len() == 1 && p.words[0].text.chars().count() == 1),
                    "{:?}",
                    cut.iter().map(said).collect::<Vec<_>>()
                );
            }
        }
    }
    assert!(PhraseCutter::cut(&evenly("I want a little of the light you carry home", 0.0, 0.4))
        .iter()
        .all(|p| said(p).chars().count() <= 17));
}

#[test]
fn never_inside_a_word_but_anywhere_in_japanese() {
    let la: Vec<_> = (0..9)
        .map(|i| word("la", i as f64, i as f64 + 1.0, i < 8, false))
        .collect();
    assert_eq!(PhraseCutter::cut(&la).len(), 1);
    let words = WordTimer::words(
        &[halation_core::TimedLine::new("静かな波が歌っている夜の海で待っている", 0.0)],
        60.0,
    )
    .1[0]
        .clone();
    let cut = PhraseCutter::cut(&words);
    assert!(cut.len() > 1);
    assert!(cut.iter().all(|p| PhraseCutter::width(&said(p)) <= 20.0));
}

#[test]
fn sizes() {
    let size = |w: Vec<LyricWord>| PhraseCutter::cut(&w)[0].size;
    assert_eq!(size(vec![word("glow", 0.0, 1.4, false, false)]), PhraseSize::Held);
    assert_eq!(size(vec![word("glow", 0.0, 0.8, false, false)]), PhraseSize::Short);
    assert_eq!(size(vec![word("glow", 0.0, 1.4, false, true)]), PhraseSize::Short);
    assert_eq!(size(evenly("so low", 0.0, 0.4)), PhraseSize::Short);
    assert_eq!(size(evenly("leave the door", 0.0, 0.4)), PhraseSize::Normal);
}

fn sheet() -> LyricSheet {
    LyricSheet::new(
        Timing::Words,
        vec![
            Phrase::new(evenly("leave the door", 10.0, 0.4)),
            Phrase::new(evenly("open", 11.3, 0.4)),
            Phrase::new(evenly("so low", 30.0, 0.4)),
        ],
    )
}

#[test]
fn the_right_word_at_each_moment() {
    let sheet = sheet();
    assert!(sheet.moment(0.0).is_none());
    assert!(sheet.moment(9.85).is_none());
    let early = sheet.moment(9.95).unwrap();
    assert_eq!(early.started, 0);
    assert!(!early.is_singing);
    assert_eq!(sheet.moment(10.001).unwrap().started, 1);
    assert_eq!(sheet.moment(10.399).unwrap().started, 1);
    assert_eq!(sheet.moment(10.401).unwrap().started, 2);
    let next = sheet.moment(11.4).unwrap();
    assert_eq!(said(&next.phrase), "open");
    assert_eq!(next.previous.as_ref().map(said).as_deref(), Some("leave the door"));
    assert!(sheet.moment(12.9).unwrap().previous.is_none());
    assert!(!sheet.moment(12.9).unwrap().is_singing);
    assert!(sheet.moment(20.0).is_none());
    assert!(sheet.moment(30.2).unwrap().previous.is_none());
    assert!(sheet.moment(60.0).is_none());
}

#[test]
fn gaps() {
    let sheet = sheet();
    let gaps = sheet.gaps(100.0);
    assert_eq!(gaps.len(), 3);
    assert_eq!(gaps[0], (0.0, 10.0));
    assert!((gaps[1].0 - 11.7).abs() < 0.001);
    assert_eq!(gaps[1].1, 30.0);
    assert_eq!(gaps[2].1, 100.0);
    assert_eq!(sheet.gaps(32.0).len(), 2);
}

#[test]
fn rise_and_pop_follow_the_design() {
    let word = LyricWord {
        text: "glow".into(),
        start: 10.0,
        end: 12.0,
        is_estimated: false,
        end_is_known: true,
        joins_next: false,
    };
    let rise = |t| WordMotion::look(&word, t, LyricStyle::Rise, false);
    assert_eq!(
        rise(9.919),
        WordLook {
            opacity: 0.0,
            blur: 10.0,
            lift: 26.0,
            scale: 1.0,
            bright: 1.0,
            sweep: None,
            glow: 0.0
        }
    );
    assert_eq!(rise(10.341).blur, 0.0);
    assert_eq!(rise(10.341).lift, 0.0);
    assert_eq!(rise(10.341).opacity, 1.0);
    assert!(rise(10.02).opacity > 0.5);
    let pop = |t| WordMotion::look(&word, t, LyricStyle::Pop, false);
    assert!((pop(9.95).scale - 0.8).abs() < 0.001);
    assert!((pop(10.106).scale - 1.04).abs() < 0.001);
    assert!((pop(10.21).scale - 1.0).abs() < 0.001);
    assert_eq!(pop(10.061).opacity, 1.0);
    let half = WordMotion::look(&word, 10.9, LyricStyle::Sweep, false).sweep.unwrap();
    assert!((half - 0.5).abs() < 0.001);
}

#[test]
fn sung_words_settle_and_held_notes_glow() {
    let word = LyricWord {
        text: "glow".into(),
        start: 10.0,
        end: 12.0,
        is_estimated: false,
        end_is_known: true,
        joins_next: false,
    };
    let look = |t| WordMotion::look(&word, t, LyricStyle::Rise, false);
    assert_eq!(look(11.9).bright, 1.0);
    assert!((look(12.46).bright - 0.7).abs() < 0.001);
    assert_eq!(look(10.0).glow, 0.0);
    assert_eq!(look(10.61).glow, 1.0);
    assert_eq!(look(12.0).glow, 1.0);
    assert_eq!(look(12.71).glow, 0.0);
    let mut other = word.clone();
    other.is_estimated = true;
    assert!(!WordMotion::is_held(&other));
    other = word.clone();
    other.end_is_known = false;
    assert!(!WordMotion::is_held(&other));
    other = word;
    other.end = 10.8;
    assert!(!WordMotion::is_held(&other));
}

fn motion_sheet() -> LyricSheet {
    LyricSheet::new(
        Timing::Words,
        vec![
            Phrase::new(evenly("leave the door", 8.0, 0.4)),
            Phrase::new(evenly("open", 9.4, 0.4)),
            Phrase::new(evenly("so low", 9.75, 0.12)),
            Phrase::new(evenly("and on", 10.0, 0.12)),
            Phrase::new(evenly("again", 10.25, 0.2)),
            Phrase::new(evenly("the way it glows", 14.0, 0.4)),
            Phrase::new(evenly("home", 30.0, 1.5)),
        ],
    )
}

#[test]
fn nothing_ever_jumps() {
    let sheet = motion_sheet();
    for style in LyricStyle::ALL {
        for calm in [false, true] {
            let mut last: std::collections::HashMap<usize, LineLook> = std::collections::HashMap::new();
            for step in 0..(32.0 / 0.002) as i32 {
                let t = step as f64 * 0.002;
                let lines: std::collections::HashMap<_, _> = sheet
                    .lines(t, style, calm)
                    .into_iter()
                    .map(|l| (l.id, l))
                    .collect();
                let seen = |l: &halation_core::LineLook| {
                    l.opacity * l.words.iter().map(|w| w.opacity).fold(0.0, f64::max)
                };
                for (id, line) in &lines {
                    if let Some(old) = last.get(id) {
                        assert!((line.opacity - old.opacity).abs() < 0.05, "{style:?} {t}");
                        if !calm || seen(line) > 0.05 {
                            assert!((line.up - old.up).abs() < 0.05, "{style:?} {t}");
                        }
                        for (a, b) in line.words.iter().zip(old.words.iter()) {
                            assert!((a.opacity * a.bright - b.opacity * b.bright).abs() < 0.08);
                            assert!((a.glow - b.glow).abs() < 0.02);
                        }
                    } else {
                        assert!(seen(line) < 0.08, "appeared, {style:?} {t}");
                    }
                }
                for (id, old) in &last {
                    if !lines.contains_key(id) {
                        assert!(seen(old) < 0.05, "vanished, {style:?} {t}");
                    }
                }
                assert!(lines.values().filter(|l| seen(l) > 0.05).count() <= 3);
                last = lines;
            }
        }
    }
}

#[test]
fn title_and_words_never_share_the_screen() {
    let sheet = motion_sheet();
    assert_eq!(sheet.title(0.0), 1.0);
    assert_eq!(sheet.title(9.0), 0.0);
    assert_eq!(sheet.title(13.0), 0.0);
    assert_eq!(sheet.title(20.0), 1.0);
    assert_eq!(sheet.title(40.0), 1.0);
    for step in 0..4000 {
        let t = step as f64 * 0.01;
        assert!(
            sheet.title(t) < 0.05
                || sheet
                    .lines(t, LyricStyle::Sweep, false)
                    .iter()
                    .all(|l| l.opacity < 0.3),
            "{t}"
        );
    }
    assert_eq!(LyricSheet::new(Timing::Words, vec![]).title(5.0), 1.0);
}

#[test]
fn reduce_motion_only_fades() {
    let sheet = motion_sheet();
    for style in LyricStyle::ALL {
        for step in 0..1600 {
            for line in sheet.lines(step as f64 * 0.02, style, true) {
                assert_eq!(line.blur, 0.0);
                assert_eq!(line.pushed, 0.0);
                assert!(line.words.iter().all(|w| w.blur == 0.0 && w.lift == 0.0 && w.scale == 1.0));
            }
        }
    }
}

fn song() -> LyricSong {
    LyricSong {
        id: "spotify:track:1".into(),
        title: "Kiln (feat. Paper Lanterns) - 2011 Remaster".into(),
        artist: "Odd Marrow".into(),
        album: "Soft Heat (Deluxe)".into(),
        length: 200.4,
    }
}

fn record(id: i32, title: &str, artist: &str, album: &str, length: Option<f64>, words: bool, at: i32, text: &str) -> LyricRecord {
    let mut lines = format!("- text: {text}\n  start_ms: {at}\n  end_ms: {}\n", at + 1500);
    if words {
        lines.push_str("  words:\n");
        for (i, part) in text.split(' ').enumerate() {
            lines.push_str(&format!("  - text: '{part} '\n    start_ms: {}\n", at + i as i32 * 400));
        }
    }
    LyricRecord {
        id,
        track_name: Some(title.into()),
        artist_name: Some(artist.into()),
        album_name: Some(album.into()),
        duration: length,
        instrumental: Some(false),
        has_word_sync: Some(words),
        synced_lyrics: None,
        lyricsfile: Some(file(&lines)),
    }
}

fn ids(records: &[LyricRecord], exact: Option<i32>) -> Vec<i32> {
    LyricMatch::rank(records, exact, &song())
        .into_iter()
        .map(|c| c.record)
        .collect()
}

#[test]
fn word_timing_wins_only_when_the_length_is_right() {
    assert_eq!(ids(&[record(1, "Kiln", "Odd Marrow", "", Some(200.0), false, 1000, "leave the door"), record(2, "Kiln", "Odd Marrow", "", Some(200.0), true, 1000, "leave the door")], Some(1)), [2, 1]);
    assert_eq!(ids(&[record(1, "Kiln", "Odd Marrow", "", Some(200.0), false, 1000, "leave the door"), record(2, "Kiln", "Odd Marrow", "", Some(202.0), true, 1300, "leave the door")], Some(1)), [1, 2]);
    assert_eq!(ids(&[record(1, "Kiln", "Odd Marrow", "", Some(201.2), true, 1300, "leave the door"), record(2, "Kiln", "Odd Marrow", "", Some(200.0), true, 1000, "leave the door")], None), [2, 1]);
    assert_eq!(ids(&[record(1, "Kiln", "Odd Marrow", "", Some(203.0), false, 1000, "leave the door"), record(2, "Kiln", "Odd Marrow", "", None, false, 1000, "leave the door")], None), Vec::<i32>::new());
}

#[test]
fn copies_count_as_votes_and_appear_once() {
    assert_eq!(
        ids(
            &[
                record(1, "Kiln", "Odd Marrow", "", Some(200.0), true, 1500, "leave the door"),
                record(2, "Kiln", "Odd Marrow", "", Some(200.0), true, 1000, "leave the door"),
                record(3, "Kiln", "Odd Marrow", "", Some(200.0), true, 1000, "leave the door"),
                record(3, "Kiln", "Odd Marrow", "", Some(200.0), true, 1000, "leave the door"),
            ],
            None
        ),
        [2, 1]
    );
}

#[test]
fn plain_words_are_not_enough() {
    let mut plain = record(1, "Kiln", "Odd Marrow", "", Some(200.0), false, 1000, "leave the door");
    plain.lyricsfile = Some("version: '1.0'\nplain: |\n  leave the door\n".into());
    assert!(ids(&[plain.clone()], Some(1)).is_empty());
    plain.synced_lyrics = Some("[00:01.00] leave the door".into());
    assert_eq!(LyricMatch::rank(&[plain], Some(1), &song()).first().map(|c| c.is_lrc), Some(true));
}

#[test]
fn other_versions_and_other_songs() {
    for title in ["Kiln (Live)", "Kiln - Live at the Pier", "Kiln (Night Ferry Remix)", "Kiln (Acoustic)", "Kiln (Sped Up)", "Kiln (Karaoke Version)", "Kilns", "Kiln Two"] {
        assert!(ids(&[record(1, title, "Odd Marrow", "", Some(200.0), false, 1000, "leave the door")], None).is_empty(), "{title}");
    }
    for title in ["KILN", "Kiln (Remastered)", "Kiln ft. Paper Lanterns", "Kiln [Explicit]", "kiln - Single Version"] {
        assert_eq!(ids(&[record(1, title, "Odd Marrow", "", Some(200.0), false, 1000, "leave the door")], None), [1], "{title}");
    }
    assert!(ids(&[record(1, "Kiln", "Odd Marrow", "Live at the Pier", Some(200.0), false, 1000, "leave the door")], None).is_empty());
    assert!(ids(&[record(1, "Kiln", "Night Ferry", "", Some(200.0), false, 1000, "leave the door")], None).is_empty());
    let mut live = song();
    live.title = "Kiln - Live".into();
    assert_eq!(
        LyricMatch::rank(
            &[
                record(1, "Kiln", "Odd Marrow", "", Some(200.0), false, 1000, "leave the door"),
                record(2, "Kiln (Live)", "Odd Marrow", "", Some(200.0), false, 1000, "leave the door"),
            ],
            None,
            &live
        )
        .into_iter()
        .map(|c| c.record)
        .collect::<Vec<_>>(),
        [2]
    );
    assert!(LyricMatch::versions("Live Forever", "").is_empty());
    assert!(LyricMatch::versions("Kiln", "Alive").is_empty());
    assert_eq!(LyricMatch::clean("(Sittin' by) The Kiln"), "(Sittin' by) The Kiln");
    assert_eq!(LyricMatch::clean("Kiln (feat. A) [Bonus]"), "Kiln");
}

#[test]
fn artists() {
    for (a, b) in [
        ("Odd Marrow, Night Ferry", "Odd Marrow"),
        ("The Lanterns", "Lanterns"),
        ("Oslo, The Baker", "Oslo, The Baker"),
        ("Oslo, The Baker feat. Odd Marrow", "Oslo, The Baker"),
        ("Night Ferry", "Night Ferry & Odd Marrow"),
        ("Søren", "Soren"),
    ] {
        assert!(LyricMatch::same_artist(a, b), "{a} / {b}");
    }
    for (a, b) in [("Nick Marrow", "Marrow"), ("Odd Marrowbone", "Odd Marrow"), ("", "Odd Marrow")] {
        assert!(!LyricMatch::same_artist(a, b), "{a} / {b}");
    }
}

#[test]
fn pretend_lyrics_are_readable() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Halation/Spotify/PretendLyrics.json");
    let all: std::collections::HashMap<String, Vec<String>> =
        serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    assert_eq!(all.len(), 3);
    for text in all.values().flatten() {
        assert!(LyricSheet::from_lines(&LyricsReader::lyricsfile(text), 14.0).is_some());
    }
}
