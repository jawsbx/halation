/// Copies samples only. Nothing is saved.
pub trait AudioCapture: Send {
    fn start(&mut self) -> Result<(), CaptureError>;
    fn stop(&mut self);
    fn take_samples(&mut self) -> Vec<f32>;
    fn sample_rate(&self) -> f64;
    fn kind(&self) -> CaptureKind;
    fn setup_note(&self) -> Option<&'static str> {
        None
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CaptureKind {
    SpotifyProcess,
    SpotifyStream,
    SinkMonitor,
}

#[derive(Debug)]
pub struct CaptureError {
    pub step: String,
}

impl std::fmt::Display for CaptureError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "couldn't listen: {}", self.step)
    }
}

impl std::error::Error for CaptureError {}

/// Shown in setup when Linux cannot hear Spotify's own stream.
pub const LINUX_BEAT_FALLBACK_NOTE: &str =
    "Halation is listening to the default output because Spotify's own stream could not be identified. Other apps on that output can affect the beat. The light still laps when beat capture is off.";

pub fn open_capture() -> Result<Box<dyn AudioCapture>, CaptureError> {
    #[cfg(target_os = "macos")]
    {
        crate::macos::open_process_tap()
    }
    #[cfg(target_os = "linux")]
    {
        crate::linux::open_pipewire_capture()
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    {
        Err(CaptureError {
            step: "unsupported platform".into(),
        })
    }
}

/// A node PipeWire might offer. Used to pick Spotify, then the default monitor.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AudioNode {
    pub id: u32,
    pub name: String,
    pub application: String,
    pub media_class: String,
}

/// Prefer a Spotify playback stream. Otherwise use the default sink monitor.
pub fn choose_linux_node(nodes: &[AudioNode]) -> Option<(u32, CaptureKind)> {
    if let Some(node) = nodes.iter().find(|node| is_spotify(node) && is_playback(node)) {
        return Some((node.id, CaptureKind::SpotifyStream));
    }
    nodes
        .iter()
        .find(|node| node.media_class == "Audio/Sink" || node.name.contains("monitor"))
        .map(|node| (node.id, CaptureKind::SinkMonitor))
}

fn is_spotify(node: &AudioNode) -> bool {
    let hay = format!("{} {}", node.name, node.application).to_ascii_lowercase();
    hay.contains("spotify")
}

fn is_playback(node: &AudioNode) -> bool {
    node.media_class.contains("Stream/Output/Audio") || node.media_class.contains("Audio/Sink")
}
