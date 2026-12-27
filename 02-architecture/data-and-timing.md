# Data and timing

## Shapes

```swift
struct NowPlaying: Equatable {
    var id: String            // "spotify:track:…", "spotify:ad:…", "spotify:episode:…"
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var length: TimeInterval  // seconds, converted on arrival
    var coverURL: URL?
    var state: PlayState      // playing, paused, stopped
    var position: TimeInterval
    var readAt: TimeInterval  // Mac clock time of this reading, in seconds
}

struct SoundFrame {
    var bands: [Float]        // 24 values, 0–1, bass first
    var beat: Float           // 0–1, jumps on a beat then fades
    var loudness: Float
}

struct CoverImage {
    var picture: URL
    var faces: CGRect?        // area holding the faces, nil when none are found
    var cutout: Cutout?       // nil when no clear subject was found
}

struct Cutout {
    var mask: URL             // the subject, cleaned up
    var outline: [CGPoint]    // for the chalk line
    var edges: EdgeSet        // cover edges the cut-out runs off
    var lettering: [[CGPoint]] // outline of each printed letter. Empty when the title is clear of the artist
}

struct AlbumLook {
    var color: AlbumColor     // from Spotify's cover only
    var accent: AlbumColor
    var covers: [CoverImage]  // Spotify's cover first, then any alternates
}

struct LyricWord { var text: String; var start, end: TimeInterval; var isEstimated, endIsKnown, joinsNext: Bool }
struct Phrase { var words: [LyricWord]; var size: PhraseSize }   // a few words, on screen together
```

## The song clock

Asking Spotify for its position 60 times a second would be wasteful. Instead:

1. Read the position once a second, and straight after any play, pause or skip.
2. Between readings, add time from the Mac's own clock.
3. Error under 30 ms: ignore it.
4. Error of 30–400 ms: correct gradually over one second, so words never jump.
5. Error over 400 ms: treat it as a skip and jump.

Reading Spotify's position takes about 8 milliseconds. Take the clock time before and after, and use the midpoint.

## Delay

Bluetooth headphones can play sound 150–250 ms late. The tap hears audio before the headphones do, so both light and words would look early.

- Read the output device's reported delay and shift visuals to match. The words do this. The light doesn't yet.
- The Lyric timing control covers whatever is left.

## Lyrics: choosing a match

1. Look for a saved copy by song ID.
2. Ask LRCLIB using title, artist, album and length.
3. Also search by title and artist, without extras such as "Remastered 2011" and "feat.". One song often has many records, and only some have word timing.
4. If that finds nothing, search once more with the title exactly as Spotify writes it.
5. Keep only results within 2 seconds of the song's length, and drop live or remixed versions unless the song itself is one.
6. Put them in this order, and ignore untimed lyrics:
   1. Word timing, within 1 second of the song's length
   2. Line timing, within 1 second
   3. Word timing, within 2 seconds
   4. Line timing, within 2 seconds
7. Within each group, prefer the closest length, then the timing most records agree on, then the same album.
8. Save up to five with different timing, for "Try Other Lyrics". Save "nothing found" too, and retry it after 7 days. Never save a failed connection as "nothing found".

Length matters more than word timing because versions that differ by a second are often 0.2–0.4 s out of step.

If over 30% of a file's words are under 40 ms apart, its word times are wrong. Use its line times instead.

## Lyrics: estimating word timing

With line timing only, share the line's time between its words:

- Weight each word by its syllable count, with at least 120 ms each.
- End the line at the next line's start, or after 0.45 s per syllable if that's sooner.
- Mark these words as estimated, and don't give them the held-note glow. A glow at the wrong moment looks worse than none.

## Other covers: finding them

This runs in the background and never delays a song. Most albums need it once, because results are saved.

1. Look for a saved result by album artist and album title.
2. Search MusicBrainz for that album, single or EP. Clean the title first ("Deluxe", "Remastered"). Accept only a close match on both artist and title.
3. List its official releases that have a front cover. Read small copies of up to 12, starting with different countries and formats.
4. Drop near-copies of Spotify's cover and of each other. Compare shapes as well as pixels, so a sticker or colour shift doesn't count as different.
5. Drop images that aren't close to square, and scans that show case edges or a side strip. Expect some mistakes, so the menu has "Hide this cover".
6. Keep up to three, and download those at 1200 pixels.
7. Leave out covers under 600 pixels wide. They look blurred at full screen.
8. Save the result, including "none found". Try misses again after 30 days.

Send at most one MusicBrainz request a second. On a "busy" answer, wait and retry up to three times, then leave it for next time.

## A release Halation hasn't seen before

Nothing is prepared in advance, so the first play follows this order:

1. Show the title, artist and light at once.
2. Fade in the torn print when the cover arrives.
3. Work out the colour, cut-out and lettering in the background. If they're ready before the cover fades in, use them straight away.
4. If they're late, the plain print stays. The cut-out joins at the next scene change, never in the middle of a scene.
5. Look for lyrics and other covers at the same time. Neither holds anything up.
6. Save the results, so the next play starts complete.

Use the song's artist for lyrics and the album's artist for covers. They differ on compilations and guest features.

## Saved files

| What | Where | Limit |
| --- | --- | --- |
| Covers, cut-outs, alternates and colours | `~/Library/Caches/Halation/covers` | 500 MB, oldest removed first |
| Lyrics | `~/Library/Caches/Halation/lyrics` | 50 MB |
| Settings and nudges | App preferences | n/a |
