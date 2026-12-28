use crate::layout::RoomScene;

#[derive(Clone, Debug, PartialEq)]
pub enum RoomContent {
    Song {
        id: String,
        title: String,
        artist: String,
    },
    Message {
        title: String,
        help: String,
    },
    Setup,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Showing {
    pub content: RoomContent,
    pub scene: RoomScene,
    pub art: Option<String>,
}

/// The one dissolve. A spring with no bounce.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Fade {
    pub value: f64,
    pub rate: f64,
}

impl Fade {
    pub const SPEED: f64 = 4.0;

    pub fn new(value: f64) -> Self {
        Self { value, rate: 0.0 }
    }

    pub fn step(&mut self, goal: f64, passed: f64) {
        let steps = ((passed / 0.01).ceil() as i32).max(1);
        let h = passed / steps as f64;
        let w = Self::SPEED;
        for _ in 0..steps.min(200) {
            self.rate += (w * w * (goal - self.value) - 2.0 * w * self.rate) * h;
            self.value += self.rate * h;
        }
        self.value = self.value.clamp(0.0, 1.0);
        if (goal - self.value).abs() < 0.0005 && self.rate.abs() < 0.005 {
            self.value = goal;
            self.rate = 0.0;
        }
    }
}

impl Default for Fade {
    fn default() -> Self {
        Self::new(0.0)
    }
}

/// Decides which picture and words are on screen. It never draws.
#[derive(Clone, Debug, Default)]
pub struct RoomDirector {
    pub shown: Option<Showing>,
    pub art: Option<String>,
    pub fade: Fade,
    pub art_fade: Fade,
    pub settled: f64,
}

impl RoomDirector {
    pub fn step(
        &mut self,
        wanted: Showing,
        art: Option<String>,
        passed: f64,
        is_ready: impl Fn(&Showing) -> bool,
    ) -> bool {
        let Some(now) = self.shown.clone() else {
            self.shown = Some(wanted);
            self.art_fade = Fade::new(if art.is_none() { 0.0 } else { 1.0 });
            self.art = art;
            return true;
        };
        let mut swapped = false;
        let mut goal = wanted.clone();
        if wanted.content == now.content && wanted.art.is_none() {
            goal.art = now.art.clone();
        }
        if goal != now && goal.content == now.content && goal.scene == now.scene && now.art.is_none()
        {
            if is_ready(&goal) {
                self.shown = Some(goal.clone());
                self.art = art;
                self.art_fade = Fade::new(0.0);
                swapped = true;
            }
        } else if goal != now && self.fade.value < 0.02 && is_ready(&goal) {
            self.shown = Some(goal.clone());
            self.art = if goal.art.is_none() {
                None
            } else if goal.art == wanted.art {
                art
            } else {
                self.art.clone()
            };
            self.fade = Fade::new(0.0);
            self.art_fade = Fade::new(if goal.art.is_none() { 0.0 } else { 1.0 });
            swapped = true;
        }
        let is_current = self.shown.as_ref() == Some(&goal)
            || (goal.content == now.content && goal.scene == now.scene && now.art.is_none());
        self.fade.step(if is_current { 1.0 } else { 0.0 }, passed);
        self.art_fade
            .step(if self.shown.as_ref().and_then(|s| s.art.as_ref()).is_none() {
                0.0
            } else {
                1.0
            }, passed);
        self.settled = if self.fade.value == 1.0
            && (self.shown.as_ref().and_then(|s| s.art.as_ref()).is_none()
                || self.art_fade.value == 1.0)
        {
            self.settled + passed
        } else {
            0.0
        };
        swapped
    }
}

/// Takes turns between an album's covers. Spotify's cover always opens the song.
#[derive(Clone, Debug, Default)]
pub struct CoverTurns {
    song: String,
    played: f64,
    turn: usize,
    last: Option<String>,
}

impl CoverTurns {
    pub fn step(
        &mut self,
        song: &str,
        others: &[String],
        is_playing: bool,
        passed: f64,
        wait: Option<f64>,
    ) -> Option<String> {
        if song != self.song {
            self.song = song.to_string();
            self.played = 0.0;
            self.turn = 0;
            self.last = None;
        }
        if is_playing {
            self.played += passed;
        }
        if is_playing && wait.is_some_and(|wait| self.played >= wait) && !others.is_empty() {
            self.played = 0.0;
            self.turn = (self.turn + 1) % (others.len() + 1);
            self.last = if self.turn == 0 {
                None
            } else {
                Some(others[self.turn - 1].clone())
            };
        }
        if let Some(last) = &self.last {
            if !others.iter().any(|other| other == last) {
                self.last = None;
                self.turn = 0;
            }
        }
        self.last.clone()
    }

    pub fn reset(&mut self) {
        self.played = 0.0;
        self.turn = 0;
        self.last = None;
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Ring {
    pub number: i32,
    pub age: f64,
}

/// Rings leave the subject on every second beat, and take about eight beats to spread.
#[derive(Clone, Debug, Default)]
pub struct RingMaker {
    rings: Vec<(i32, f64)>,
    last_beat: Option<i32>,
    waiting: i32,
    number: i32,
}

impl RingMaker {
    pub const LIFE: f64 = 5.2;
    pub const GAP: f64 = 1.1;

    pub fn step(&mut self, beats: i32, time: f64) -> Vec<Ring> {
        if let Some(last) = self.last_beat {
            if beats > last {
                self.waiting += beats - last;
            }
        }
        self.last_beat = Some(beats);
        self.rings
            .retain(|(_, born)| time - born < Self::LIFE && time >= *born);
        if self.waiting >= 2
            && self.rings.len() < 4
            && time - self.rings.last().map(|r| r.1).unwrap_or(-9.0) >= Self::GAP
        {
            self.waiting = 0;
            self.number += 1;
            self.rings.push((self.number, time));
        }
        self.rings
            .iter()
            .map(|(number, born)| Ring {
                number: *number,
                age: (time - born) / Self::LIFE,
            })
            .collect()
    }
}
