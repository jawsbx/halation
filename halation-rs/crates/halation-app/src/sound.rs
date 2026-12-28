use crate::capture::{open_capture, AudioCapture};
use halation_core::{Beat, BeatFinder, SoundFrame};
use rustfft::{num_complex::Complex, FftPlanner};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SoundState {
    Off,
    Starting,
    Hearing,
    Silent,
    Failed,
}

/// Turns sound into 24 levels and a beat. Keeps only the last 2,048 samples, in memory.
pub struct SoundAnalyzer {
    pub frame: SoundFrame,
    pub time: f64,
    pub beats: i32,
    pub strong_beats: Vec<f64>,
    pub beat_times: Vec<f64>,
    rate: f64,
    hop: usize,
    beat_finder: BeatFinder,
    history: Vec<f32>,
    pending: Vec<f32>,
    heard: usize,
    long_window: Vec<f32>,
    short_window: Vec<f32>,
    edges: Vec<usize>,
    peaks: [f32; 24],
    skip: usize,
    filter: Vec<f32>,
    tail: Vec<f32>,
    long_fft: std::sync::Arc<dyn rustfft::Fft<f32>>,
    short_fft: std::sync::Arc<dyn rustfft::Fft<f32>>,
}

impl SoundAnalyzer {
    pub fn new(output_rate: f64) -> Self {
        let skip = if output_rate > 64000.0 {
            2.max((output_rate / 48000.0).round() as usize)
        } else {
            1
        };
        let rate = output_rate / skip as f64;
        let step = rate / 2048.0;
        let mut edges = vec![1.max((40.0 / step).round() as usize)];
        for i in 1..=24 {
            let next = (40.0 * 350f64.powf(i as f64 / 24.0) / step).round() as usize;
            edges.push(next.max(edges[i - 1] + 1));
        }
        let edges = edges.into_iter().map(|edge| edge.min(1023)).collect();
        let mut planner = FftPlanner::new();
        Self {
            frame: SoundFrame::default(),
            time: 0.0,
            beats: 0,
            strong_beats: Vec::new(),
            beat_times: Vec::new(),
            rate,
            hop: 512,
            beat_finder: BeatFinder::new(),
            history: vec![0.0; 2048],
            pending: Vec::new(),
            heard: 0,
            long_window: hann(2048),
            short_window: hann(1024),
            edges,
            peaks: [-60.0; 24],
            skip,
            filter: if skip == 1 { Vec::new() } else { low_pass(skip) },
            tail: Vec::new(),
            long_fft: planner.plan_fft_forward(2048),
            short_fft: planner.plan_fft_forward(1024),
        }
    }

    pub fn feed(&mut self, samples: &[f32]) {
        if self.skip == 1 {
            self.pending.extend_from_slice(samples);
        } else {
            let slowed = self.slowed(samples);
            self.pending.extend(slowed);
        }
        while self.pending.len() >= self.hop {
            self.history.drain(0..self.hop);
            self.history.extend_from_slice(&self.pending[..self.hop]);
            self.pending.drain(0..self.hop);
            self.heard += self.hop;
            self.step();
        }
    }

    fn step(&mut self) {
        self.time = self.heard as f64 / self.rate;
        let passed = (self.hop as f64 / self.rate) as f32;
        let recent = self.history[1024..].to_vec();
        let mean_square = recent.iter().map(|s| s * s).sum::<f32>() / recent.len() as f32;
        self.frame.loudness = 10.0 * (mean_square + 1e-12).log10();

        let long_power = power(&self.history, &self.long_window, self.long_fft.as_ref());
        for band in 0..24 {
            let low = self.edges[band];
            let high = (low + 1).max(self.edges[band + 1]);
            let slice = &long_power[low.min(long_power.len())..high.min(long_power.len())];
            let mean = if slice.is_empty() {
                0.0
            } else {
                slice.iter().sum::<f32>() / slice.len() as f32
            };
            let level = 10.0 * (mean + 1e-13).log10();
            self.peaks[band] = level.max(self.peaks[band] - passed * 3.0).max(-88.0);
            let target = if self.frame.loudness < -75.0 {
                0.0
            } else {
                ((level - self.peaks[band] + 26.0) / 26.0).clamp(0.0, 1.0)
            };
            let tau = if target > self.frame.bands[band] {
                0.010
            } else {
                0.180
            };
            self.frame.bands[band] += (target - self.frame.bands[band]) * (1.0 - (-passed / tau).exp());
        }

        let short = power(&recent, &self.short_window, self.short_fft.as_ref());
        let bands: Vec<f32> = BeatFinder::BINS
            .iter()
            .map(|range| {
                let slice = &short[range.start.min(short.len())..range.end.min(short.len())];
                let mean = if slice.is_empty() {
                    0.0
                } else {
                    slice.iter().sum::<f32>() / slice.len() as f32
                };
                10.0 * (mean + 1e-11).log10()
            })
            .collect();
        let beat = self
            .beat_finder
            .step(&bands, self.frame.loudness, self.time);
        match beat {
            Beat::Strong => self.frame.beat = 1.0,
            Beat::Soft => self.frame.beat = self.frame.beat.max(0.35),
            Beat::None => {
                self.frame.beat *= (-passed / 0.155).exp();
                return;
            }
        }
        self.beats += 1;
        self.frame.beats = self.beats;
        self.beat_times.push(self.time);
        if self.beat_times.len() > 200 {
            self.beat_times.remove(0);
        }
        if beat == Beat::Strong {
            self.strong_beats.push(self.time);
            if self.strong_beats.len() > 200 {
                self.strong_beats.remove(0);
            }
        }
    }

