use crate::lyrics_reader::TimedLine;
use crate::phrase_cutter::PhraseCutter;
use crate::word_timer::WordTimer;

/// One word, or one part of a word, with the moment it's sung.
#[derive(Clone, Debug, PartialEq)]
pub struct LyricWord {
    pub text: String,
    pub start: f64,
    pub end: f64,
    /// Worked out from the line's timing, so it may be slightly off. Never gets the held-note glow.
    pub is_estimated: bool,
    /// False when nothing says where the note stops.
    pub end_is_known: bool,
    /// No space before the next word, as in "la-la" or Japanese.
    pub joins_next: bool,
}

impl LyricWord {
    pub fn new(text: impl Into<String>, start: f64, end: f64) -> Self {
        Self {
            text: text.into(),
            start,
            end,
            is_estimated: false,
            end_is_known: false,
            joins_next: false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum PhraseSize {
    Normal,
    Short,
    Held,
}

impl PhraseSize {
    pub fn points(self) -> f64 {
        match self {
            Self::Normal => 94.0,
            Self::Short => 124.0,
            Self::Held => 164.0,
        }
    }
}

/// What's on screen at once: a few words on one line.
#[derive(Clone, Debug, PartialEq)]
pub struct Phrase {
    pub words: Vec<LyricWord>,
    pub size: PhraseSize,
}

impl Phrase {
    pub fn new(words: Vec<LyricWord>) -> Self {
        Self {
            words,
            size: PhraseSize::Normal,
        }
    }

    pub fn start(&self) -> f64 {
        self.words.first().map(|w| w.start).unwrap_or(0.0)
    }

    pub fn end(&self) -> f64 {
        self.words.last().map(|w| w.end).unwrap_or(0.0)
    }

    pub fn text(&self) -> String {
        self.words
            .iter()
            .enumerate()
            .map(|(i, word)| {
                let mut text = word.text.clone();
                if !word.joins_next && i != self.words.len() - 1 {
                    text.push(' ');
                }
                text
            })
            .collect()
    }
}

/// What the words should show at one moment.
#[derive(Clone, Debug, PartialEq)]
pub struct LyricMoment {
    pub phrase: Phrase,
    pub previous: Option<Phrase>,
    pub started: usize,
    pub is_singing: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Timing {
    #[serde(rename = "Word timing")]
    Words,
    #[serde(rename = "Line timing, words estimated")]
    Lines,
}

/// A whole song's words, ready to follow the clock.
#[derive(Clone, Debug, PartialEq)]
pub struct LyricSheet {
    pub timing: Timing,
    pub phrases: Vec<Phrase>,
}

impl LyricSheet {
    pub const EARLY: f64 = 0.1;
    pub const OLD_LINE_STAYS: f64 = 1.5;
    pub const GAP_LENGTH: f64 = 5.0;

    pub fn new(timing: Timing, phrases: Vec<Phrase>) -> Self {
        Self { timing, phrases }
    }

    /// `None` when there's nothing with times in it.
    pub fn from_lines(lines: &[TimedLine], length: f64) -> Option<Self> {
        let (timing, words) = WordTimer::words(lines, length);
        let mut phrases = PhraseCutter::cut_lines(&words);
        phrases.sort_by(|a, b| a.start().partial_cmp(&b.start()).unwrap());
        if phrases.is_empty() {
            None
        } else {
            Some(Self { timing, phrases })
        }
    }

    /// Stretches with no singing, for choosing scenes. Includes the start and end of the song.
    pub fn gaps(&self, length: f64) -> Vec<(f64, f64)> {
        let mut found = Vec::new();
        let mut from = 0.0;
        for phrase in &self.phrases {
            if phrase.start() - from >= Self::GAP_LENGTH {
                found.push((from, phrase.start()));
            }
            from = from.max(phrase.end());
        }
        if length - from >= Self::GAP_LENGTH {
            found.push((from, length));
        }
        found
    }

    /// The newest phrase on screen. It's due slightly before its first word.
    pub fn last_begun(&self, time: f64) -> Option<usize> {
        let mut low = 0;
        let mut high = self.phrases.len();
        while low < high {
            let mid = (low + high) / 2;
            if self.phrases[mid].start() - Self::EARLY <= time {
                low = mid + 1;
            } else {
                high = mid;
            }
        }
        if low > 0 {
            Some(low - 1)
        } else {
            None
        }
    }

    pub fn next_start(&self, after: f64) -> f64 {
        let i = self.last_begun(after).map(|i| i + 1).unwrap_or(0);
        self.phrases
            .get(i)
            .map(|p| p.start())
            .unwrap_or(f64::INFINITY)
    }

    /// `None` when nobody is singing, so the song's title can take the space.
    pub fn moment(&self, time: f64) -> Option<LyricMoment> {
        let begun = self.last_begun(time)?;
        let phrase = self.phrases[begun].clone();
        let next = self
            .phrases
            .get(begun + 1)
            .map(|p| p.start())
            .unwrap_or(f64::INFINITY);
        if time > phrase.end() + Self::OLD_LINE_STAYS && next - phrase.end() >= Self::GAP_LENGTH {
            return None;
        }
        let started = phrase.words.iter().take_while(|w| w.start <= time).count();
        let previous = if begun > 0
            && time < phrase.start() + Self::OLD_LINE_STAYS
            && phrase.start() - self.phrases[begun - 1].end() < Self::GAP_LENGTH
        {
            Some(self.phrases[begun - 1].clone())
        } else {
            None
        };
        Some(LyricMoment {
            is_singing: started > 0 && time < phrase.words[started - 1].end,
            phrase,
            previous,
            started,
        })
    }
}
