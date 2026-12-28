mod apple_events;
mod process_tap;

pub use apple_events::{read_spotify, send_spotify};
pub use process_tap::open_process_tap;
