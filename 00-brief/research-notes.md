# Research notes

Checked on 27 December 2026. Recheck the Spotify items before relying on them later, because the rules changed several times this year.

## Spotify's Web API

| Finding | Source |
| --- | --- |
| Apps can't be "integrated with streams or any other content from another service, including but not limited to song lyrics" | [Developer Policy](https://developer.spotify.com/policy), section III (version effective 7 January 2027) |
| Covers can't be animated, distorted, blurred, cropped or overlaid | [Design guidelines](https://developer.spotify.com/personal/documentation/design) |
| The rules cover any app that reaches Spotify through its developer tools, so adding the API to one feature brings in the whole app | [Developer Terms](https://developer.spotify.com/terms), definition of "SDA" |
| New apps start on the Personal tier: the owner needs Premium, plus up to five added users | [Access tiers](https://developer.spotify.com/personal/documentation/web-api/concepts/access-tiers) |
| The old beat and audio-analysis pages are gone from the Personal docs, so the API gives us no beat data | Checked directly: both pages return "not found" |

**What this means:** the API route rules out the two main effects and still wouldn't provide lyrics or beats.

## Spotify's Mac app

Its built-in scripting dictionary (version 1.3.12) offers:

- Song name, artist, album, album artist, length, ID and cover address
- Player state, exact position, volume, shuffle and repeat
- Play, pause, next, previous, and jump to a position

It doesn't offer the queue, the next song, playlists or other devices.

No API key or developer account is involved. Spotify's developer terms define their scope as apps using its developer tools, so my reading is that they don't apply to this route. That's a plain reading, not legal advice, and Spotify's normal user terms still apply. Selling or sharing the app would need a proper legal review.

## Lyrics

[LRCLIB](https://lrclib.net/docs) is a free, open lyrics database. It needs no key and supports word-level timing.

I tested 16 popular songs across genres, checking only whether timing existed:

| At least one record with | Songs |
| --- | --- |
| Line timing | 16 of 16 |
| Word timing | 14 of 16 |

Two limits on this result:

- I didn't check that each record matched the right version or length, so usable matches may be fewer.
- For some songs, few of the 20 records returned had word timing (as low as 1 of 20). The app has to look past the first match.

This was also a small, popular sample. Expect lower coverage for obscure songs.

LRCLIB asks apps to identify themselves by name with a contact link or email. We'll send the app name only until you decide otherwise, so your email is never included by default.

## Album covers and colour

Spotify gives one cover per album. Its API lists that same cover "in various sizes", with no alternates, and the Mac app already provides the address. So the API wouldn't add anything here.

Alternates come from the [Cover Art Archive](https://musicbrainz.org/doc/Cover_Art_Archive/API), a free public collection linked to MusicBrainz. It needs no key. It allows a limited number of requests, and returned "busy" (503) once in my test.

| Album | Releases with a front cover | Read | Roughly different images |
| --- | --- | --- | --- |
| DAMN. | 44 official | 15 | 8 |
| After Hours | 36 | 8 | 5 |
| Rumours | 64 | 8 | 3 |
| Currents | 12 | 8 | 2 |
| Blonde | 4 | 4 | 1 |
| HEROES & VILLAINS | Not known (server was busy) | | |

"Different" is a pixel comparison, so it overcounts. I looked at the eight for *DAMN.*: **three are truly different designs** (the red cover, a black-and-white porch photo with and without the advisory label, and a black-and-white portrait). The rest are scans, stickers or photos of the case. I didn't look at the other albums' images.

I also tested the colour picker on archive copies of the covers:

| Album | Glow |
| --- | --- |
| DAMN. | Red `#DC1316`, although grey and white cover more of the image |
| Currents | Purple `#9156B3` |
| Blonde | Burnt orange `#BE5322` |
| Rumours | Warm off-white `#DCD9BB`: no vivid colour, so it follows the paper |
| HEROES & VILLAINS | Amber `#E09819`, from the small burning figure |

The app will use Spotify's copy of each cover, so exact values may differ slightly.

## Sound

macOS can tap the audio of one chosen app (`AudioHardwareCreateProcessTap`, macOS 14.2 or later). It needs one permission and doesn't use the microphone. Lumn's website says it also listens to system audio, though not whether it taps one app or everything.

## Your setup

| | |
| --- | --- |
| Mac | MacBook Pro, M3 Pro, macOS 26.6 |
| Displays | Built-in XDR (3024 × 1964, notch) and Sceptre F27 (1920 × 1080, reporting 110 Hz) |
| Tools | Xcode 27.3 and Swift 6.4 already installed |
