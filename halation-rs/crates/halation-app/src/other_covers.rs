use crate::cover_store::{cache_name, decode_pixels};
use crate::http;
use halation_core::{clean_album, plain, Pixels};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct AlbumKey {
    pub artist: String,
    pub title: String,
}

impl AlbumKey {
    pub fn key(&self) -> String {
        format!("{}|{}", plain(&self.artist), plain(&self.title))
    }
}

pub struct OtherCovers {
    folder: PathBuf,
    fetch: Box<dyn Fn(&str) -> Result<Vec<u8>, String> + Send>,
    gap: Duration,
    last: Option<Instant>,
}

#[derive(Serialize, Deserialize)]
struct Saved {
    version: i32,
    date: f64,
    covers: Vec<String>,
}

impl OtherCovers {
    pub fn new(folder: PathBuf) -> Self {
        Self::with_fetch(folder, Box::new(|url| http::download(url)))
    }

    pub fn with_fetch(
        folder: PathBuf,
        fetch: Box<dyn Fn(&str) -> Result<Vec<u8>, String> + Send>,
    ) -> Self {
        Self {
            folder,
            fetch,
            gap: Duration::from_millis(1100),
            last: None,
        }
    }

    /// Up to three covers that look clearly different from Spotify's.
    pub fn find(&mut self, album: &AlbumKey, spotify: &Pixels, ratio: f64) -> Vec<String> {
        if album.artist.is_empty() || album.title.is_empty() {
            return Vec::new();
        }
        let file = self.folder.join(format!("{}.json", cache_name(&album.key())));
        if let Ok(bytes) = fs::read(&file) {
            if let Ok(saved) = serde_json::from_slice::<Saved>(&bytes) {
                if saved.version == 1 && (!saved.covers.is_empty() || now() - saved.date <= 30.0 * 86400.0)
                {
                    return saved.covers;
                }
            }
        }
        match self.search(album, spotify, ratio) {
            Ok(found) => {
                let _ = fs::create_dir_all(&self.folder);
                let saved = Saved {
                    version: 1,
                    date: now(),
                    covers: found.clone(),
                };
                if let Ok(bytes) = serde_json::to_vec(&saved) {
                    let _ = fs::write(file, bytes);
                }
                found
            }
            Err(_) => Vec::new(),
        }
    }

    fn search(&mut self, album: &AlbumKey, spotify: &Pixels, ratio: f64) -> Result<Vec<String>, String> {
        let title = clean_album(&album.title);
        let quoted = |text: &str| format!("\"{}\"", text.replace('\\', "").replace('"', ""));
        let query = format!(
            "releasegroup:{} AND artist:{}",
            quoted(&title),
            quoted(&album.artist)
        );
        let groups: Groups = serde_json::from_slice(&self.ask(
            "release-group/",
            &[("query", query), ("limit", "8".into())],
        )?)
        .map_err(|error| error.to_string())?;
        let wanted = plain(&title);
        let artist = plain(&album.artist);
        let Some(group) = groups.groups.into_iter().find(|group| {
            let names: Vec<String> = group
                .credit
                .clone()
                .unwrap_or_default()
                .into_iter()
                .map(|credit| plain(&credit.name))
                .collect();
            plain(&clean_album(&group.title)) == wanted
                && (names.join("") == artist
                    || names
                        .iter()
                        .any(|name| !name.is_empty() && (name == &artist || artist.starts_with(name))))
        }) else {
            return Ok(Vec::new());
        };
        let releases: Releases = serde_json::from_slice(&self.ask(
            "release",
            &[
                ("release-group", group.id),
                ("inc", "media".into()),
                ("limit", "100".into()),
            ],
        )?)
        .map_err(|error| error.to_string())?;
        let with_art: Vec<Release> = releases
            .releases
            .into_iter()
            .filter(|release| {
                release.art.as_ref().map(|art| art.front).unwrap_or(false)
                    && release.status.as_deref().unwrap_or("Official") == "Official"
            })
            .collect();
        let mut seen = std::collections::HashSet::new();
        let mut first = Vec::new();
        let mut rest = Vec::new();
        for release in with_art {
            let key = format!(
                "{}|{}",
                release.country.clone().unwrap_or_default(),
                release
                    .media
                    .as_ref()
                    .and_then(|media| media.first())
                    .and_then(|medium| medium.format.clone())
                    .unwrap_or_default()
            );
            if seen.insert(key) {
                first.push(release);
            } else {
                rest.push(release);
            }
        }
        let Some(spotify_shape) = Shape::from_pixels(spotify, ratio) else {
            return Ok(Vec::new());
        };
        let mut kept = vec![spotify_shape];
        let mut covers = Vec::new();
        for release in first.into_iter().chain(rest).take(12) {
            if covers.len() >= 3 {
                break;
            }
            let small = format!("https://coverartarchive.org/release/{}/front-250", release.id);
            let Ok(data) = (self.fetch)(&small) else {
                continue;
            };
            let Some((width, height, pixels)) = decode_pixels(&data, 24) else {
                continue;
            };
            let Some(shape) = Shape::from_pixels(&pixels, width as f64 / height as f64) else {
                continue;
            };
            if !shape.is_clean_square() || kept.iter().any(|have| shape.is_like(have)) {
                continue;
            }
            kept.push(shape);
            covers.push(format!(
                "https://coverartarchive.org/release/{}/front-1200",
                release.id
            ));
        }
        Ok(covers)
    }

