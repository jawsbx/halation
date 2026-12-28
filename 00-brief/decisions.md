# Decisions

## Settled by you

| # | Decision | Effect |
| --- | --- | --- |
| 1 | Connect through the Spotify Mac app | Full look allowed. No API key, no sign-in. No queue or playlist browsing |
| 2 | Full-screen scene only | No overlay or lock screen in version 1 |
| 3 | Reel feel with its own identity | Keeps the mood, changes layout, light, cover and type |
| 4 | Just for you | No installer, licensing or update system |
| 16 | No stretching words (27 December) | Letters keep one width. New entrance styles replace the stretch |
| 17 | The room matches the album (27 December) | Glow uses the album's main colour. The background uses its art, plus other covers when they exist |
| 20 | No blocky or jagged look (27 December) | The moving strips, blinds and printed-dot texture are gone |
| 21 | Mixed media style, like your own edits (27 December) | Torn paper, cut-outs, chalk outlines, marker dots, paper grain |
| 22 | A typeface like Spotify's (27 December) | Figtree replaces Archivo |
| 23 | Slower, softer scene changes (27 December) | One dissolve, just under 3 seconds, for every change |
| 25 | Titles over the artist get the white line too (27 December) | When a cover's lettering covers the artist or sits above them, it's cut out and outlined with them |
| 26 | Works with any album, EP or single (27 December) | No supported list and no album-specific code. Every part has a designed fallback. See the [brief](design-brief.md) |
| 27 | Show faces in Collage (27 December) | When a title fills the top, the view starts there, then drifts down until the whole face shows |
| 29 | Also a desktop wallpaper (27 December) | Changes decision 2. Icons, windows and the Dock stay on top. See [step 11](../03-build/step-11-wallpaper.md) |
| 28 | Test the sound before building (27 December) | Proven: Halation can hear Spotify, and only Spotify, and you confirmed the beat is in time. Restarting Spotify and changing speakers are still to test. See [step 3](../03-build/step-03-sound.md) |

You first asked for the Spotify API and a browser sign-in for a key. Decision 1 makes both unnecessary. If you later want queue or playlist features, that would have to be a separate app without lyrics.

## Approved design choices

You approved the whole design on 27 December.

| # | Choice | Settled as | Passed over |
| --- | --- | --- | --- |
| 5 | Name | **Halation**, easy to change later | |
| 6 | Default light | **Lap:** one trip is one song | Drift, Still |
| 7 | How much is drawn on top | **Full:** chalk outlines in two colours, dots, rings and small doodles | Light, Off |
| 8 | Lyric style | **Rise:** each word lifts into focus | Pop, Sweep |
| 9 | Layout | **Words left, art right** | Centred |
| 10 | Opens on | **Sceptre when connected**, otherwise the MacBook | Always ask |

The other lyric, light and marks styles stay available in the Tune panel.

## Made by me

| # | Decision | Reason |
| --- | --- | --- |
| 11 | Native Swift app with Metal | Direct access to Spotify's audio, and efficient drawing |
| 12 | Requires macOS 26 | It's what you run, and supporting older versions adds work for nobody |
| 13 | Figtree typeface | Spotify's own font, Spotify Mix, is private and can't be bundled. Figtree is free, and the closest of ten I compared: the same sentence set in both came out within 2% of the same width |
| 14 | Not on the App Store | Its sandbox makes controlling Spotify harder, for no benefit here |
| 15 | Lyrics from LRCLIB | Free, open, and has word timing |
| 18 | Other covers from the Cover Art Archive | Spotify only offers one cover per album, in several sizes. See [research](research-notes.md) |
| 19 | Glow colour always comes from Spotify's cover | It stays steady when an alternate cover appears |
| 24 | Cut-outs made on your Mac | macOS can lift the subject from a picture by itself, so no cover is sent anywhere for this |
