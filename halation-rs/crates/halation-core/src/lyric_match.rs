use crate::lyrics::{LyricSheet, Timing};
use crate::lyrics_reader::LyricsReader;
use crate::names::{clean_album, extra_title, plain};
use regex::Regex;
use std::collections::HashSet;
use std::sync::OnceLock;

#[derive(Clone, Debug, PartialEq)]
pub struct LyricSong {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub length: f64,
}

#[derive(Clone, Debug, serde::Deserialize)]
pub struct LyricRecord {
    pub id: i32,
    #[serde(rename = "trackName")]
    pub track_name: Option<String>,
    #[serde(rename = "artistName")]
    pub artist_name: Option<String>,
    #[serde(rename = "albumName")]
    pub album_name: Option<String>,
    pub duration: Option<f64>,
    pub instrumental: Option<bool>,
    #[serde(rename = "hasWordSync")]
    pub has_word_sync: Option<bool>,
    #[serde(rename = "syncedLyrics")]
    pub synced_lyrics: Option<String>,
    pub lyricsfile: Option<String>,
}

#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Choice {
    pub record: i32,
    pub timing: Timing,
    #[serde(rename = "isLRC")]
    pub is_lrc: bool,
    pub text: String,
}

pub struct LyricMatch;

impl LyricMatch {
    pub fn rank(found: &[LyricRecord], exact: Option<i32>, song: &LyricSong) -> Vec<Choice> {
        struct Entry {
            choice: Choice,
            off: f64,
            is_exact: bool,
            same_album: bool,
            key: Vec<i32>,
            copies: i32,
        }
        let mut entries = Vec::new();
        let mut seen = HashSet::new();
        let album = plain(&clean_album(&song.album));
        for record in found {
            if !seen.insert(record.id) || record.instrumental == Some(true) || !Self::fits(record, song)
            {
                continue;
            }
            let Some(duration) = record.duration else {
                continue;
            };
            let mut lines = record
                .lyricsfile
                .as_deref()
                .map(LyricsReader::lyricsfile)
                .unwrap_or_default();
            let mut is_lrc = false;
            if lines.is_empty() {
                if let Some(lrc) = &record.synced_lyrics {
                    lines = LyricsReader::lrc(lrc);
                    is_lrc = true;
                }
            }
            let Some(sheet) = LyricSheet::from_lines(&lines, song.length) else {
                continue;
            };
            let text = if is_lrc {
                record.synced_lyrics.clone().unwrap_or_default()
            } else {
                record.lyricsfile.clone().unwrap_or_default()
            };
            let choice = Choice {
                record: record.id,
                timing: sheet.timing,
                is_lrc,
                text,
            };
            let mut key = vec![if sheet.timing == Timing::Words { 1 } else { 0 }];
            for phrase in &sheet.phrases {
                for word in &phrase.words {
                    key.push((word.start * 10.0).round() as i32);
                }
            }
            entries.push(Entry {
                choice,
                off: (duration - song.length).abs(),
                is_exact: Some(record.id) == exact,
                same_album: !album.is_empty()
                    && plain(&clean_album(record.album_name.as_deref().unwrap_or(""))) == album,
                key,
                copies: 1,
            });
        }
        for i in 0..entries.len() {
            entries[i].copies = entries.iter().filter(|e| e.key == entries[i].key).count() as i32;
        }
        entries.sort_by(|a, b| {
            rank_order(a.off, a.choice.timing, a.is_exact, a.copies, a.same_album, a.choice.record)
                .partial_cmp(&rank_order(
                    b.off,
                    b.choice.timing,
                    b.is_exact,
                    b.copies,
                    b.same_album,
                    b.choice.record,
                ))
                .unwrap()
        });
        let mut kept = HashSet::new();
        entries
            .into_iter()
            .filter(|e| kept.insert(e.key.clone()))
            .take(5)
            .map(|e| e.choice)
            .collect()
    }

    pub fn fits(record: &LyricRecord, song: &LyricSong) -> bool {
        let Some(title) = &record.track_name else {
            return false;
        };
        let Some(duration) = record.duration else {
            return false;
        };
        if song.length > 0.0 && (duration - song.length).abs() > 2.0 {
            return false;
        }
        Self::same_title(title, &song.title)
            && Self::same_artist(record.artist_name.as_deref().unwrap_or(""), &song.artist)
            && Self::versions(title, record.album_name.as_deref().unwrap_or(""))
                == Self::versions(&song.title, &song.album)
    }

    pub fn clean(title: &str) -> String {
        let mut out = title.to_string();
        for caps in brackets().captures_iter(title) {
            if is_extra(&caps[1]) {
                out = out.replacen(&caps[0], "", 1);
            }
        }
        if let Some(caps) = dash_end().captures(&out) {
            if is_extra(&caps[1]) {
                out = out[..caps.get(0).unwrap().start()].to_string();
            }
        }
        if let Some(found) = feat_end().find(&out) {
            out = out[..found.start()].to_string();
        }
        let trimmed = out.trim();
        if trimmed.is_empty() {
            title.to_string()
        } else {
            trimmed.to_string()
        }
    }

