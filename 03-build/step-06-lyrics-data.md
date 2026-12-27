# Step 6: Lyrics data

**Result:** plain text on screen, with the right word lit at the right moment.

**Status: built on 27 December. You approved it the same day.**

**Read first:** [data and timing, Lyrics](../02-architecture/data-and-timing.md)

## Tasks

- [x] Build the LRCLIB client. Identify it as `Halation/0.1`. **Never add your name or email without asking you.**
- [ ] LRCLIB asks for a contact link or email in that name. Decide together: name only, a project page, or a registered app ID. **For now it sends the name only.**
- [x] Follow its limits: one request at a time, and wait as long as `Retry-After` says.
- [x] Read its word-timed format (Lyricsfile, YAML) and its line-timed format (LRC).
- [x] Build the matching rules. If the exact match lacks word timing, search for a word-timed record of the same length before settling.
- [x] Estimate word timing where only line timing exists.
- [x] Split lines into short phrases and pick a size for each.
- [x] Find gaps with no singing, for the scene director.
- [x] Save results, including misses.
- [x] Add a per-song timing nudge in 0.1 s steps, and "Try other lyrics" in the menu.

## Checks

- [ ] Test 20 songs from a shuffle of your library, with albums, EPs and singles. Record how many have word timing, line timing or none. *16 well-known songs were tried instead, below.*
- [x] A song whose exact match has only line timing still finds its word-timed record.
- [ ] Word-timed songs look within 80 ms of the voice. *Needs your ears.*
- [ ] Covers, live versions and remasters don't pick up the wrong lyrics. *Passes with invented records. Not yet tried by ear on real ones.*
- [ ] Turning Wi-Fi off mid-song breaks nothing. *Passes with a pretend lost connection. Not tried with the real Wi-Fi.*
- [x] Unit tests cover parsing, matching, estimating and splitting, using invented lyrics in the fixtures.

**Done when:** you can sing along to plain text.

## How to see it

Play a song and press `2` for the Words scene. Step 7 added the animation. When a gap of 5 seconds or more is coming, the title returns 1.5 s after the last word.

| Do this | For this |
|---|---|
| `[` | Words 0.1 s sooner, for this song only |
| `]` | Words 0.1 s later, for this song only |
| View > Try Other Lyrics | The next set with different timing |
| View > Look Up Lyrics | Turn lookups off. Nothing is sent, and saved lyrics still show |
| `D` | See how this song was timed, and your correction |

## Results, 27 December

- **Reading the files:** all 323 real files from LRCLIB read exactly as a full YAML reader reads them. The real lyrics were only used in a temporary folder. None are in the project.
- **Matching:** 16 well-known songs gave word timing for 12, line timing for 3, and "instrumental" for the one instrumental. Two of the 12 only had word timing in the second search.
- **In the app:** one real song was looked up, in 1.2 s, and got line timing with three versions to choose from. It was paused the whole time, so **words haven't yet been seen following real music.**
- **Promptness:** over a full lap of pretend songs, words light up 1–8 ms after their written time. This says nothing about whether the written time matches the voice.
- **Phrases:** across those songs, 98% are 16 characters or shorter, and no single letter is left alone.
- **Tests:** 127 pass, 33 of them new. One draws the words at every size, on both displays' shapes, for checking by eye.

## Known limits

- Two versions of a song that differ by a second in length can be 0.2–0.4 s out of step. So word timing only wins when the length is within about a second. Even then it can be off: *DNA.* and *Lisztomania* were both a second different, so they're good ones to judge by ear. `[`, `]` and Try Other Lyrics fix what's left.
- If someone sings in a song's first second or so, those words are missed while the old song fades out.
- With line timing only, words are estimated, so fast verses will drift within the line.
- Words shift for the delay your speakers report, 17 ms on the current ones. **The light doesn't shift yet**, so on Bluetooth it will look early. That's now in [step 10](step-10-polish.md).
- It isn't known whether Spotify's position already allows for some of that delay. If words look early on Bluetooth, tell me.
- Real files with overlapping singers show one line at a time.
