/// How often the room is drawn.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pace {
    Full,
    Calm,
    Still,
}

impl Pace {
    pub fn rate(self, most: f64) -> f64 {
        let goal = match self {
            Self::Full => most,
            Self::Calm => 60.0,
            Self::Still => 30.0,
        };
        most / (most / goal - 0.01).ceil().max(1.0)
    }

    pub fn pick(
        words_move: bool,
        since_beat: f64,
        is_fading: bool,
        unchanged: f64,
        hears: bool,
        quiet: f64,
    ) -> Self {
        if unchanged > 1.0 {
            return Self::Still;
        }
        if words_move || since_beat < 1.0 || is_fading {
            return Self::Full;
        }
        if hears && quiet > 3.0 {
            Self::Still
        } else {
            Self::Calm
        }
    }
}

/// Formats a song position as m:ss or h:mm:ss.
pub fn time_text(seconds: f64) -> String {
    let whole = seconds.max(0.0) as i32;
    let h = whole / 3600;
    let m = whole / 60 % 60;
    let s = whole % 60;
    if h > 0 {
        format!("{h}:{m:02}:{s:02}")
    } else {
        format!("{m}:{s:02}")
    }
}
