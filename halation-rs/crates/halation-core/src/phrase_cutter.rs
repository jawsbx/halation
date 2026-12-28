use crate::lyrics::{LyricWord, Phrase, PhraseSize};
use crate::word_timer::WordTimer;

/// Cuts sung lines into short phrases that fit on screen in large type.
pub struct PhraseCutter;

impl PhraseCutter {
    pub const IDEAL: f64 = 14.0;

    pub fn cut_lines(lines: &[Vec<LyricWord>]) -> Vec<Phrase> {
        lines.iter().flat_map(|line| Self::cut(line)).collect()
    }

    /// Wide letters, such as Chinese, take the room of two.
    pub fn width(text: &str) -> f64 {
        text.chars()
            .map(|c| {
                if WordTimer::is_dense(c) || (0xAC00..=0xD7AF).contains(&(c as u32)) {
                    2.0
                } else {
                    1.0
                }
            })
            .sum()
    }

    /// Tries every way of cutting the line and keeps the best one.
    pub fn cut(words: &[LyricWord]) -> Vec<Phrase> {
        let n = words.len();
        if n == 0 {
            return Vec::new();
        }
        let mut best = vec![f64::INFINITY; n + 1];
        let mut from = vec![0; n + 1];
        best[0] = 0.0;
        for end in 1..=n {
            let joint = if end == n {
                0.0
            } else {
                break_cost(words, end)
            };
            if !joint.is_finite() {
                continue;
            }
            let mut size = 0.0;
            for start in (0..end).rev() {
                size += Self::width(&words[start].text)
                    + if start < end - 1 && !words[start].joins_next {
                        1.0
                    } else {
                        0.0
                    };
                if size > 60.0 && start < end - 1 {
                    break;
                }
                let cost = best[start] + joint + phrase_cost(&words[start..end], size);
                if cost < best[end] {
                    best[end] = cost;
                    from[end] = start;
                }
            }
        }
        let mut out = Vec::new();
        let mut end = n;
        while end > 0 {
            let part = words[from[end]..end].to_vec();
            let size = phrase_size(&part);
            out.push(Phrase { words: part, size });
            end = from[end];
        }
        out.reverse();
        out
    }
}

fn phrase_cost(part: &[LyricWord], size: f64) -> f64 {
    let over = (size - PhraseCutter::IDEAL).max(0.0);
    let time = part.last().unwrap().end - part.first().unwrap().start;
    let mut cost =
        1.5 * over * over + 0.9 * (9.0 - size).max(0.0) + 25.0 * (0.7 - time).max(0.0);
    if part.len() == 1
        && part[0].text.chars().filter(|c| c.is_alphabetic()).count() <= 1
        && !part[0].text.chars().any(WordTimer::is_dense)
    {
        cost += 100.0;
    }
    cost
}

fn break_cost(words: &[LyricWord], i: usize) -> f64 {
    let word = &words[i - 1];
    let next = &words[i];
    if word.joins_next
        && !word
            .text
            .chars()
            .last()
            .is_some_and(WordTimer::is_dense)
        && !next
            .text
            .chars()
            .next()
            .is_some_and(WordTimer::is_dense)
    {
        return f64::INFINITY;
    }
    let pause = (next.start
        - word
            .end
            .min(word.start + WordTimer::syllables(&word.text) * WordTimer::SYLLABLE))
        .max(0.0);
    let mut cost = 3.0 - 8.0 * pause.min(1.2);
    if word
        .text
        .chars()
        .last()
        .is_some_and(|c| ",.;:!?…、。，！？".contains(c))
    {
        cost -= 3.0;
    }
    if word.text.chars().filter(|c| c.is_alphabetic()).count() <= 1
        && !word.text.chars().any(WordTimer::is_dense)
    {
        cost += 6.0;
    }
    cost
}

fn phrase_size(words: &[LyricWord]) -> PhraseSize {
    let wide: f64 = words.iter().map(|w| PhraseCutter::width(&w.text)).sum();
    if words.len() == 1 {
        let word = &words[0];
        if !word.is_estimated && word.end_is_known && word.end - word.start >= 0.9 && wide <= 9.0 {
            return PhraseSize::Held;
        }
    }
    if words.len() <= 2 && wide <= 9.0 {
        PhraseSize::Short
    } else {
        PhraseSize::Normal
    }
}
