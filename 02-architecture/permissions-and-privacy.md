# Permissions and privacy

## What macOS will ask

| Permission | Why | If you say no |
| --- | --- | --- |
| Control Spotify (Automation) | Read the song and position, and play, pause and skip | Nothing can be shown. The app explains how to turn it on |
| System audio | Follow the beat in Spotify's sound | Light still laps with the song, without beats |

Halation never asks for the microphone, screen recording, contacts or your Spotify password.

## App settings needed

| Setting | Value |
| --- | --- |
| `NSAppleEventsUsageDescription` | "Halation reads the current song from Spotify and lets you play, pause and skip." |
| `NSAudioCaptureUsageDescription` | "Halation listens to Spotify's sound so the light can follow the beat. Nothing is recorded." |
| `com.apple.security.automation.apple-events` | On, if hardened runtime is used |
| App Sandbox | Off |

Sign every build with the same development identity. Otherwise macOS may ask for permission again after each rebuild.

## What leaves your Mac

| Sent to | What | When |
| --- | --- | --- |
| LRCLIB | Song title, artist, album and length | Once per new song |
| Spotify's image server | A request for the cover | Once per new cover |
| MusicBrainz | Album title and artist | Once per new album |
| Cover Art Archive (stored by the Internet Archive) | Requests for that album's covers | Once per new album |

Cut-outs, cover lettering and face positions are all worked out on your Mac. Halation only finds where a face is on a cover, never who it is.

Nothing else is sent. There's no account, analytics or crash reporting. Audio is measured in memory and thrown away.

LRCLIB can see which songs you look up from your internet address. **Look Up Lyrics** in the View menu turns this off. Halation sends its own name and version, never yours.

MusicBrainz and the archive can see which albums you look up in the same way. Turning **Other covers** off in the Tune panel stops those requests completely.