    fn slowed(&mut self, samples: &[f32]) -> Vec<f32> {
        self.tail.extend_from_slice(samples);
        if self.tail.len() < self.filter.len() {
            return Vec::new();
        }
        let count = (self.tail.len() - self.filter.len()) / self.skip + 1;
        let mut result = vec![0.0; count];
        for (i, out) in result.iter_mut().enumerate() {
            let start = i * self.skip;
            *out = self.filter
                .iter()
                .enumerate()
                .map(|(j, tap)| self.tail[start + j] * tap)
                .sum();
        }
        self.tail.drain(0..count * self.skip);
        result
    }
}

fn hann(count: usize) -> Vec<f32> {
    (0..count)
        .map(|i| {
            let hann = 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / (count - 1) as f32).cos();
            hann
        })
        .collect()
}

fn power(samples: &[f32], window: &[f32], fft: &dyn rustfft::Fft<f32>) -> Vec<f32> {
    let count = samples.len();
    let mut buffer: Vec<Complex<f32>> = samples
        .iter()
        .zip(window)
        .map(|(sample, weight)| Complex::new(sample * weight, 0.0))
        .collect();
    fft.process(&mut buffer);
    let scale = 1.0 / (count * count) as f32;
    buffer[..count / 2]
        .iter()
        .map(|bin| (bin.re * bin.re + bin.im * bin.im) * scale)
        .collect()
}

fn low_pass(skip: usize) -> Vec<f32> {
    let count = 32 * skip + 1;
    let middle = (count - 1) as f64 / 2.0;
    let cutoff = 0.45 / skip as f64;
    let mut shape: Vec<f32> = (0..count)
        .map(|n| {
            let x = n as f64 - middle;
            let wave = if x == 0.0 {
                2.0 * cutoff
            } else {
                (2.0 * std::f64::consts::PI * cutoff * x).sin() / (std::f64::consts::PI * x)
            };
            (wave * (0.54 - 0.46 * (2.0 * std::f64::consts::PI * n as f64 / (count - 1) as f64).cos()))
                as f32
        })
        .collect();
    let sum: f32 = shape.iter().sum();
    for tap in &mut shape {
        *tap /= sum;
    }
    shape
}

/// Listens while Spotify plays and keeps the latest levels. Never saves or sends sound.
pub struct SoundTap {
    shared: Arc<Mutex<Shared>>,
    stop: Arc<Mutex<bool>>,
}

struct Shared {
    frame: SoundFrame,
    state: SoundState,
    playing: bool,
    setup_note: Option<&'static str>,
}

impl SoundTap {
    pub fn new() -> Self {
        Self {
            shared: Arc::new(Mutex::new(Shared {
                frame: SoundFrame::default(),
                state: SoundState::Off,
                playing: false,
                setup_note: None,
            })),
            stop: Arc::new(Mutex::new(true)),
        }
    }

    pub fn frame(&self) -> SoundFrame {
        self.shared.lock().unwrap().frame.clone()
    }

    pub fn state(&self) -> SoundState {
        self.shared.lock().unwrap().state
    }

    pub fn setup_note(&self) -> Option<&'static str> {
        self.shared.lock().unwrap().setup_note
    }

    pub fn set_playing(&self, playing: bool) {
        self.shared.lock().unwrap().playing = playing;
    }

    pub fn start(&self) {
        *self.stop.lock().unwrap() = false;
        let shared = Arc::clone(&self.shared);
        let stop = Arc::clone(&self.stop);
        thread::spawn(move || run(shared, stop));
    }

    pub fn stop(&self) {
        *self.stop.lock().unwrap() = true;
    }
}

impl Default for SoundTap {
    fn default() -> Self {
        Self::new()
    }
}

fn run(shared: Arc<Mutex<Shared>>, stop: Arc<Mutex<bool>>) {
    let mut capture: Option<Box<dyn AudioCapture>> = None;
    let mut analyzer: Option<SoundAnalyzer> = None;
    let mut last_sound = Instant::now();
    while !*stop.lock().unwrap() {
        let playing = shared.lock().unwrap().playing;
        if playing && capture.is_none() {
            shared.lock().unwrap().state = SoundState::Starting;
            match open_capture() {
                Ok(mut next) => {
                    if next.start().is_ok() {
                        analyzer = Some(SoundAnalyzer::new(next.sample_rate()));
                        shared.lock().unwrap().setup_note = next.setup_note();
                        capture = Some(next);
                    } else {
                        shared.lock().unwrap().state = SoundState::Failed;
                    }
                }
                Err(_) => shared.lock().unwrap().state = SoundState::Failed,
            }
        }
        if !playing {
            if let Some(mut open) = capture.take() {
                open.stop();
            }
            analyzer = None;
            let mut guard = shared.lock().unwrap();
            guard.state = SoundState::Off;
            fade(&mut guard.frame);
        } else if let (Some(open), Some(analyzer)) = (capture.as_mut(), analyzer.as_mut()) {
            let samples = open.take_samples();
            if samples.iter().any(|sample| *sample != 0.0) {
                last_sound = Instant::now();
                shared.lock().unwrap().state = SoundState::Hearing;
            } else if last_sound.elapsed() > Duration::from_secs(4) {
                shared.lock().unwrap().state = SoundState::Silent;
            }
            if !samples.is_empty() {
                analyzer.feed(&samples);
            }
            shared.lock().unwrap().frame = analyzer.frame.clone();
        }
        thread::sleep(Duration::from_millis(10));
    }
    if let Some(mut open) = capture {
        open.stop();
    }
}

fn fade(frame: &mut SoundFrame) {
    if frame.beat > 0.001 || frame.bands.iter().any(|band| *band > 0.001) {
        frame.beat *= 0.94;
        for band in &mut frame.bands {
            *band *= 0.94;
        }
    }
}
