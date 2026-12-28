use crate::lyrics::{LyricSheet, LyricWord, Timing};
use crate::lyrics_reader::TimedLine;
use regex::Regex;
use std::sync::OnceLock;
use unicode_normalization::UnicodeNormalization;

/// Turns written lines into words with times, estimating only what's missing.
pub struct WordTimer;

impl WordTimer {
    pub const SHORTEST: f64 = 0.12;
    pub const SYLLABLE: f64 = 0.45;

    pub fn words(lines: &[TimedLine], length: f64) -> (Timing, Vec<Vec<LyricWord>>) {
        let mut indexed: Vec<_> = lines.iter().cloned().enumerate().collect();
        indexed.sort_by(|a, b| {
            a.1.start
                .partial_cmp(&b.1.start)
                .unwrap()
                .then(a.0.cmp(&b.0))
        });
        let lines: Vec<_> = indexed.into_iter().map(|(_, line)| line).collect();
        let use_parts = Self::is_trustworthy(&lines);
        let mut out = Vec::new();
        let mut timed = 0;
        let mut sung = 0;
        for (i, line) in lines.iter().enumerate() {
            let text = if line.text.is_empty() {
                line.parts.iter().map(|p| p.text.as_str()).collect::<String>()
            } else {
                line.text.clone()
            };
            if !Self::is_sung(&text) || line.start >= if length > 0.0 { length } else { f64::INFINITY }
            {
                continue;
            }
            let next = lines[i + 1..]
                .iter()
                .find(|other| other.start > line.start + 0.05)
                .map(|other| other.start)
                .unwrap_or(if length > 0.0 { length } else { f64::INFINITY });
            let own = line.end.filter(|end| *end > line.start && *end < next - 0.03);
            sung += 1;
            if use_parts && !line.parts.is_empty() {
                timed += 1;
                out.push(join(&line.parts, own, next));
            } else {
                let texts = Self::pieces(&line.text);
                let need = texts.iter().map(|t| Self::syllables(&t.0)).sum::<f64>() * Self::SYLLABLE;
                out.push(Self::share(
                    &texts,
                    line.start,
                    own.unwrap_or(next.min(line.start + need)),
                ));
            }
        }
        (
            if timed * 2 > sung {
                Timing::Words
            } else {
                Timing::Lines
            },
            out.into_iter().filter(|line| !line.is_empty()).collect(),
        )
    }

    pub fn is_trustworthy(lines: &[TimedLine]) -> bool {
        let steps: Vec<f64> = lines
            .iter()
            .flat_map(|line| line.parts.windows(2).map(|pair| pair[1].start - pair[0].start))
            .collect();
        if steps.is_empty() {
            return true;
        }
        (steps.iter().filter(|s| **s < 0.04).count() as f64) < 0.3 * steps.len() as f64
    }

    pub fn is_sung(text: &str) -> bool {
        let text = text.trim();
        if !text.chars().any(|c| c.is_alphanumeric()) {
            return false;
        }
        if text.starts_with('[') && text.ends_with(']') {
            return false;
        }
        credit_re().find(text).is_none()
    }

