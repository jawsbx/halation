use crate::spotify::{NowPlaying, PlayState};

/// One smooth song position. Spotify is read about once a second, and the clock fills the gaps.
/// Every visual reads its time from here.
#[derive(Clone, Debug)]
pub struct SongClock {
    pub id: Option<String>,
    pub is_running: bool,
    pub length: f64,
    base: f64,
    since: f64,
    fix: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Correction {
    Started,
    Ignored,
    Eased(f64),
    Jumped(f64),
}

impl Default for SongClock {
    fn default() -> Self {
        Self {
            id: None,
            is_running: false,
            length: 0.0,
            base: 0.0,
            since: 0.0,
            fix: 0.0,
        }
    }
}

impl SongClock {
    pub const IGNORE_BELOW: f64 = 0.030;
    pub const JUMP_ABOVE: f64 = 0.400;
    pub const EASE_OVER: f64 = 1.0;

    pub fn new() -> Self {
        Self::default()
    }

    pub fn position(&self, time: f64) -> f64 {
        let passed = if self.is_running {
            (time - self.since).max(0.0)
        } else {
            0.0
        };
        let blended = self.fix * (passed / Self::EASE_OVER).min(1.0);
        let raw = (self.base + passed + blended).max(0.0);
        if self.length > 0.0 {
            raw.min(self.length)
        } else {
            raw
        }
    }

    pub fn read(&mut self, item: &NowPlaying) -> Correction {
        let running = item.state == PlayState::Playing;
        let expected = self.position(item.read_at);
        self.length = item.length;
        if self.id.as_deref() != Some(item.id.as_str()) || running != self.is_running {
            let is_new = self.id.as_deref() != Some(item.id.as_str());
            self.id = Some(item.id.clone());
            self.is_running = running;
            self.set(item.position, item.read_at);
            return if is_new {
                Correction::Started
            } else {
                Correction::Jumped(item.position - expected)
            };
        }
        let error = item.position - expected;
        if !running {
            self.set(item.position, item.read_at);
            return if error.abs() > Self::JUMP_ABOVE {
                Correction::Jumped(error)
            } else {
                Correction::Ignored
            };
        }
        let abs = error.abs();
        if abs < Self::IGNORE_BELOW {
            Correction::Ignored
        } else if abs <= Self::JUMP_ABOVE {
            self.set(expected, item.read_at);
            self.fix = error;
            Correction::Eased(error)
        } else {
            self.set(item.position, item.read_at);
            Correction::Jumped(error)
        }
    }

    fn set(&mut self, position: f64, time: f64) {
        self.base = position;
        self.since = time;
        self.fix = 0.0;
    }
}
