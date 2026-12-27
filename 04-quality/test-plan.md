# Test plan

## Automatic tests

| Area | What they cover |
| --- | --- |
| Song clock | Small drift, large drift, skip, pause, delayed readings |
| Lyrics | Both formats, broken files, matching, estimates, line splitting |
| Colours | Black-and-white, very dark, very pale, single colour, mostly grey with one small vivid area |
| Other covers | Matching, near-copies, none found, busy server, switch turned off |
| Cut-outs | Holes, narrow notches, subject touching an edge, no subject, pieces |
| Cover lettering | Over the artist, above, beside, too thin, warning label, two lines, none |
| Faces | One, several, very small, taller than the screen, hidden, none |
| Fallbacks | Each part missing alone, then all missing at once |
| Dissolve | Interrupted, reversed, song skipped mid-fade, never two sharp pictures |
| Beat | Recorded band values in, expected beat times out, three-a-second limit |
| Scenes | Every timing rule, plus manual choice |

Fixtures use invented lyrics, invented songs and numbers. No real audio, lyrics or covers go in the project.

## Any album, EP or single

The main test of the brief's promise. Don't hand-pick the songs.

- [ ] Shuffle and skip through 100 songs from different releases: at least 25 albums, 25 EPs and 25 singles. Let each run for 15 seconds.
- [ ] Include at least 10 releases you've never played, 10 from this month and 10 from before 1980.
- [ ] For each, note which fallbacks were used: cut-out, title, other covers, lyrics.
- [ ] Every one looks finished. Any that doesn't gets a fix to the general rule, then the whole set runs again.

## Songs to try by hand

Pick one of your own for each:

- [ ] Hard, steady beat
- [ ] Fast rap
- [ ] Slow ballad with long held notes
- [ ] Quiet acoustic
- [ ] No vocals
- [ ] Vocals from the first second
- [ ] Not in English
- [ ] Obscure enough to have no lyrics
- [ ] Album with several covers
- [ ] Album with only one cover
- [ ] Cover with no person or object on it
- [ ] Cover with several people
- [ ] Cover with its title over the artist
- [ ] EP
- [ ] Single
- [ ] Compilation with various artists
- [ ] Two releases with the same name
- [ ] Very long title
- [ ] Over 8 minutes

## Things that go wrong

- [ ] Quit and reopen Spotify mid-song
- [ ] Switch from speakers to Bluetooth mid-song
- [ ] Unplug the Sceptre mid-song
- [ ] Close and open the MacBook lid
- [ ] Turn Wi-Fi off, then on
- [ ] Refuse each permission
- [ ] Skip 10 songs quickly
- [ ] Control Spotify from your phone while Halation is open
- [ ] Podcast, advert, local file

## Comfort

- [ ] Never more than three strong pulses a second, checked on a 180+ beat song
- [ ] Reduce Motion removes blur, bounce, redrawn chalk, rings and beat pulses
- [ ] An hour in a dark room without eye strain at default glow

## Results

Fill in while testing. Keep failures as well as passes.

| Date | Check | Result | Notes |
| --- | --- | --- | --- |
|  |  |  |  |
