# Halation (Rust)

Cross-platform Halation app for macOS and Linux. It follows the song playing in the Spotify desktop app and draws the room: edge light, torn cover print, lyrics, and scenes.

The Swift Mac app in [`../Halation/`](../Halation/) stays the current Mac build. Linux uses this Rust app.

## What you need

- Rust 1.83 or newer
- The Spotify desktop app, open and playing. There is no API key or sign-in.
- A display and a working graphics driver (Vulkan on Linux, Metal on macOS)

On Linux, Halation reads Spotify over MPRIS. For the beat it listens to Spotify's PipeWire stream when that stream can be identified. If it cannot, it listens to the default output and says so. Other apps on that output can affect the beat. The light still laps when beat capture is off.

On macOS, Halation reads Spotify with Apple Events and hears Spotify with a Core Audio process tap. macOS asks for permission to control Spotify and to hear its sound. No sound is recorded.

## Build and run

From the repository root:

```bash
cd halation-rs
cargo test
cargo build --release
```

Linux:

```bash
./target/release/halation
```

macOS:

```bash
./target/release/halation
```

For development without Spotify, use the pretend songs, covers, and lyrics already in [`../Halation/Spotify/`](../Halation/Spotify/):

```bash
cargo run -p halation-app -- --fake
```

`HALATION_FAKE=1` does the same thing.

## Room controls

| Key | Action |
| --- | --- |
| Space | Play or pause |
| Left / Right | Previous or next song |
| 1 / 2 / 3 | Cover, Words, or Collage |
| 0 | Scenes change by themselves |
| T | Tune |
| Escape | Close Tune, then leave full screen |

In Tune, L cycles the light, Y cycles Rise, Pop, and Sweep, D picks the next display, and W switches full screen and window.

## Phase 1 limits

This build is the room itself: Spotify follow, the song clock, album-colour light, the torn print, lyrics, and scenes.

Still later:

- Wallpaper under icons
- macOS menu bar and Linux tray
- On-device cut-outs, faces, and cover lettering. Until then the room uses the torn print and album colour.
- A brighter light core on displays that can go past normal white
- Replacing the Swift Mac app

Lyrics and other covers use the network: song details go to [LRCLIB](https://lrclib.net), and album details go to [MusicBrainz](https://musicbrainz.org) and the [Cover Art Archive](https://coverartarchive.org). Settings can turn those lookups off.

## Layout

| Crate | Role |
| --- | --- |
| [`crates/halation-core`](crates/halation-core/) | Portable clock, lyrics, scenes, colour, and beat math |
| [`crates/halation-app`](crates/halation-app/) | Window, wgpu renderer, HTTP, settings, and OS adapters |

Settings and caches:

- Linux: `~/.config/halation` and `~/.cache/halation`
- macOS: `~/Library/Application Support/Halation` and `~/Library/Caches/Halation`
