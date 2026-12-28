# Design brief

## Context

The starting point is an Instagram reel by arkcurates showing a MacBook in a dark room. Album art fills the screen, a pink light travels around the edge, and lyrics appear word by word in time with the singing.

The caption credits two paid apps, both by the same developer:

- **Lumn** draws the edge light and the moving cover.
- **Verci** draws the animated lyrics. In the reel, these play on the Mac's lock screen.

On 27 December 2026, each was listed at $9.99. For Verci that's a New Year's deal, then $12.99. If you only want that exact look, buying them is the quickest route. Halation is worth building because it joins both ideas in one piece, with its own look, that you control.

See the [reel breakdown](reel-teardown.md) for a frame-by-frame study.

## The idea

**The room plays the song.** Everything on screen is caused by the music, so nothing moves as decoration.

| Signature | What it does | Why it's different from the reel |
| --- | --- | --- |
| The light is the progress bar | One trip around the edge is one song | In the reel, the light wanders and carries no meaning |
| The album becomes the room | Its main colour lights the edge, and its art fills the background | The reel's colour was picked by hand, and its lyrics sit on plain black |
| Held notes glow | A long note lights up in the album's colour. Letters keep one shape | The reel's words only get brighter |
| The cover becomes a collage | Torn print, cut-out subject, chalk and marker, drawn on in time with the music. It's the mixed media style from your own edits | The reel uses horizontal glitch slices |

## Who it's for

One person: you, on a MacBook Pro (M3 Pro, notch, XDR screen) and a 27-inch Sceptre monitor (1920 × 1080).

**When you'd use it:** late at night with the lights low, music on, and the monitor as part of the room. You glance at it from a few feet away, so type is large and controls stay hidden.

## Works with anything you play

**Halation must work with every album, EP and single you play in Spotify.** There is no list of supported albums, and nothing is set up by hand first. Old or new, famous or unknown, the first play has to look finished.

Everything is worked out from the song Spotify is playing: its title, artist, album, cover, length and position. The albums named in these docs, such as *DAMN.*, are only test examples.

Some releases have less to work with, so every part has a fallback that still looks designed:

| Part | When it's available | When it isn't |
| --- | --- | --- |
| Cover | Its art fills every scene | Title and artist on torn cream paper, with soft white light |
| Colour | The cover's most vivid colour | A soft white tinted by the cover, for black-and-white art |
| Cut-out | The artist or main subject, with a white line | Torn print with the chalk line and dots, no cut-out |
| Title on the cover | White line around each letter, if it's over or above the artist | Stays as printed |
| Face | Collage moves until all of it shows | Collage stays on the title or main subject |
| Other covers | One fades in during a break | Keeps Spotify's cover. Common for EPs and singles |
| Lyrics | Word by word, or estimated from line timing | Cover and collage carry the song |
| Beat | Follows Spotify's sound | The light still laps with the song |

Two rules for building it:

1. **No code for a specific album, artist or song.** If one looks wrong, fix the general rule and test it on the others.
2. **Your own tweaks are optional.** You can change a colour, hide a cover or nudge lyrics, but nothing should need it.

**What counts as "playing":** the song that's playing or paused in Spotify, wherever you started it: an album, EP, single, playlist, search or radio. Spotify doesn't tell other apps which page you're looking at, so an album you've opened appears once you press play.

## Goals

1. Press play in Spotify and the room responds within a second, with nothing to click.
2. Lyrics feel sung, not subtitled: each word lands within 80 ms of the voice when word timing exists.
3. The beat is visible in the light without being tiring over an hour.
4. Every song looks different, because colour, background and movement come from that album.
5. It keeps working when something is missing: no lyrics, no audio permission, Spotify closed.
6. It works with any album, EP or single, the first time you play it, with no setup.

## Not in version 1

