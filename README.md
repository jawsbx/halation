# Halation

A full-screen music room. It follows the song playing in the Spotify app and turns it into light, a cover print, and animated lyrics.

There are two apps. The Swift app in [`Halation/`](Halation/) is the current Mac build. The Rust app in [`halation-rs/`](halation-rs/) is the cross-platform build. Linux uses the Rust app.

"Halation" is the film term for light bleeding around a bright edge.

![Cover scene: the album art as a torn-paper collage beside the song title](01-design/frames/2-CoverLands.jpg)

| Words | Collage |
| --- | --- |
| ![A held note glowing in the album's colour](01-design/frames/5-HeldNote.jpg) | ![The cover cut out and drawn on with chalk](01-design/frames/6-Collage.jpg) |

These are design frames. The album, artist and lyrics in them are invented.

## What it does

The Swift Mac app does the full room below. The Rust app currently draws the light, the torn print, lyrics, and scenes. Cut-outs, wallpaper, and the menu bar are still Mac-only.

- **Light:** a glow travels around the edge of the screen once per song and pulses with the beat. Its colour comes from the album cover.
- **Cover:** the art is torn, cut out and outlined on your Mac. Other covers of the same album fade in when they exist.
- **Words:** lyrics rise into focus as they're sung, when synced lyrics are available.
- **Wallpaper:** it can run as your desktop background, behind your icons and windows, with controls in the menu bar.
- **Scenes:** the room moves between cover, words and collage by itself, or you can choose one.

It's a personal project, tested on one MacBook Pro (M3 Pro) and one external monitor.

## Build the Mac app

The Swift app is the current Mac build. You need macOS 26, Xcode 27 and the Spotify Mac app. There's no API key or sign-in.

```bash
xcodebuild -project Halation/Halation.xcodeproj -scheme Halation -configuration Release -derivedDataPath build build
```

```bash
open build/Build/Products/Release/Halation.app
```

macOS asks for two permissions: controlling Spotify, and hearing its sound for the beat. No sound is recorded. macOS may ask again after a rebuild, because the app isn't signed with a developer certificate.

## Build the Rust app

Linux uses the Rust app. It also builds on macOS, beside the Swift app. You need Rust 1.83 or newer and the Spotify desktop app. Build commands, Linux notes, and the phase 1 limits are in [`halation-rs/README.md`](halation-rs/README.md).

```bash
cd halation-rs
cargo build --release
./target/release/halation
```

Phase 1 of the Rust app draws the room: light, torn cover print, lyrics, and scenes. Wallpaper, the menu bar or tray, and on-device cut-outs stay with the Swift Mac app for now.

## What leaves your computer

Song and album details go to [LRCLIB](https://lrclib.net) for lyrics, and to [MusicBrainz](https://musicbrainz.org) and the [Cover Art Archive](https://coverartarchive.org) for other covers. You can turn both off. The full list is in [permissions and privacy](02-architecture/permissions-and-privacy.md).

## Known limits

- It uses about 20% of one processor core on covers and up to about 40% during nonstop singing. That's above the original 10% target, and was accepted to keep the motion smooth.
- Lyrics depend on what LRCLIB has, so some songs show only the cover.
- Bluetooth headphones and an evening-long run haven't been tested yet.

## How it was made

The project was designed and built in steps with Claude Code, and the working notes are here too. They're written to the project's owner, so "you" in them means the owner.

| Folder | What's in it |
| --- | --- |
| [00-brief](00-brief/) | [Design brief](00-brief/design-brief.md), research, [decisions](00-brief/decisions.md) |
| [01-design](01-design/) | Colour, type, layout, motion, screen copy, design frames |
| [02-architecture](02-architecture/) | How the parts fit together, data and timing, permissions |
| [03-build](03-build/) | The build steps, with checks and measurements |
| [04-quality](04-quality/) | Test plan |
| [05-sound-test](05-sound-test/) | A small app that proved Halation could follow Spotify's sound |
| [Halation](Halation/) | The Swift Mac app and its tests |
| [halation-rs](halation-rs/) | The cross-platform Rust app |

## Credits

The typeface is [Figtree](https://github.com/erikdkennedy/figtree), under the [SIL Open Font License](Halation/Resources/Figtree-OFL.txt).

Halation isn't affiliated with or endorsed by Spotify.
