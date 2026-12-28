/// Finds beats from sudden rises in the low end, with a little help from the rest.
#[derive(Clone, Debug, Default)]
pub struct BeatFinder {
    recent: Vec<[f32; 5]>,
    rises: Vec<f32>,
    last_beat: f64,
    last_strong: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Beat {
    None,
    Soft,
    Strong,
}

impl BeatFinder {
    pub const BAND_COUNT: usize = 5;
    /// Where the five bands sit in a 1,024-sample analysis. About 47 Hz a step, with no overlaps.
    pub const BINS: [std::ops::Range<usize>; 5] = [1..2, 2..3, 3..5, 5..9, 38..107];
    const WEIGHTS: [f32; 5] = [1.0, 1.0, 0.8, 0.5, 0.35];

    pub fn new() -> Self {
        Self {
            recent: Vec::new(),
            rises: Vec::new(),
            last_beat: -9.0,
            last_strong: -9.0,
        }
    }

    /// `bands` and `loudness` are in decibels, `time` in seconds of sound heard.
    pub fn step(&mut self, bands: &[f32], loudness: f32, time: f64) -> Beat {
        let mut rise = 0.0;
        if self.recent.len() == 5 {
            for i in 0..Self::BAND_COUNT {
                // Compare with the loudest moment of the last 50 ms. A dip and recovery isn't a beat.
                let before = self
                    .recent
                    .iter()
                    .map(|frame| frame[i])
                    .fold(f32::NEG_INFINITY, f32::max);
                let presence = ((bands[i] - (loudness - 42.0)) / 20.0).clamp(0.0, 1.0);
                rise += Self::WEIGHTS[i] * presence * (bands[i] - before).clamp(0.0, 24.0);
            }
        }
        let mut frame = [0.0; 5];
        for (i, slot) in frame.iter_mut().enumerate() {
            *slot = bands.get(i).copied().unwrap_or(0.0);
        }
        self.recent.push(frame);
        if self.recent.len() > 5 {
            self.recent.remove(0);
        }
        let result = self.decide(rise, loudness, time);
        self.rises.push(rise);
        if self.rises.len() > 140 {
            self.rises.remove(0);
        }
        result
    }

    fn decide(&mut self, rise: f32, loudness: f32, time: f64) -> Beat {
        if loudness <= -70.0 || self.rises.len() <= 40 || time - self.last_beat <= 0.18 {
            return Beat::None;
        }
        let n = self.rises.len() as f32;
        let mean = self.rises.iter().sum::<f32>() / n;
        let mean_square = self.rises.iter().map(|v| v * v).sum::<f32>() / n;
        let spread = (mean_square - mean * mean).max(0.0).sqrt();
        if rise <= 7.0_f32.max(mean + 1.7 * spread) {
            return Beat::None;
        }
        self.last_beat = time;
        // Never more than three strong pulses a second, for people sensitive to flashing.
        if time - self.last_strong < 1.0 / 3.0 {
            return Beat::Soft;
        }
        self.last_strong = time;
        Beat::Strong
    }
}