- **Lock screen and desktop overlay.** You chose full screen only. (Desktop wallpaper was [added later](../03-build/step-11-wallpaper.md).) Drawing on the lock screen also needs unofficial macOS methods.
- **Queue, playlists, search and other devices.** These need Spotify's Web API, which conflicts with lyrics. See [decisions](decisions.md).
- **Other music apps, Windows, sharing, selling, video export.**

## How a song plays out

1. Spotify starts a song. The light appears at top centre and the cover fades up out of its own blur.
2. The cover holds with title and artist. A chalk line beside the torn edge follows the sound.
3. Just before singing starts, the print melts into a dark, blurred backdrop. Its cut-out subject stays on the right.
4. Lyrics take over, two lines at most: the current one, and the last one fading above it.
5. After 5 seconds without singing, the art fills the screen as a collage. If the album has another cover, it fades in.
6. The light closes its lap. The next song fades in with its own cover and colour.

## The systems

| System | Job | Details |
| --- | --- | --- |
| Spotify link | Current song, position, cover, play controls | [Step 2](../03-build/step-02-spotify-link.md) |
| Sound | Beat and 24 bands of loudness from Spotify's audio | [Step 3](../03-build/step-03-sound.md) |
| Colour | The main colour of each album | [Step 5](../03-build/step-05-cover.md) |
| Other covers | Finds alternate covers of the same album, when they exist | [Step 5](../03-build/step-05-cover.md) |
| Lyrics | Finds words and timing, saves them locally | [Step 6](../03-build/step-06-lyrics-data.md) |
| Clock | One shared song position that every visual follows | [Data and timing](../02-architecture/data-and-timing.md) |
| Scene director | Decides between cover, words and collage | [Step 8](../03-build/step-08-scenes.md) |
| Drawing | Light, cover and words at full frame rate | Steps [4](../03-build/step-04-light.md), [5](../03-build/step-05-cover.md), [7](../03-build/step-07-words.md) |

It's a native Mac app in Swift, using Metal for the light and cover. A web-based app couldn't tap Spotify's audio without a native helper, and this visual load needs to stay light on battery.

## How we'll know it worked

| Measure | Target |
| --- | --- |
| Songs from any release that look finished with no fixing | 100 out of 100, picked at random |
| Song change to the fade starting | Under 1 second |
| New cover fully in | Under 4 seconds, because the fade is slow on purpose |
| Word timing error, word-timed songs | Under 80 ms |
| Beat to light | Under 50 ms |
| Frame rate | Steady 60 fps on both displays |
| CPU while playing | Under 10% on the M3 Pro. Missed, and accepted on 27 December to keep full-rate motion ([numbers](../03-build/step-10-polish.md#lower-processor-use)) |
| Runs without a restart | 4 hours |

These are targets. Nothing has been measured yet.

## Risks

| Risk | How we handle it |
| --- | --- |
| Spotify's audio may come from a helper process, which complicates tapping it | Prove it first in step 3. Fallback: tap all system audio except Halation |
| A Spotify update could change or remove its Mac scripting support | Keep the Spotify link behind one small interface so it can be replaced |
| Some songs have no word timing | Estimate from line timing. With no timing at all, stay on the cover |
| Free lyrics come from volunteers and can be wrong | Timing nudge per song, plus a "Try other lyrics" menu item that uses the next match |
| Many albums have only one cover, and some archive images are scans or photos of a case | The room must look complete with one cover. Filter out near-copies and poor scans, and let you hide any cover |
| Some covers have no clear subject to cut out, or the cut-out comes back in pieces | Check each cut-out before using it. If it fails, show the torn print without one. The room must look finished either way |
| Pulsing light can bother people sensitive to flashing | Hard limit of three strong pulses a second, plus Reduce Motion support |
| Heat and battery drain over long sessions | Lower the frame rate in quiet parts, and stop drawing when paused or hidden |
| macOS shows a small privacy dot in the top right corner while Halation follows the beat | Apple has a setting to hide it on external displays. Otherwise live with it, or turn the beat off. Decided in step 3 |
