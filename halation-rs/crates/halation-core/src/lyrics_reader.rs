use regex::Regex;
use std::sync::OnceLock;

/// A line as written in the file, before any words are estimated.
#[derive(Clone, Debug, PartialEq)]
pub struct TimedLine {
    pub text: String,
    pub start: f64,
    pub end: Option<f64>,
    pub parts: Vec<TimedPart>,
}

impl Default for TimedLine {
    fn default() -> Self {
        Self {
            text: String::new(),
            start: 0.0,
            end: None,
            parts: Vec::new(),
        }
    }
}

impl TimedLine {
    pub fn new(text: impl Into<String>, start: f64) -> Self {
        Self {
            text: text.into(),
            start,
            end: None,
            parts: Vec::new(),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct TimedPart {
    pub text: String,
    pub start: f64,
    pub end: Option<f64>,
}

/// Reads the two formats LRCLIB uses. Anything it doesn't understand gives nothing, never a crash.
pub struct LyricsReader;

impl LyricsReader {
    pub const LARGEST: usize = 2_000_000;

    pub fn lyricsfile(text: &str) -> Vec<TimedLine> {
        if text.len() >= Self::LARGEST {
            return Vec::new();
        }
        let rows = split_lyricsfile_rows(text);
        let mut lines: Vec<TimedLine> = Vec::new();
        let mut has_start = false;
        let mut in_lines = false;
        let mut version: Option<String> = None;
        let mut line_dash = -1;
        let mut word_dash = -1;
        let mut i = 0;

        let finish = |lines: &mut Vec<TimedLine>, has_start: bool| {
            if !lines.is_empty() && !has_start {
                lines.pop();
            }
        };

        while i < rows.len() {
            let row = rows[i];
            i += 1;
            let mut indent = row.chars().take_while(|c| *c == ' ').count();
            let mut rest = &row[indent..];
            if rest.is_empty() || rest.starts_with('#') || rest == "---" {
                continue;
            }
            let is_item = rest.starts_with("- ");
            if indent == 0 && !is_item {
                finish(&mut lines, has_start);
                has_start = true;
                line_dash = -1;
                word_dash = -1;
                let Some((key, value)) = pair(rest) else {
                    continue;
                };
                if key == "version" {
                    version = Some(scalar(value, &rows, &mut i, 0));
                }
                in_lines = key == "lines";
                continue;
            }
            if !in_lines {
                continue;
            }
            let mut is_word = false;
            if is_item {
                if line_dash < 0 {
                    line_dash = indent as i32;
                }
                if indent as i32 == line_dash {
                    finish(&mut lines, has_start);
                    lines.push(TimedLine::default());
                    has_start = false;
                    word_dash = -1;
                } else if !lines.is_empty() {
                    word_dash = indent as i32;
                    lines.last_mut().unwrap().parts.push(TimedPart {
                        text: String::new(),
                        start: -1.0,
                        end: None,
                    });
                    is_word = true;
                }
                let inner = &rest[2..];
                let more = inner.chars().take_while(|c| *c == ' ').count();
                rest = &inner[more..];
                indent += 2 + more;
            } else {
                is_word = word_dash >= 0 && indent as i32 > word_dash;
            }
            if lines.is_empty() {
                continue;
            }
            let Some((key, raw)) = pair(rest) else {
                continue;
            };
            let value = scalar(raw, &rows, &mut i, indent);
            let last = lines.len() - 1;
            let word = lines[last].parts.len().wrapping_sub(1);
            let seconds = || {
                value.parse::<f64>().ok().and_then(|n| {
                    if n >= 0.0 && n < 36_000_000.0 {
                        Some(n / 1000.0)
                    } else {
                        None
                    }
                })
            };
            match (key.as_str(), is_word && !lines[last].parts.is_empty()) {
                ("text", true) => lines[last].parts[word].text = value,
                ("start_ms", true) => {
                    if let Some(s) = seconds() {
                        lines[last].parts[word].start = s;
                    }
                }
                ("end_ms", true) => lines[last].parts[word].end = seconds(),
                ("text", false) => lines[last].text = value,
                ("start_ms", false) => {
                    if let Some(s) = seconds() {
                        lines[last].start = s;
                        has_start = true;
                    }
                }
                ("end_ms", false) => lines[last].end = seconds(),
                _ => {}
            }
        }
        finish(&mut lines, has_start);
        if version.as_deref().is_some_and(|v| v != "1.0") {
            return Vec::new();
        }
        for line in &mut lines {
            if line.parts.iter().any(|p| p.start < 0.0) {
                line.parts.clear();
            }
        }
        lines
    }

    pub fn lrc(text: &str) -> Vec<TimedLine> {
        if text.len() >= Self::LARGEST {
            return Vec::new();
        }
        let stamp = lrc_stamp();
        let inner = lrc_inner();
        let offset = offset_re();
        let mut lines = Vec::new();
        let mut shift = 0.0;
        for row in text.split(|c: char| c == '\n' || c == '\r') {
            if row.is_empty() {
                continue;
            }
            let mut rest = row.trim_start_matches(' ');
            if let Some(caps) = offset.captures(rest) {
                if rest.starts_with(&caps[0]) {
                    shift = -(caps[1].parse::<f64>().unwrap_or(0.0)) / 1000.0;
                    continue;
                }
            }
            let mut starts = Vec::new();
            while let Some(caps) = stamp.captures(rest) {
                if !rest.starts_with(&caps[0]) {
                    break;
                }
                starts.push(lrc_seconds(&caps[1], &caps[2], caps.get(3).map(|m| m.as_str())));
                rest = &rest[caps[0].len()..];
            }
            if starts.is_empty() {
                continue;
            }
            let mut parts = Vec::new();
            let marks: Vec<_> = inner.captures_iter(rest).collect();
            for (n, caps) in marks.iter().enumerate() {
                let whole = caps.get(0).unwrap();
                let end = marks
                    .get(n + 1)
                    .map(|next| next.get(0).unwrap().start())
                    .unwrap_or(rest.len());
                let word = &rest[whole.end()..end];
                let at = lrc_seconds(&caps[1], &caps[2], caps.get(3).map(|m| m.as_str()));
                if word.trim().is_empty() {
                    if let Some(last) = parts.last_mut() {
                        let part: &mut TimedPart = last;
                        part.end = Some(at);
                    }
                } else {
                    parts.push(TimedPart {
                        text: word.to_string(),
                        start: at,
                        end: None,
                    });
                }
            }
            let plain = if parts.is_empty() {
                inner.replace_all(rest, "").trim().to_string()
            } else {
                parts
                    .iter()
                    .map(|p| p.text.as_str())
                    .collect::<String>()
                    .trim()
                    .to_string()
            };
            for start in &starts {
                lines.push(TimedLine {
                    text: plain.clone(),
                    start: *start,
                    end: None,
                    parts: if starts.len() == 1 {
                        parts.clone()
                    } else {
                        Vec::new()
                    },
                });
            }
        }
        for line in &mut lines {
            line.start = (line.start + shift).max(0.0);
            for part in &mut line.parts {
                part.start = (part.start + shift).max(0.0);
                part.end = part.end.map(|end| (end + shift).max(0.0));
            }
        }
        let mut indexed: Vec<_> = lines.into_iter().enumerate().collect();
        indexed.sort_by(|a, b| {
            a.1.start
                .partial_cmp(&b.1.start)
                .unwrap()
                .then(a.0.cmp(&b.0))
        });
        indexed.into_iter().map(|(_, line)| line).collect()
    }
}

fn split_lyricsfile_rows(text: &str) -> Vec<&str> {
    let mut rows = Vec::new();
    let mut rest = text;
    loop {
        if let Some(at) = rest.find('\n') {
            let mut row = &rest[..at];
            if row.ends_with('\r') {
                row = &row[..row.len() - 1];
            }
            rows.push(row);
            rest = &rest[at + 1..];
        } else {
            rows.push(rest);
            break;
        }
    }
    rows
}

fn pair(text: &str) -> Option<(String, &str)> {
    let colon = text.find(':')?;
    let after = &text[colon + 1..];
    if !(after.is_empty() || after.starts_with(' ')) {
        return None;
    }
    Some((text[..colon].to_string(), after.trim_start_matches(' ')))
}

fn scalar<'a>(first: &'a str, rows: &[&'a str], i: &mut usize, indent: usize) -> String {
    let Some(mark) = first.chars().next() else {
        return String::new();
    };
    if mark == '|' || mark == '>' {
        let mut parts = Vec::new();
        let mut inner: Option<usize> = None;
        while *i < rows.len() {
            let row = rows[*i];
            let space = row.chars().take_while(|c| *c == ' ').count();
            if space == row.len() {
                parts.push(String::new());
                *i += 1;
                continue;
            }
            if !(space > indent || inner.is_some_and(|inner| space >= inner)) {
                break;
            }
            if inner.is_none() {
                inner = Some(space);
            }
            let take = space.min(inner.unwrap());
            parts.push(row[take..].to_string());
            *i += 1;
        }
        let joined = parts.join(if mark == '|' { "\n" } else { " " });
        return joined.trim_matches('\n').to_string();
    }
    if mark != '\'' && mark != '"' {
        let end = first.find(" #").unwrap_or(first.len());
        return first[..end].trim().to_string();
    }
    let mut out = String::new();
    let mut chars: Vec<char> = first.chars().skip(1).collect();
    let mut k = 0;
    loop {
        while k < chars.len() {
            let c = chars[k];
            k += 1;
            if c == mark {
                if mark == '\'' && k < chars.len() && chars[k] == '\'' {
                    out.push('\'');
                    k += 1;
                    continue;
                }
                return out;
            }
            if mark != '"' || c != '\\' || k >= chars.len() {
                out.push(c);
                continue;
            }
            let e = chars[k];
            k += 1;
            match e {
                'n' => out.push('\n'),
                't' => out.push('\t'),
                'x' | 'u' | 'U' => {
                    let count = if e == 'x' { 2 } else if e == 'u' { 4 } else { 8 };
                    let end = (k + count).min(chars.len());
                    let code: String = chars[k..end].iter().collect();
                    k = end;
                    if let Ok(mut value) = u32::from_str_radix(&code, 16) {
                        if value >> 10 == 0x36
                            && k + 5 < chars.len()
                            && chars[k] == '\\'
                            && chars[k + 1] == 'u'
                        {
                            let low: String = chars[k + 2..k + 6].iter().collect();
                            if let Ok(low) = u32::from_str_radix(&low, 16) {
                                if low >> 10 == 0x37 {
                                    value = 0x10000 + ((value & 0x3FF) << 10) + (low & 0x3FF);
                                    k += 6;
                                }
                            }
                        }
                        if let Some(scalar) = char::from_u32(value) {
                            out.push(scalar);
                        }
                    }
                }
                other => out.push(other),
            }
        }
        if *i >= rows.len() {
            return out;
        }
        let next = rows[*i].trim();
        *i += 1;
        if next.is_empty() {
            out.push('\n');
        } else if !out.ends_with('\n') {
            out.push(' ');
        }
        chars = next.chars().collect();
        k = 0;
    }
}

fn lrc_seconds(m: &str, s: &str, f: Option<&str>) -> f64 {
    m.parse::<f64>().unwrap_or(0.0) * 60.0
        + s.parse::<f64>().unwrap_or(0.0)
        + f.and_then(|frac| format!("0.{frac}").parse::<f64>().ok())
            .unwrap_or(0.0)
}

fn lrc_stamp() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]").unwrap())
}

fn lrc_inner() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>").unwrap())
}

fn offset_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)^\[offset:\s*([+-]?\d+)\s*\]").unwrap())
}