    pub fn share(texts: &[(String, bool)], from: f64, to: f64) -> Vec<LyricWord> {
        if texts.is_empty() {
            return Vec::new();
        }
        let total = (to - from).max(0.05);
        let weights: Vec<f64> = texts.iter().map(|t| Self::syllables(&t.0)).collect();
        let n = texts.len() as f64;
        let mut sizes = vec![total / n; texts.len()];
        if total > n * Self::SHORTEST {
            let mut small = vec![false; texts.len()];
            loop {
                let left = total - small.iter().filter(|s| **s).count() as f64 * Self::SHORTEST;
                let sum: f64 = weights
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| !small[*i])
                    .map(|(_, w)| *w)
                    .sum();
                for i in 0..texts.len() {
                    sizes[i] = if small[i] {
                        Self::SHORTEST
                    } else {
                        left * weights[i] / sum
                    };
                }
                let new: Vec<usize> = sizes
                    .iter()
                    .enumerate()
                    .filter(|(i, size)| !small[*i] && **size < Self::SHORTEST)
                    .map(|(i, _)| i)
                    .collect();
                if new.is_empty() {
                    break;
                }
                for i in new {
                    small[i] = true;
                }
            }
        }
        let mut at = from;
        texts
            .iter()
            .enumerate()
            .map(|(i, piece)| {
                let word = LyricWord {
                    text: piece.0.clone(),
                    start: at,
                    end: at + sizes[i],
                    is_estimated: true,
                    end_is_known: false,
                    joins_next: piece.1,
                };
                at += sizes[i];
                word
            })
            .collect()
    }

    pub fn is_dense(c: char) -> bool {
        let v = c as u32;
        (0x0E00..=0x0EFF).contains(&v)
            || (0x1000..=0x109F).contains(&v)
            || (0x1780..=0x17FF).contains(&v)
            || (0x2E80..=0x9FFF).contains(&v)
            || (0xF900..=0xFAFF).contains(&v)
            || (0xFF00..=0xFFEF).contains(&v)
            || (0x20000..=0x3FFFF).contains(&v)
    }

    pub fn pieces(text: &str) -> Vec<(String, bool)> {
        text.split_whitespace()
            .flat_map(|chunk| {
                if chunk.chars().count() <= 3 || !chunk.chars().any(Self::is_dense) {
                    return vec![(chunk.to_string(), false)];
                }
                let chars: Vec<char> = chunk.chars().collect();
                chars
                    .iter()
                    .enumerate()
                    .map(|(i, c)| (c.to_string(), i + 1 < chars.len()))
                    .collect()
            })
            .collect()
    }

    pub fn syllables(text: &str) -> f64 {
        let plain: String = text
            .nfkd()
            .filter(|c| !unicode_normalization::char::is_combining_mark(*c))
            .collect::<String>()
            .to_lowercase();
        let vowels: Vec<char> = "aeiouyаеиоуыэюяіαεηιουω".chars().collect();
        let mut count = 0.0;
        let mut was_vowel = false;
        let mut letters = 0;
        let mut other = 0.0_f64;
        for c in plain.chars() {
            if Self::is_dense(c) || (0xAC00..=0xD7AF).contains(&(c as u32)) {
                if c.is_alphabetic() {
                    count += 1.0;
                }
                was_vowel = false;
                continue;
            }
            if c.is_numeric() {
                count += 1.0;
                was_vowel = false;
                continue;
            }
            if !c.is_alphabetic() {
                if c != '\'' && c != '’' {
                    was_vowel = false;
                }
                continue;
            }
            letters += 1;
            let is_vowel = vowels.contains(&c);
            if is_vowel && !was_vowel {
                count += 1.0;
            }
            if !is_vowel && !c.is_ascii() {
                other += 0.4;
            }
            was_vowel = is_vowel;
        }
        let ending: String = plain.chars().filter(|c| c.is_alphabetic()).collect();
        if count > 1.0
            && letters > 3
            && ending.ends_with('e')
            && !ending.ends_with("le")
            && !ending.ends_with("ee")
        {
            count -= 1.0;
        }
        (if count > 0.0 { count } else { other.round() as f64 }).max(1.0)
    }
}

fn join(parts: &[crate::lyrics_reader::TimedPart], own: Option<f64>, next: f64) -> Vec<LyricWord> {
    let mut indexed: Vec<_> = parts.iter().cloned().enumerate().collect();
    indexed.sort_by(|a, b| {
        a.1.start
            .partial_cmp(&b.1.start)
            .unwrap()
            .then(a.0.cmp(&b.0))
    });
    let parts: Vec<_> = indexed.into_iter().map(|(_, part)| part).collect();
    let mut out: Vec<LyricWord> = Vec::new();
    for (i, part) in parts.iter().enumerate() {
        let text = part.text.trim();
        if part.text.chars().next().is_some_and(|c| c.is_whitespace()) && !out.is_empty() {
            out.last_mut().unwrap().joins_next = false;
        }
        if text.is_empty() {
            continue;
        }
        let need = WordTimer::syllables(text) * WordTimer::SYLLABLE;
        let mut known = true;
        let mut end;
        if let Some(own_end) = part.end.filter(|end| *end >= part.start) {
            end = own_end;
        } else if i + 1 < parts.len() {
            end = parts[i + 1].start;
            known = false;
        } else if let Some(own_end) = own.filter(|end| *end > part.start) {
            end = own_end;
        } else {
            end = next.min(part.start + need.max(0.3));
            known = false;
        }
        end = end.max(part.start + 0.02);
        let texts = WordTimer::pieces(text);
        let mut made = if texts.len() == 1 {
            vec![LyricWord {
                text: text.to_string(),
                start: part.start,
                end,
                is_estimated: false,
                end_is_known: known,
                joins_next: false,
            }]
        } else {
            WordTimer::share(&texts, part.start, end)
        };
        if texts.len() > 1 {
            made[0].is_estimated = false;
        }
        let last = made.len() - 1;
        made[last].end_is_known = known;
        made[last].joins_next =
            part.text.chars().last().is_some_and(|c| !c.is_whitespace()) && i + 1 < parts.len();
        out.extend(made);
    }
    out
}

fn credit_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)^(作词|作詞|作曲|编曲|編曲|制作人|(lyrics?|written|composed|produced|music|arranged)(\s+by)?)\s*[:：].*$").unwrap()
    })
}

// Keep LyricSheet in scope for docs; words() returns Timing used by LyricSheet.
#[allow(dead_code)]
fn _timing_ty(_: Timing, _: &LyricSheet) {}
