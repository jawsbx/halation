use crate::lyrics::{LyricSheet, LyricWord, Phrase, PhraseSize};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LyricStyle {
    Rise,
    Pop,
    Sweep,
}

impl LyricStyle {
    pub const ALL: [Self; 3] = [Self::Rise, Self::Pop, Self::Sweep];
}

#[derive(Clone, Debug, PartialEq)]
pub struct WordLook {
    pub opacity: f64,
    pub blur: f64,
    pub lift: f64,
    pub scale: f64,
    pub bright: f64,
    pub sweep: Option<f64>,
    pub glow: f64,
}

impl Default for WordLook {
    fn default() -> Self {
        Self {
            opacity: 1.0,
            blur: 0.0,
            lift: 0.0,
            scale: 1.0,
            bright: 1.0,
            sweep: None,
            glow: 0.0,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct LineLook {
    pub id: usize,
    pub phrase: Phrase,
    pub words: Vec<WordLook>,
    pub up: f64,
    pub pushed: f64,
    pub opacity: f64,
    pub blur: f64,
    pub next_size: PhraseSize,
    pub next_text: String,
}

impl LineLook {
    pub fn is_current(&self) -> bool {
        self.up == 0.0
    }
}

pub struct WordMotion;

impl WordMotion {
    pub const LEAD: f64 = 0.1;
    pub const CLEARS: f64 = 0.18;
    pub const CHANGE: f64 = 0.5;
    pub const STAYS: f64 = 1.5;
    pub const LEAVES: f64 = 0.5;
    pub const UNSUNG: f64 = 0.24;
    pub const OLD_LINE: f64 = 0.42;

    pub fn part(now: f64, from: f64, over: f64) -> f64 {
        ((now - from) / over).clamp(0.0, 1.0)
    }
    pub fn out(x: f64) -> f64 {
        1.0 - (1.0 - x).powi(3)
    }
    pub fn smooth(x: f64) -> f64 {
        x * x * (3.0 - 2.0 * x)
    }

    pub fn look(word: &LyricWord, t: f64, style: LyricStyle, is_calm: bool) -> WordLook {
        let mut look = WordLook::default();
        match style {
            LyricStyle::Rise => {
                let p = Self::out(Self::part(t, word.start - 0.08, 0.42));
                look.opacity = p;
                if !is_calm {
                    look.blur = 10.0 * (1.0 - p);
                    look.lift = 26.0 * (1.0 - p);
                }
            }
            LyricStyle::Pop => {
                look.opacity = Self::part(t, word.start - 0.05, 0.11);
                let x = Self::part(t, word.start - 0.05, 0.26);
                if !is_calm {
                    look.scale = if x < 0.6 {
                        0.8 + 0.24 * Self::out(x / 0.6)
                    } else {
                        1.04 - 0.04 * Self::smooth((x - 0.6) / 0.4)
                    };
                }
            }
            LyricStyle::Sweep => {
                look.sweep = Some(Self::part(t, word.start, (0.9 * (word.end - word.start)).max(0.1)));
            }
        }
        look.bright = 1.0 - 0.3 * Self::smooth(Self::part(t, word.end, 0.45));
        if Self::is_held(word) {
            look.glow = Self::smooth(Self::part(t, word.start, 0.6))
                * (1.0 - Self::smooth(Self::part(t, word.end, 0.7)));
        }
        look
    }

    pub fn is_held(word: &LyricWord) -> bool {
        !word.is_estimated && word.end_is_known && word.end - word.start >= 0.9
    }
}

impl LyricSheet {
    fn leaving(&self, i: usize) -> f64 {
        let next = self
            .phrases
            .get(i + 1)
            .map(|p| p.start())
            .unwrap_or(f64::INFINITY);
        let end = self.phrases[i].end();
        if next - end >= Self::GAP_LENGTH {
            end + WordMotion::STAYS
        } else {
            next - WordMotion::LEAD + WordMotion::STAYS
        }
    }

    fn turning(&self, i: usize) -> f64 {
        if i == 0 {
            return self.phrases[i].start() - WordMotion::CLEARS;
        }
        self.phrases[i].start()
            - 0.3_f64.min(
                WordMotion::CLEARS.max(self.phrases[i].start() - self.phrases[i - 1].end()),
            )
    }

    pub fn lines(&self, t: f64, style: LyricStyle, is_calm: bool) -> Vec<LineLook> {
        let Some(mut i) = self.last_begun(t) else {
            return Vec::new();
        };
        let mut out = Vec::new();
        let rise = |k: usize| {
            if k < self.phrases.len() {
                WordMotion::part(t, self.turning(k), WordMotion::CHANGE)
            } else {
                0.0
            }
        };
        for _ in 0..4 {
            let phrase = self.phrases[i].clone();
            let turn = rise(i + 1);
            let push = rise(i + 2);
            let left = WordMotion::part(t, self.leaving(i), WordMotion::LEAVES);
            let pushed = WordMotion::part(push, 0.0, 0.5);
            if left >= 1.0 || pushed >= 1.0 {
                break;
            }
            let mut line = LineLook {
                id: i,
                words: phrase
                    .words
                    .iter()
                    .map(|w| WordMotion::look(w, t, style, is_calm))
                    .collect(),
                phrase,
                up: 0.0,
                pushed: 0.0,
                opacity: 1.0,
                blur: 0.0,
                next_size: PhraseSize::Normal,
                next_text: String::new(),
            };
            let up = 1.0 - (1.0 - turn).powi(4);
            line.up = up;
            line.pushed = WordMotion::out(pushed);
            line.opacity = 1.0 - (1.0 - WordMotion::OLD_LINE) * up;
            line.blur = if is_calm { 0.0 } else { 2.0 * up };
            if is_calm && turn > 0.0 {
                line.up = if turn < 0.3 { 0.0001 } else { 1.0 };
                line.pushed = 0.0;
                line.opacity = if turn < 0.3 {
                    1.0 - turn / 0.3
                } else {
                    WordMotion::OLD_LINE * (turn - 0.3) / 0.7
                };
            }
            line.opacity *= (1.0 - WordMotion::smooth(left)) * (1.0 - WordMotion::smooth(pushed));
            if style == LyricStyle::Sweep {
                line.opacity *= WordMotion::smooth(WordMotion::part(
                    t,
                    line.phrase.start() - WordMotion::LEAD,
                    0.3,
                ));
            }
            if i + 1 < self.phrases.len() {
                line.next_size = self.phrases[i + 1].size;
                line.next_text = self.phrases[i + 1].text();
            }
            out.push(line);
            if i == 0 {
                break;
            }
            i -= 1;
        }
        out.reverse();
        out
    }

    pub fn title(&self, t: f64) -> f64 {
        let i = self.last_begun(t);
        let next = i.map(|i| i + 1).unwrap_or(0);
        let start = self
            .phrases
            .get(next)
            .map(|p| p.start())
            .unwrap_or(f64::INFINITY);
        let leaving = 1.0 - WordMotion::smooth(WordMotion::part(t, start - 0.6, 0.5));
        let Some(i) = i else {
            return leaving;
        };
        if start - self.phrases[i].end() < Self::GAP_LENGTH {
            return 0.0;
        }
        leaving * WordMotion::smooth(WordMotion::part(t, self.phrases[i].end() + WordMotion::STAYS + 0.4, 0.6))
    }
}
