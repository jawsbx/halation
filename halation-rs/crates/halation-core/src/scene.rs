use crate::layout::RoomScene;
use crate::lyrics::LyricSheet;
use crate::word_motion::WordMotion;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Step {
    pub start: f64,
    pub scene: RoomScene,
}

/// A song's scenes, worked out in advance from when somebody sings.
#[derive(Clone, Debug, PartialEq)]
pub struct ScenePlan {
    pub steps: Vec<Step>,
    pub end: f64,
    pub scrap_until: Option<f64>,
}

impl ScenePlan {
    pub const FADE: f64 = 3.0;
    pub const HOLD: f64 = 3.0;
    pub const EARLY: f64 = 2.4;
    pub const OPENING: f64 = Self::EARLY + Self::FADE + Self::HOLD;
    pub const QUIET: f64 = 5.0;
    pub const AWAY: f64 = 9.0;
    pub const SCRAP: f64 = 6.0;
    pub const COVER_FOR: f64 = 30.0;
    pub const COLLAGE_FOR: f64 = 45.0;

    pub fn new(sheet: Option<&LyricSheet>, length: f64) -> Self {
        let end = if length > 0.0 { length } else { 3600.0 };
        let Some(sheet) = sheet else {
            return Self::without_lyrics(end);
        };
        let Some(first) = sheet.phrases.first().map(|p| p.start()) else {
            return Self::without_lyrics(end);
        };
        let mut steps = vec![Step {
            start: 0.0,
            scene: RoomScene::Words,
        }];
        if first >= Self::OPENING {
            steps = vec![
                Step {
                    start: 0.0,
                    scene: RoomScene::Cover,
                },
                Step {
                    start: first - Self::EARLY,
                    scene: RoomScene::Words,
                },
            ];
        }
        let scrap_until = if first >= Self::OPENING {
            None
        } else {
            Some(Self::SCRAP.max(first))
        };
        for (gap_start, gap_end) in sheet.gaps(end) {
            if gap_start <= 0.0 {
                continue;
            }
            let start = gap_start + Self::QUIET;
            let is_last = gap_end >= end;
            if gap_end - start <= Self::AWAY {
                continue;
            }
            steps.push(Step {
                start,
                scene: RoomScene::Collage,
            });
            if !is_last {
                steps.push(Step {
                    start: gap_end - Self::EARLY,
                    scene: RoomScene::Words,
                });
            }
        }
        Self {
            steps,
            end,
            scrap_until,
        }
    }

    fn without_lyrics(end: f64) -> Self {
        let mut steps = vec![Step {
            start: 0.0,
            scene: RoomScene::Cover,
        }];
        let mut at = Self::COVER_FOR;
        while end - at >= Self::AWAY {
            let is_cover = steps.last().unwrap().scene == RoomScene::Cover;
            steps.push(Step {
                start: at,
                scene: if is_cover {
                    RoomScene::Collage
                } else {
                    RoomScene::Cover
                },
            });
            at += if is_cover {
                Self::COLLAGE_FOR
            } else {
                Self::COVER_FOR
            };
        }
        Self {
            steps,
            end,
            scrap_until: None,
        }
    }

    pub fn cover_only() -> Self {
        Self {
            steps: vec![Step {
                start: 0.0,
                scene: RoomScene::Cover,
            }],
            end: f64::INFINITY,
            scrap_until: None,
        }
    }

    pub fn scene(&self, t: f64) -> RoomScene {
        self.steps
            .iter()
            .rev()
            .find(|step| step.start <= t)
            .unwrap_or(&self.steps[0])
            .scene
    }

    pub fn next_change(&self, after: f64) -> f64 {
        self.steps
            .iter()
            .find(|step| step.start > after)
            .map(|step| step.start)
            .unwrap_or(f64::INFINITY)
    }

    pub fn scrap(&self, t: f64) -> f64 {
        self.scrap_until
            .map(|until| 1.0 - WordMotion::smooth(WordMotion::part(t, until - 0.5, 0.5)))
            .unwrap_or(0.0)
    }

    pub fn cover_wait(
        &self,
        t: f64,
        scene: RoomScene,
        is_auto: bool,
        sheet: Option<&LyricSheet>,
    ) -> Option<f64> {
        if t < 30.0 || self.end - t < 10.0 || (is_auto && self.next_change(t) - t < Self::FADE + Self::HOLD)
        {
            return None;
        }
        if scene != RoomScene::Words || sheet.is_none() {
            return Some(if scene == RoomScene::Collage { 30.0 } else { 45.0 });
        }
        let sheet = sheet.unwrap();
        if let Some(i) = sheet.last_begun(t) {
            if t < sheet.phrases[i].end() + 0.3 {
                return None;
            }
        }
        if sheet.next_start(t) - t >= Self::FADE + 0.4 {
            Some(45.0)
        } else {
            None
        }
    }
}

/// Keeps a new song's picture back for a moment while its lyrics are looked up.
#[derive(Clone, Debug, Default)]
pub struct WordsWait {
    content: Option<String>,
    waited: f64,
}

impl WordsWait {
    pub const LONGEST: f64 = 3.0;

    pub fn step(&mut self, wanted: &str, is_looking: bool, passed: f64) -> bool {
        if self.content.as_deref() != Some(wanted) {
            self.content = Some(wanted.to_string());
            self.waited = 0.0;
        } else {
            self.waited += passed;
        }
        is_looking && self.waited < Self::LONGEST
    }
}
