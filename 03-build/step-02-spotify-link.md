# Step 2: Spotify link

**Result:** live title, artist and a position counter on screen.

**Read first:** [data and timing](../02-architecture/data-and-timing.md), [permissions](../02-architecture/permissions-and-privacy.md)

**Status: built on 27 December and working with real Spotify. Five checks are left.**

## Proven

| Question | Answer |
| --- | --- |
| Is song length in seconds or milliseconds? | Milliseconds, whatever Spotify's dictionary says. Converted on arrival |
| Does Spotify announce changes by itself? | Yes, but about 0.3 seconds after the change. Halation shows it 30 to 90 ms after that |
| How long does one reading take? | About 8 ms for the position, 9 at most over 68 readings |

## Tasks

- [x] Define the `SpotifyLink` interface: a stream of readings, play, pause, next, previous, jump.
- [x] Build the real version using Apple Events, on a background queue.
- [x] Check whether Spotify is running **before** sending anything. Messages go to the running copy, so they can't launch it.
- [x] Read once a second while playing, every 3 seconds while paused, and at once after a change notice.
- [x] Build `FakeSpotifyLink`, which plays scripted songs from a file. Debug builds use it with `-pretendSpotify YES`.
- [x] Build `SongClock` with the correction rules from data and timing.
- [x] Tell songs, adverts, podcasts and local files apart by the start of their ID.
- [x] Detect a refused permission and report it as its own state.
- [x] Keep the room from hiding macOS's permission question.

Space, Left and Right already work as play or pause, previous and next. The rest of the controls come in step 9.

## Checks

- [ ] Works the same from an album, EP, single, compilation, playlist, search and radio.
- [x] Opening Halation while a song is paused shows that song.
- [x] Song change shows within 1 second. With Spotify's notice it's about 0.4 seconds, not the 0.3 hoped for.
- [ ] Position stays within 50 ms of Spotify's over a 4-minute song. So far: within 1.3 ms over 18 seconds of real play, and within 50 ms in a simulated 4-minute song.
- [x] Skipping, pausing and dragging in Spotify are all followed correctly.
- [ ] Quitting Spotify doesn't relaunch it, and the room says it isn't open.
- [ ] A real advert, podcast and local file are recognised. Only pretend ones have been tried.
- [ ] Space, Left and Right control real Spotify.
- [x] Unit tests cover the clock's small, medium and large corrections.

**Done when:** the on-screen counter matches Spotify through an album of real use.

## Learned while building

- **Pausing steps back a little.** Spotify's notice comes late, so the counter runs on for 0.2 to 0.3 seconds and then steps back. It's hard to see on a counter, but a word could flick back in step 7. Hold the words still there instead.
