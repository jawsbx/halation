# System overview

```
 Spotify app ──song, position──▶ Spotify link ──┐
      │                                         ├──▶ Song clock ──┐
      │                          Lyrics ◀───────┤                 │
      │                          (LRCLIB,       │                 ▼
      │                           saved copy)   ├──▶ Colour ──▶ Scene ──▶ Drawing
      │                                         │               director   light
      └──────audio───▶ Sound ──beat, 24 bands───┴────────────────▲         cover
                                                                           words
```

## Parts

| Part | Owns | Must not |
| --- | --- | --- |
| `SpotifyLink` | Reading state, sending play controls | Know about visuals |
| `SoundTap` | Spotify's audio → beat level and 24 bands | Save or send audio |
| `SongClock` | One smooth song position | Be bypassed. Every visual reads time from here |
| `LyricsStore` | Finding, choosing, saving and timing lyrics | Block a song from starting |
| `CoverStore` | Downloading covers, finding alternates, cutting out the subject and picking the album colour | Block a song from starting |
| `SceneDirector` | Current scene and the dissolve between scenes | Draw anything |
| `RoomRenderer` | Light and collage (Metal) | Fetch data |
| `WordsView` | Lyrics (SwiftUI text drawing) | Decide timing |
| `Settings` | Tune panel values, per-song lyric nudges | Hold account data |

## Threads

- **Audio thread:** copies samples only. No waiting, memory allocation or file work.
- **Analysis:** runs about 90 times a second and publishes the latest values.
- **Drawing:** asks each part for its latest value once per frame. It never waits.
- **Everything else** (Spotify, downloads, files): background tasks.

If any part is late, drawing carries on with the last known value.

## Project layout

```
Halation/
  App/         window, menus, permissions, settings
  Spotify/     SpotifyLink and a fake version for testing
  Sound/       SoundTap, band and beat analysis
  Lyrics/      LRCLIB client, timing, line splitting
  Cover/       download, alternates, saved copies, cut-outs, colour picking
  Scenes/      SongClock, SceneDirector
  Drawing/     Metal light and collage, WordsView
  Resources/   Figtree font, paper and chalk textures
  Tests/       recorded fixtures and unit tests
```

## Why these choices

| Choice | Alternative | Reason |
| --- | --- | --- |
| Metal for light and cover | SwiftUI effects | Large blurs on a full screen are expensive. Metal blurs a very small copy of the glow instead |
| SwiftUI text drawing for words | Metal text | macOS handles fonts, ligatures and languages for us. Switch to Metal if step 7 misses its frame target |
| Tap Spotify only | Tap all system audio | Notification sounds and calls won't flash the room |
| Apple's Vision framework for cut-outs and cover lettering | An online background remover | Runs on your Mac, free, and nothing leaves it |
| Fake Spotify link from day one | Always test with Spotify | Repeatable tests, and design work without playing music |
