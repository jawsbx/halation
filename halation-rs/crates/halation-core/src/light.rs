#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LightMode {
    Lap,
    Drift,
    Still,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LightColor {
    pub red: f32,
    pub green: f32,
    pub blue: f32,
}

impl LightColor {
    pub fn from_hex(hex: i32) -> Self {
        Self {
            red: ((hex >> 16) & 255) as f32 / 255.0,
            green: ((hex >> 8) & 255) as f32 / 255.0,
            blue: (hex & 255) as f32 / 255.0,
        }
    }

    pub const UNKNOWN: Self = Self {
        red: 0xDF as f32 / 255.0,
        green: 0xE5 as f32 / 255.0,
        blue: 0xF5 as f32 / 255.0,
    };
    pub const NOTHING_PLAYING: Self = Self {
        red: 0x4C as f32 / 255.0,
        green: 0x6C as f32 / 255.0,
        blue: 0xD1 as f32 / 255.0,
    };

    pub fn eased(self, goal: Self, part: f64) -> Self {
        let p = part as f32;
        let out = Self {
            red: self.red + (goal.red - self.red) * p,
            green: self.green + (goal.green - self.green) * p,
            blue: self.blue + (goal.blue - self.blue) * p,
        };
        if (goal.red - out.red)
            .abs()
            .max((goal.green - out.green).abs())
            .max((goal.blue - out.blue).abs())
            < 0.003
        {
            goal
        } else {
            out
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LightLook {
    pub head: f32,
    pub reach: f32,
    pub trail: f32,
    pub is_still: bool,
    pub beat: f32,
    pub strength: f32,
    pub spill: f32,
    pub color: LightColor,
}

impl Default for LightLook {
    fn default() -> Self {
        Self {
            head: 0.0,
            reach: 0.0,
            trail: 1.0,
            is_still: false,
            beat: 0.0,
            strength: 0.0,
            spill: 1.0,
            color: LightColor::UNKNOWN,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum LightWhat {
    Nothing,
    Song(String),
}

#[derive(Clone, Debug)]
pub struct LightInput {
    pub what: LightWhat,
    pub position: f64,
    pub length: f64,
    pub is_playing: bool,
    pub beat: f32,
    pub mode: LightMode,
    pub color: Option<LightColor>,
    pub reduces_motion: bool,
}

impl Default for LightInput {
    fn default() -> Self {
        Self {
            what: LightWhat::Nothing,
            position: 0.0,
            length: 0.0,
            is_playing: false,
            beat: 0.0,
            mode: LightMode::Lap,
            color: None,
            reduces_motion: false,
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct EdgeLight {
    shown: Option<Shown>,
    tint: LightColor,
    lap: i32,
    fade: f64,
    fade_rate: f64,
    rest: f64,
    rest_step: f64,
    progress: f64,
    was_current: bool,
    last: Option<(LightWhat, f64)>,
    slide: Option<Slide>,
    drift: f64,
}

#[derive(Clone, Debug, PartialEq)]
struct Shown {
    what: LightWhat,
    lap: i32,
    mode: LightMode,
}

#[derive(Clone, Copy, Debug)]
struct Slide {
    reach: f64,
    turn: f64,
    time: f64,
}

impl Default for LightColor {
    fn default() -> Self {
        Self::UNKNOWN
    }
}

impl EdgeLight {
    pub const SLIDE_TIME: f64 = 0.4;
    pub const RESTING_STRENGTH: f64 = 0.55;
    pub const FADE_SPEED: f64 = 4.0;

    pub fn new() -> Self {
        Self {
            rest: 1.0,
            rest_step: 1.0,
            tint: LightColor::UNKNOWN,
            ..Self::default()
        }
    }

    pub fn step(&mut self, input: &LightInput, passed: f64) -> LightLook {
        let target = if input.length > 0.0 {
            (input.position / input.length).clamp(0.0, 1.0)
        } else {
            0.0
        };
        self.notice_repeat(input);
        let mode = if input.what == LightWhat::Nothing {
            LightMode::Still
        } else if input.mode == LightMode::Lap && input.length <= 0.0 {
            LightMode::Drift
        } else {
            input.mode
        };
        let wanted = Shown {
            what: input.what.clone(),
            lap: self.lap,
            mode,
        };
        if self.shown.is_none() {
            self.shown = Some(wanted.clone());
            self.tint = input.color.unwrap_or(LightColor::UNKNOWN);
            self.was_current = false;
            self.progress = target;
        }
        if self.shown.as_ref() != Some(&wanted) && self.fade < 0.02 {
            self.shown = Some(wanted.clone());
            self.tint = input.color.unwrap_or(LightColor::UNKNOWN);
            self.fade = 0.0;
            self.fade_rate = 0.0;
            self.slide = None;
            self.progress = target;
            self.was_current = true;
        }
        let is_current = self.shown.as_ref() == Some(&wanted);
        if is_current {
            if let Some(color) = input.color {
                self.tint = self.tint.eased(color, 1.0 - (-passed * 3.5).exp());
            }
        }
        self.spring(if is_current { 1.0 } else { 0.0 }, passed);

        let rest_speed = 1.0 - (-passed * 6.0).exp();
        let is_resting = !input.is_playing && input.what != LightWhat::Nothing;
        self.rest_step += ((if is_resting { 1.0 } else { 0.0 }) - self.rest_step) * rest_speed;
        self.rest += (self.rest_step - self.rest) * rest_speed;
        if (self.rest - if is_resting { 1.0 } else { 0.0 }).abs() < 0.0005 {
            self.rest = if is_resting { 1.0 } else { 0.0 };
            self.rest_step = self.rest;
        }

        if is_current {
            let expected =
                self.progress + if input.is_playing && input.length > 0.0 { passed / input.length } else { 0.0 };
            if !self.was_current || (target - expected).abs() * input.length > 0.75 {
                self.start_slide(target);
            }
            self.progress = target;
        }
        self.was_current = is_current;
        self.drift = (self.drift + passed * 0.09 * (1.0 - self.rest)).rem_euclid(1.0);

        let mut head = self.progress;
        let mut reach = self.progress;
        if let Some(mut slide) = self.slide {
            slide.time += passed;
            let part = (slide.time / Self::SLIDE_TIME).min(1.0);
            let eased = part * part * (3.0 - 2.0 * part);
            head = self.progress - slide.turn * (1.0 - eased);
            reach = slide.reach + (self.progress - slide.reach) * eased;
            self.slide = if part < 1.0 { Some(slide) } else { None };
        }
        let showing = self.shown.as_ref().map(|s| s.mode).unwrap_or(LightMode::Still);
        if showing == LightMode::Drift {
            head = self.drift;
            reach = 1.0;
        }
        let mut look = LightLook::default();
        look.head = (head - head.floor()) as f32;
        if head == 1.0 {
            look.head = 1.0;
        }
        look.reach = reach as f32;
        look.trail = if showing == LightMode::Lap { 1.0 } else { 0.0 };
        look.is_still = showing == LightMode::Still;
        look.beat = if input.reduces_motion {
            0.0
        } else {
            input.beat * (1.0 - self.rest) as f32
        };
        let is_empty = self.shown.as_ref().map(|s| s.what == LightWhat::Nothing).unwrap_or(true);
        look.strength = (self.fade
            * if is_empty {
                0.45
            } else {
                1.0 - (1.0 - Self::RESTING_STRENGTH) * self.rest
            }) as f32;
        look.spill = if is_empty { 0.6 } else { 1.0 };
        look.color = self.tint;
        look
    }

    fn notice_repeat(&mut self, input: &LightInput) {
        if let Some((what, position)) = &self.last {
            if what == &input.what
                && input.length > 10.0
                && *position > input.length - 3.0
                && input.position < 3.0
            {
                self.lap += 1;
            }
        }
        self.last = Some((input.what.clone(), input.position));
    }

    fn start_slide(&mut self, target: f64) {
        let mut turn = target - self.progress;
        turn -= turn.round();
        if turn == -0.5 {
            turn = 0.5;
        }
        self.slide = Some(Slide {
            reach: self.progress,
            turn,
            time: 0.0,
        });
    }

    fn spring(&mut self, goal: f64, passed: f64) {
        let steps = ((passed / 0.01).ceil() as i32).max(1);
        let h = passed / steps as f64;
        let w = Self::FADE_SPEED;
        for _ in 0..steps.min(200) {
            self.fade_rate += (w * w * (goal - self.fade) - 2.0 * w * self.fade_rate) * h;
            self.fade += self.fade_rate * h;
        }
        self.fade = self.fade.clamp(0.0, 1.0);
        if (goal - self.fade).abs() < 0.0005 && self.fade_rate.abs() < 0.005 {
            self.fade = goal;
            self.fade_rate = 0.0;
        }
    }
}
