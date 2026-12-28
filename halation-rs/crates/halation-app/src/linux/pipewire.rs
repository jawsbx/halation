use crate::capture::{
    choose_linux_node, AudioCapture, AudioNode, CaptureError, CaptureKind, LINUX_BEAT_FALLBACK_NOTE,
};
use std::io::Read;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;

/// Captures Spotify through PipeWire. Falls back to the default sink monitor.
pub struct PipeWireCapture {
    node: u32,
    kind: CaptureKind,
    rate: f64,
    samples: Arc<Mutex<Vec<f32>>>,
    child: Option<std::process::Child>,
    reader: Option<thread::JoinHandle<()>>,
    stop: Arc<Mutex<bool>>,
}

pub fn open_pipewire_capture() -> Result<Box<dyn AudioCapture>, CaptureError> {
    let nodes = list_nodes();
    let (node, kind) = choose_linux_node(&nodes).ok_or(CaptureError {
        step: "no PipeWire node".into(),
    })?;
    Ok(Box::new(PipeWireCapture {
        node,
        kind,
        rate: 48000.0,
        samples: Arc::new(Mutex::new(Vec::new())),
        child: None,
        reader: None,
        stop: Arc::new(Mutex::new(false)),
    }))
}

impl AudioCapture for PipeWireCapture {
    fn start(&mut self) -> Result<(), CaptureError> {
        *self.stop.lock().unwrap() = false;
        let target = match self.kind {
            CaptureKind::SpotifyStream if self.node != 0 => self.node.to_string(),
            _ => "@DEFAULT_MONITOR@".to_string(),
        };
        // pw-record is PipeWire's recorder. Samples go to memory only.
        let mut child = Command::new("pw-record")
            .args([
                "--rate",
                "48000",
                "--channels",
                "1",
                "--format",
                "f32",
                "--target",
                &target,
                "-",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| CaptureError {
                step: "pw-record".into(),
            })?;
        let mut stdout = child.stdout.take().ok_or(CaptureError {
            step: "pw-record stdout".into(),
        })?;
        let samples = Arc::clone(&self.samples);
        let stop = Arc::clone(&self.stop);
        self.reader = Some(thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while !*stop.lock().unwrap() {
                match stdout.read(&mut buf) {
                    Ok(0) | Err(_) => break,
                    Ok(n) => {
                        let mut guard = samples.lock().unwrap();
                        for chunk in buf[..n].chunks_exact(4) {
                            guard.push(f32::from_le_bytes(chunk.try_into().unwrap()));
                        }
                        if guard.len() > 48000 {
                            let extra = guard.len() - 48000;
                            guard.drain(0..extra);
                        }
                    }
                }
            }
        }));
        self.child = Some(child);
        Ok(())
    }

    fn stop(&mut self) {
        *self.stop.lock().unwrap() = true;
        if let Some(mut child) = self.child.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
        if let Some(reader) = self.reader.take() {
            let _ = reader.join();
        }
    }

    fn take_samples(&mut self) -> Vec<f32> {
        std::mem::take(&mut *self.samples.lock().unwrap())
    }

    fn sample_rate(&self) -> f64 {
        self.rate
    }

    fn kind(&self) -> CaptureKind {
        self.kind
    }

    fn setup_note(&self) -> Option<&'static str> {
        if self.kind == CaptureKind::SinkMonitor {
            Some(LINUX_BEAT_FALLBACK_NOTE)
        } else {
            None
        }
    }
}

fn list_nodes() -> Vec<AudioNode> {
    match Command::new("pw-cli").args(["ls", "Node"]).output() {
        Ok(output) if output.status.success() => parse_pw_cli(&String::from_utf8_lossy(&output.stdout)),
        _ => fallback_nodes(),
    }
}

pub fn parse_pw_cli(text: &str) -> Vec<AudioNode> {
    let mut nodes = Vec::new();
    let mut current: Option<AudioNode> = None;
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("id ") {
            if let Some(node) = current.take() {
                nodes.push(node);
            }
            let id = rest
                .split(',')
                .next()
                .and_then(|part| part.trim().parse().ok())
                .unwrap_or(0);
            current = Some(AudioNode {
                id,
                name: String::new(),
                application: String::new(),
                media_class: String::new(),
            });
        } else if let Some(node) = current.as_mut() {
            if let Some(value) = prop(trimmed, "node.name") {
                node.name = value;
            } else if let Some(value) = prop(trimmed, "application.name") {
                node.application = value;
            } else if let Some(value) = prop(trimmed, "media.class") {
                node.media_class = value;
            }
        }
    }
    if let Some(node) = current {
        nodes.push(node);
    }
    if nodes.is_empty() {
        fallback_nodes()
    } else {
        nodes
    }
}

fn prop(line: &str, key: &str) -> Option<String> {
    let needle = format!("{key} = \"");
    let start = line.find(&needle)? + needle.len();
    let end = line[start..].find('"')?;
    Some(line[start..start + end].to_string())
}

fn fallback_nodes() -> Vec<AudioNode> {
    vec![AudioNode {
        id: 0,
        name: "default-monitor".into(),
        application: String::new(),
        media_class: "Audio/Sink".into(),
    }]
}
