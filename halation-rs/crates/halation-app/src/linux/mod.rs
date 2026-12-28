mod mpris;
mod pipewire;

pub use mpris::{read_spotify, send_spotify};
pub use pipewire::open_pipewire_capture;