    pub fn same_title(a: &str, b: &str) -> bool {
        if plain(&Self::clean(a)) == plain(&Self::clean(b)) {
            return true;
        }
        let x = plain(&parts(a).0);
        let y = plain(&parts(b).0);
        !x.is_empty() && x == y
    }

    pub fn versions(title: &str, album: &str) -> HashSet<String> {
        let asides = parts(title).1;
        let mut found: HashSet<String> = kinds()
            .iter()
            .filter(|(_, re)| asides.iter().any(|aside| re.is_match(aside)))
            .map(|(name, _)| (*name).to_string())
            .collect();
        if live_album().is_match(album) {
            found.insert("live".into());
        }
        found
    }

    pub fn same_artist(record: &str, artist: &str) -> bool {
        fn strip_the(s: &str) -> String {
            plain(&the_prefix().replace(s, ""))
        }
        let one = strip_the(artist);
        let all = strip_the(record);
        if one.is_empty() || all.is_empty() {
            return false;
        }
        if one == all {
            return true;
        }
        let names: Vec<String> = artist_gap()
            .split(record)
            .map(strip_the)
            .filter(|s| !s.is_empty())
            .collect();
        let mine: Vec<String> = artist_gap()
            .split(artist)
            .map(strip_the)
            .filter(|s| !s.is_empty())
            .collect();
        names.iter().any(|n| n == &one)
            || mine.iter().any(|n| n == &all)
            || (mine.len() > 1 && (all.starts_with(&one) || names.first() == mine.first()))
    }
}

fn rank_order(
    off: f64,
    timing: Timing,
    is_exact: bool,
    copies: i32,
    same_album: bool,
    record: i32,
) -> [f64; 6] {
    let near = off <= 1.05;
    let is_words = timing == Timing::Words;
    [
        if is_words {
            if near {
                0.0
            } else {
                2.0
            }
        } else if near {
            1.0
        } else {
            3.0
        },
        if off <= 0.75 {
            0.0
        } else if off <= 1.05 {
            1.0
        } else {
            2.0
        },
        if is_words || is_exact { 0.0 } else { 1.0 },
        -(copies as f64),
        if same_album { 0.0 } else { 1.0 },
        record as f64,
    ]
}

fn parts(title: &str) -> (String, Vec<String>) {
    let mut main = title.to_string();
    let mut asides = Vec::new();
    for caps in brackets().captures_iter(title) {
        asides.push(caps[1].to_string());
    }
    main = brackets_all().replace_all(&main, "").into_owned();
    if let Some(caps) = dash_end().captures(&main) {
        asides.push(caps[1].to_string());
        main = main[..caps.get(0).unwrap().start()].to_string();
    }
    if let Some(found) = feat_end().find(&main) {
        main = main[..found.start()].to_string();
    }
    (main.trim().to_string(), asides)
}

fn is_extra(text: &str) -> bool {
    extra_title().is_match(text) || kinds().iter().any(|(_, re)| re.is_match(text))
}

fn kinds() -> &'static [(&'static str, Regex)] {
    static KINDS: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
    KINDS.get_or_init(|| {
        [
            ("live", r"(?i)\blive\b|unplugged|\bsessions?\b|\bconcert\b"),
            ("remix", r"(?i)remix|\brework|\bvip mix\b|\bflip\b|\bbootleg\b"),
            ("acoustic", r"(?i)acoustic|stripped|piano version"),
            ("instrumental", r"(?i)instrumental"),
            ("karaoke", r"(?i)karaoke|backing track"),
            ("demo", r"(?i)\bdemo\b"),
            ("fast", r"(?i)sped[ -]?up|speed up|nightcore"),
            ("slow", r"(?i)slowed"),
            ("voice", r"(?i)a ?cappella"),
            ("cover", r"(?i)\bcover\b|tribute|originally performed"),
        ]
        .into_iter()
        .map(|(name, pat)| (name, Regex::new(pat).unwrap()))
        .collect()
    })
}

fn brackets() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\s*[\(\[（【]([^\)\]）】]*)[\)\]）】]").unwrap())
}
fn brackets_all() -> &'static Regex {
    brackets()
}
fn dash_end() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\s+[-–—]\s+(.*)$").unwrap())
}
fn feat_end() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)\s(feat\.?|ft\.?|featuring)\s.*$").unwrap())
}
fn live_album() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\blive (at|in|from|on)\b|[\(\[]live\b|\blive[\)\]]|unplugged|- live\b").unwrap()
    })
}
fn the_prefix() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)^\s*the\s+").unwrap())
}
fn artist_gap() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)\s*[,;&\/+×、・]\s*|\s+(?:feat\.?|ft\.?|featuring|x|with|and|vs\.?)\s+").unwrap()
    })
}
