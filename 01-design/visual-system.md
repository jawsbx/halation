# Visual system

All sizes are for a 1280 × 720 frame. In the app, multiply by `screen height / 720`, so the Sceptre uses 1.5×.

## Colour

| Name | Value | Use |
| --- | --- | --- |
| Room | `#000000` | Background. Pure black, so the screen merges with the dark |
| Voice | `#FFFFFF` | Titles and the word being sung |
| Sung | White at 70% | Words already sung in the current line |
| Quiet | `#B4BCCF` | Artist, clock, labels |
| Panel | `#15161C` | Tune panel |
| Button | `#20222B` | Round control buttons |
| Album | From the cover | The whole edge light, the glow on held notes, the strip along the torn edge, and the second chalk outline |
| Paper | `#F3EAD7` | Torn edges, cut-out rims, chalk, caption scraps |
| Ink | `#1D1A18` | Text on paper scraps |
| Accent | The cover's second most vivid colour | A few dots and rings |

Lyrics stay white. Only the glow around a held word takes the album's colour. That keeps lyrics readable on every song.

### Choosing the album's colour

The goal is the colour you'd name if someone asked. For *DAMN.* that's red, even though most of the cover is grey and white.

1. Use the cover Spotify is showing, never an alternate. Shrink it to 64 × 64.
2. Work in the OKLab colour space, so distances match what the eye sees. Ignore pixels that are nearly grey, nearly black or nearly white.
3. Sort the rest into 36 hues. Score each hue by vividness first and area second, counting its neighbours at 70%.
4. Average the most vivid third of the winning hue.
5. Move its lightness into 0.56–0.80 so it glows on black without turning pastel, and lift dull colours slightly.
6. If under 0.4% of the cover is vivid, use a soft white tinted by the cover's paper colour.
7. If a cover is dark but clearly one colour, such as a deep blue sea, use a brighter version of that colour instead of white.

You can override the colour for any album from the menu.

### Storyboard examples (invented albums)

Based on the picker's results on the invented covers. Slow Bloom is lifted slightly from its result, `#C15820`.

| Album | Glow |
| --- | --- |
| Long Way Up | `#CC342B` (vivid colour covers about 10%) |
| Glass Harbour | `#4C6CD1` |
| Slow Bloom | `#D2621F` |

## Type

One family: **Figtree** (open licence, bundled with the app). It's the closest free match to Spotify Mix, the font on Spotify's website and in its app.

| Use | Size | Weight | Spacing |
| --- | --- | --- | --- |
| Lyric, normal line | 94 | 700 | -2% |
| Lyric, two short words | 124 | 700 | -2% |
| Lyric, one held word | 164 | 700 | -2% |
| Song title | 100, down to 60 for long titles | 800 | -3.5% |
| Title on paper | 30 | 800 | -2% |
| Artist | 28 | 500 | 0 |
| Clock | 26, fixed-width numerals | 600 | 0 |
| Buttons and labels | 15–20 | 500–700 | 0 |

Titles run to three lines, then shorten with an ellipsis. For scripts Figtree doesn't cover (such as Japanese, Korean, Arabic and Cyrillic), use the Mac's system font.

## Mixed media

Taken from your edits: the cream-edged cut-outs and torn paper of *Someone New*, the redrawn chalk of *What's Next*, and the restraint of *Don't Mind Me*.

| Material | How it looks |
| --- | --- |
| Torn print | Left edge at 604, leaning 2°. Album-colour strip about 11 wide, then cream fibre about 11 wide, then the picture. Soft shadow underneath |
| Cut-out | The cover's subject, with a wobbly cream rim about 8 wide (at 1280 cover size) and a soft shadow, 3% larger than on the print, or 1.2% when it includes a title |
| Title cut-out | The cover's own lettering, when it covers the artist or sits above them. Cream rim about 7 wide on every letter, plus one thin chalk line. No second colour, so letters stay crisp |
| Chalk outline | Cream line, 3–4 wide, with breaks and rubbed-out grain. A second, looser line in the album's colour |
| On pale covers | Chalk, dots and doodles turn dark, so they still show |
| Marker dots | Six per scene, 5–11 across, in album colour, cream and accent |
| Doodles | One music note and one small star in the cover and collage scenes. Never on the subject |
| Paper and grain | One fibre texture and light film grain over the whole picture, never over the words or controls |

### Cutting out the subject

macOS can find the main subject of a picture by itself. In a quick test on five real covers it took under a second each.

1. Fill holes, then fill notches narrower than about 7% of the cover. On *DAMN.*, the red letters cut spikes into the hair until this was added.
2. If the subject runs off an edge of the cover, keep it on that edge of the screen. Otherwise it looks chopped and floating.
3. Reject the cut-out if it's in ragged pieces, or covers very little or nearly all of the picture. On *HIT ME HARD AND SOFT*, the test picked up torn bits of the door as well as the person.
4. Reject it too if its edge mostly blends into the background, because the white line would seem to follow nothing.
5. With no usable cut-out, show the torn print, chalk line and dots without one.

### Titles that cover the artist

Some covers print the title across the artist or just above them. *DAMN.* runs over the hair, and *Blonde* sits above the photo. Without this step, the cut-out keeps only the piece of a letter that touches the artist.

See the [frame](frames/TitleOutline.jpg).

1. Find lettering with macOS text recognition, plus its plain text-area finder. Each one missed a cover the other caught. Ignore areas taller than 45% of the cover, because those are false finds.
2. Use it only if it's at least 4.5% of the cover's height, and it either overlaps the artist or has the artist directly below it. Skip "Parental Advisory" labels.
3. Pick out the letters by colour: the colour that fills the text area but is rare around it.
4. Keep every line of the title or none of them. Half a title looks like a mistake.
5. If the letters can't be separated cleanly, or their strokes are very thin, leave them on the print. *Rumours* is one of these.
6. Draw the letters in front of the artist, each with its white line. White letters get a dark rim inside that line, or they would melt into it. The artist's own outline stops where a letter covers it.

In the collage scene, the clock moves down beside the song title when lettering fills the top of the screen, or when it would cover a face. Dots and doodles keep clear of the letters. The cut-out also drifts only a quarter as far, so the printed letters underneath never peek out.

## Layout

```
┌──────────────── light starts here ─────────────────┐
│ 1:44                              ┌────────────────│
│                                   │                │
│ Long                              │     cover      │
│ Way Up                            │   720 × 720    │
│ Paper Motel                       │                │
│                                   │                │
│ controls (on mouse move)          └────────────────│
└────────────────────────────────────────────────────┘
  ↑ left line at 96
```

- **Left line at 96.** Clock, title, lyrics and controls all start here, in every scene. The eye never hunts.
- **Art on the right.** A torn print, full height, in the cover scene. Behind lyrics the cover is blurred across the screen, darkest on the left so words read clearly, and the cut-out stays on the right.
- **Lyric baseline area:** bottom edge at 300. The previous line sits directly above.
- **Notch:** on the MacBook, the light passes behind the notch. Nothing readable goes within 40 of it.

## Rules

1. If it moves, a sound or a mouse click caused it. Two exceptions: the slow drift of the art, and the chalk redrawing itself.
2. Two lyric lines at most.
3. No boxes or cards in the room. Only the Tune panel has a surface, and in the collage scene the clock and song title sit on scraps of paper.
4. Nothing blocky. Torn edges are long, soft curves with fine fibre, never teeth or steps.
5. No Spotify green or logo, and not their actual font files. Figtree gives the same friendly feel without using anything of theirs.
