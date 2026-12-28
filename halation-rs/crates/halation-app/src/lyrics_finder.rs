use crate::cache::{tidy_files, LYRIC_LIMIT};
use crate::http;
use halation_core::{Choice, LyricMatch, LyricRecord, LyricSong};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[derive(Clone, Debug, Default)]
pub struct FoundLyrics {
    pub choices: Vec<Choice>,
    pub is_instrumental: bool,
}

#[derive(Debug)]
pub enum LyricFailure {
    BadAnswer(u16),
    TooBusy,
    Network(String),
}

type Fetch = Box<dyn Fn(&str) -> Result<http::HttpAnswer, String> + Send>;

/// Finds a song's words in LRCLIB and saves the answer, including "none".
pub struct LyricsFinder {
    folder: PathBuf,
    limit: u64,
    gap: Duration,
    fetch: Fetch,
    last: Option<Instant>,
    quiet_until: Option<Instant>,
}

#[derive(Serialize, Deserialize)]
struct Saved {
    version: i32,
    date: f64,
    choices: Vec<Choice>,
    is_instrumental: bool,
}

#[derive(Deserialize)]
struct MaybeRecord {
    #[serde(flatten)]
    record: Option<LyricRecord>,
}

impl LyricsFinder {
    pub fn new(folder: PathBuf) -> Self {
        Self::with_fetch(folder, Box::new(http::get))
    }

    pub fn with_fetch(folder: PathBuf, fetch: Fetch) -> Self {
        Self {
            folder,
            limit: LYRIC_LIMIT,
            gap: Duration::from_millis(300),
            fetch,
            last: None,
            quiet_until: None,
        }
    }

    pub fn saved(&self, song: &LyricSong) -> Option<FoundLyrics> {
        let file = self.file(song);
        let saved: Saved = serde_json::from_slice(&fs::read(&file).ok()?).ok()?;
        if saved.version != 1 {
            return None;
        }
        let age = now() - saved.date;
        if saved.choices.is_empty() && age > 7.0 * 86400.0 {
            return None;
        }
        let _ = filetime_touch(&file);
        Some(FoundLyrics {
            choices: saved.choices,
            is_instrumental: saved.is_instrumental,
        })
    }

    pub fn find(&mut self, song: &LyricSong) -> Result<FoundLyrics, LyricFailure> {
        let clean = LyricMatch::clean(&song.title);
        let mut records = Vec::new();
        let mut exact = None;
        let mut parts = vec![
            ("track_name", song.title.clone()),
            ("artist_name", song.artist.clone()),
        ];
        if !song.album.is_empty() {
            parts.push(("album_name", song.album.clone()));
        }
        if song.length >= 1.0 && song.length <= 3600.0 {
            parts.push(("duration", format!("{:.3}", song.length)));
        }
        if let Some(data) = self.ask("get", &parts)? {
            if let Ok(record) = serde_json::from_slice::<LyricRecord>(&data) {
                exact = Some(record.id);
                records.push(record);
            }
        }
        records.extend(self.search(&clean, &song.artist)?);
        let mut choices = LyricMatch::rank(&records, exact, song);
        if choices.is_empty() && clean != song.title {
            records.extend(self.search(&song.title, &song.artist)?);
            choices = LyricMatch::rank(&records, exact, song);
        }
        let found = FoundLyrics {
            is_instrumental: choices.is_empty()
                && records
                    .iter()
                    .any(|record| record.instrumental == Some(true) && LyricMatch::fits(record, song)),
            choices,
        };
        let _ = fs::create_dir_all(&self.folder);
        let saved = Saved {
            version: 1,
            date: now(),
            choices: found.choices.clone(),
            is_instrumental: found.is_instrumental,
        };
        if let Ok(bytes) = serde_json::to_vec(&saved) {
            let _ = fs::write(self.file(song), bytes);
        }
        tidy_files(&self.folder, self.limit, "json");
        Ok(found)
    }

    fn search(&mut self, title: &str, artist: &str) -> Result<Vec<LyricRecord>, LyricFailure> {
        let Some(data) = self.ask(
            "search",
            &[
                ("track_name", title.to_string()),
                ("artist_name", artist.to_string()),
            ],
        )?
        else {
            return Ok(Vec::new());
        };
        let rows: Vec<MaybeRecord> = serde_json::from_slice(&data).unwrap_or_default();
        Ok(rows.into_iter().filter_map(|row| row.record).collect())
    }

    fn ask(&mut self, path: &str, parts: &[(&str, String)]) -> Result<Option<Vec<u8>>, LyricFailure> {
        let mut query = parts
            .iter()
            .map(|(key, value)| format!("{}={}", key, encode(value)))
            .collect::<Vec<_>>()
            .join("&")
            .replace('+', "%2B");
        if query.is_empty() {
            query = String::new();
        }
        let url = format!("https://lrclib.net/api/{path}?{query}");
        for attempt in 0.. {
            if let Some(until) = self.quiet_until {
                if Instant::now() < until {
                    if until.duration_since(Instant::now()) > Duration::from_secs(30) {
                        return Err(LyricFailure::TooBusy);
                    }
                    thread::sleep(until.saturating_duration_since(Instant::now()));
                }
            }
            if let Some(last) = self.last {
                if last.elapsed() < self.gap {
                    thread::sleep(self.gap - last.elapsed());
                }
            }
            self.last = Some(Instant::now());
            let answer = (self.fetch)(&url).map_err(LyricFailure::Network)?;
            match answer.code {
                200 => return Ok(Some(answer.data)),
                404 => return Ok(None),
                429 | 503 => {
                    let wait = answer.retry_after.unwrap_or(2.0) * 1.1;
                    self.quiet_until = Some(Instant::now() + Duration::from_secs_f64(wait));
                    if attempt == 2 {
                        return Err(LyricFailure::TooBusy);
                    }
                }
                code => return Err(LyricFailure::BadAnswer(code)),
            }
        }
        Ok(None)
    }

    fn file(&self, song: &LyricSong) -> PathBuf {
        self.folder
            .join(format!("{}.json", crate::cover_store::cache_name(&song.id)))
    }
}

fn encode(value: &str) -> String {
    let mut out = String::new();
    for byte in value.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(byte as char)
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}

fn now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn filetime_touch(path: &std::path::Path) -> std::io::Result<()> {
    let data = fs::read(path)?;
    fs::write(path, data)
}
