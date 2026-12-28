/// What the light and collage react to. Only ever numbers, never sound.
#[derive(Clone, Debug, PartialEq)]
pub struct SoundFrame {
    pub bands: [f32; 24],
    pub beat: f32,
    pub beats: i32,
    pub loudness: f32,
}

impl Default for SoundFrame {
    fn default() -> Self {
        Self {
            bands: [0.0; 24],
            beat: 0.0,
            beats: 0,
            loudness: -120.0,
        }
    }
}

impl SoundFrame {
    /// Made-up music at 92 beats a minute, for trying the app without Spotify.
    pub fn pretend(time: f64) -> Self {
        fn pulse(t: f64) -> f64 {
            (-4.2 * (t * 92.0 / 60.0).rem_euclid(1.0)).exp()
        }
        let kick = pulse(time);
        let hat = pulse(time * 2.0 + 0.35);
        let mut frame = Self::default();
        for band in 0..24 {
            let i = band as f64;
            let low = (-((i - 3.0) / 4.2).powi(2)).exp();
            let middle = (-((i - 11.0) / 4.5).powi(2)).exp();
            let high = (-((i - 19.0) / 3.6).powi(2)).exp();
            let voice = 0.5 + 0.5 * (i * 2.4 + time * 3.1).sin() * (i * 1.1 - time * 1.7).cos();
            frame.bands[band] =
                (low * kick + middle * (0.25 + 0.6 * voice) + high * hat * (0.35 + 0.5 * voice))
                    .clamp(0.0, 1.0) as f32;
        }
        frame.beat = kick as f32;
        frame.beats = (time * 92.0 / 60.0) as i32;
        frame.loudness = -14.0;
        frame
    }
}

/// Holds the beat back until you hear it. Bluetooth can be a fifth of a second behind.
#[derive(Clone, Debug, Default)]
pub struct SoundDelay {
    past: Vec<(f64, SoundFrame)>,
}

impl SoundDelay {
    /// Working out the beat and showing it already takes about this long.
    pub const ALREADY_LATE: f64 = 0.02;

    pub fn step(&mut self, frame: SoundFrame, time: f64, delay: f64) -> SoundFrame {
        let wait = (delay - Self::ALREADY_LATE).min(0.5);
        if wait <= 0.0 {
            self.past.clear();
            return frame;
        }
        if let Some((last_time, _)) = self.past.last() {
            if time - last_time > 0.25 || time < *last_time {
                self.past.clear();
            }
        }
        if self.past.last().map(|(t, _)| *t) != Some(time) {
            self.past.push((time, frame.clone()));
        }
        while self.past.len() > 1 && self.past[1].0 <= time - wait {
            self.past.remove(0);
        }
        if self.past[0].0 <= time - wait {
            self.past[0].1.clone()
        } else {
            SoundFrame {
                beats: self.past[0].1.beats,
                ..SoundFrame::default()
            }
        }
    }
}