    fn ask(&mut self, path: &str, parts: &[(&str, String)]) -> Result<Vec<u8>, String> {
        let mut query: Vec<String> = parts
            .iter()
            .map(|(key, value)| format!("{}={}", key, encode(value)))
            .collect();
        query.push("fmt=json".into());
        query.sort();
        let url = format!("https://musicbrainz.org/ws/2/{path}?{}", query.join("&"));
        for attempt in 0.. {
            if let Some(last) = self.last {
                if last.elapsed() < self.gap {
                    thread::sleep(self.gap - last.elapsed());
                }
            }
            self.last = Some(Instant::now());
            match (self.fetch)(&url) {
                Ok(data) => return Ok(data),
                Err(error) => {
                    if attempt == 3 {
                        return Err(error);
                    }
                    thread::sleep(self.gap * (2 << attempt));
                }
            }
        }
        Err("no answer".into())
    }
}

/// A tiny copy of a cover, for telling whether two of them are really the same picture.
#[derive(Clone, Debug)]
pub struct Shape {
    light: Vec<f32>,
    edges: Vec<f32>,
    ratio: f64,
    dark: Vec<f32>,
}

impl Shape {
    const SIDE: usize = 24;

    pub fn from_pixels(pixels: &Pixels, ratio: f64) -> Option<Self> {
        if pixels.side != Self::SIDE {
            return None;
        }
        let n = Self::SIDE;
        let raw: Vec<f32> = (0..n * n)
            .map(|i| 0.3 * pixels.red[i] + 0.59 * pixels.green[i] + 0.11 * pixels.blue[i])
            .collect();
        let mean = raw.iter().sum::<f32>() / raw.len() as f32;
        let spread = (raw.iter().map(|v| (v - mean) * (v - mean)).sum::<f32>() / raw.len() as f32)
            .sqrt()
            .max(0.03);
        let light = raw.iter().map(|v| (v - mean) / spread).collect();
        let edges = (0..n * n)
            .map(|i| {
                if i % n == n - 1 || i / n == n - 1 {
                    0.0
                } else {
                    (raw[i + 1] - raw[i]).abs() + (raw[i + n] - raw[i]).abs()
                }
            })
            .collect();
        let mut dark: Vec<f32> = [0, 1, n - 2, n - 1]
            .iter()
            .map(|&x| {
                let column: Vec<f32> = (0..n).map(|y| raw[y * n + x]).collect();
                let m = column.iter().sum::<f32>() / n as f32;
                (column.iter().map(|v| (v - m) * (v - m)).sum::<f32>() / n as f32).sqrt()
            })
            .collect();
        dark.extend([0, 2, n - 3, n - 1].iter().map(|&x| {
            (0..n).map(|y| raw[y * n + x]).sum::<f32>() / n as f32
        }));
        Some(Self {
            light,
            edges,
            ratio,
            dark,
        })
    }

    pub fn is_clean_square(&self) -> bool {
        if (self.ratio - 1.0).abs() >= 0.04 {
            return false;
        }
        let left = self.dark[0] < 0.02 && (self.dark[4] - self.dark[5]).abs() > 0.12;
        let right = self.dark[3] < 0.02 && (self.dark[7] - self.dark[6]).abs() > 0.12;
        left == right
    }

    pub fn is_like(&self, other: &Shape) -> bool {
        let n = Self::SIDE as i32;
        let match_shift = |a: &[f32], b: &[f32], dx: i32, dy: i32| {
            let mut ab = 0.0;
            let mut aa = 0.0;
            let mut bb = 0.0;
            for y in 0.max(dy)..n.min(n + dy) {
                for x in 0.max(dx)..n.min(n + dx) {
                    let p = a[(y * n + x) as usize];
                    let q = b[((y - dy) * n + x - dx) as usize];
                    ab += p * q;
                    aa += p * p;
                    bb += q * q;
                }
            }
            ab / (aa * bb).sqrt().max(0.0001)
        };
        let mut best = -1.0;
        for dy in -1..=1 {
            for dx in -1..=1 {
                best = f32::max(
                    best,
                    match_shift(&self.light, &other.light, dx, dy) * 0.6
                        + match_shift(&self.edges, &other.edges, dx, dy) * 0.4,
                );
            }
        }
        best > 0.74
    }
}

#[derive(Deserialize)]
struct Groups {
    #[serde(rename = "release-groups")]
    groups: Vec<Group>,
}
#[derive(Deserialize)]
struct Group {
    id: String,
    title: String,
    #[serde(rename = "artist-credit")]
    credit: Option<Vec<Credit>>,
}
#[derive(Clone, Deserialize)]
struct Credit {
    name: String,
}
#[derive(Deserialize)]
struct Releases {
    releases: Vec<Release>,
}
#[derive(Deserialize)]
struct Release {
    id: String,
    status: Option<String>,
    country: Option<String>,
    media: Option<Vec<Medium>>,
    #[serde(rename = "cover-art-archive")]
    art: Option<Art>,
}
#[derive(Deserialize)]
struct Medium {
    format: Option<String>,
}
#[derive(Deserialize)]
struct Art {
    front: bool,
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
