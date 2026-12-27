# Motion spec

These values come from the live prototype. Treat them as the starting point, then tune by eye with real music.

## Words

Letters never change width or shape, and nothing moves sideways as words arrive. Each word's place is fixed before its line appears.

| Style | How a word arrives |
| --- | --- |
| **Rise** (default) | Starts 80 ms early, takes 420 ms: blur 10 → 0, lifts 26 → 0, opacity 0 → 1, soft finish |
| **Pop** | Starts 50 ms early, takes 260 ms: size 80% → 104% → 100%, opacity reaches full in the first 110 ms |
| **Sweep** | The whole line appears at 24% brightness. Light crosses each word over 90% of its note, with a soft edge |

| Shared by all styles | Value |
| --- | --- |
| Held notes (0.9 s or longer, with a written end) | A glow in the album's colour builds over 600 ms, then fades over 700 ms after the note ends |
| Colour | White while sung, easing to 70% white over 450 ms |
| Line change | Starts 180 ms before the first word, or up to 300 ms if the old line is finished, and takes 500 ms. The old line lifts, shrinks to 56% or less, blurs by 2 and fades to 42% |
| Old line leaves | 1.5 s after the new line starts, over 500 ms |

**Line size.** Start from 164 for a single held word, 124 for two short words and 94 for the rest. Shrink any line wider than 710, so words never touch the cut-out.

**Splitting long lines.** Aim for 14 characters or fewer. Break at the longest pause between words, and never leave a one-letter word alone.

## Light

| Part | Resting | On a beat |
| --- | --- | --- |
| Core line | 4 wide | 5.6 wide |
| Bleed | 14 wide, blur 7 | 24 wide, blur 7 |
| Spill | 60 wide, blur 34 | 110 wide, blur 34 |

- **Path:** starts at top centre and runs clockwise. Head position is `song position ÷ song length`.
- **Head length:** up to 30% of the lap, fading towards the tail. It's never longer than the distance travelled, so it doesn't wrap backwards when a song starts.
- **Trail:** the part already played, in the same album colour at about half strength.
- **Beat fade:** drops to about a third within 170 ms.
- **Skipping:** the head slides to its new place in 400 ms, taking the shorter way round. Restarting a song late on finishes the lap forward.
- **Song change:** the old light fades out where it is, then the new one fades in at its new place and colour. Same dissolve as the picture.

## Scene changes

**One dissolve is used for everything:** scene buttons, automatic scenes, other covers and the next song.

1. The blurred cover is always there underneath.
2. The current picture and its text fade out into it. About 1.5 s.
3. When it's under 2% visible, the picture swaps.
4. The next picture and its text fade in. About 1.4 s.

| Detail | Value |
| --- | --- |
| Curve | A spring with no bounce, speed 4 per second. It starts and ends gently |
| Total | Just under 3 s |
| Movement | None. Nothing slides, grows or wipes |
| Changing your mind halfway | The fade turns around smoothly from where it is |
| Next album | The blurred covers cross-fade at the same time, so the room changes colour gradually |

Never show two sharp pictures at once. Never swap a cover or a lyric line while it's visible.

## Collage

| Scene | What moves |
| --- | --- |
| Cover | The chalk line beside the tear waves with the sound: cymbals at the top, voices in the middle, bass at the bottom. Up to 15 each way |
| Words | Almost nothing. The cut-out drifts by 4 and sits at 66%, so the words lead |
| Collage | A chalk ring leaves the subject every second beat and spreads for 8 beats. The view moves slowly, as described below |

### Showing faces in Collage

The art is taller than the screen, so the view has to choose what to show. The rule is that **a whole face always gets its moment.**

**Covers whose title is cut out**

| Step | Time |
| --- | --- |
| Rest on the title, all of it on screen | 1.8 s |
| Drift down until the whole face shows, with 50 to spare under the chin | 7 s, starting and stopping gently |
| Rest on the face | 6.2 s |
| Drift back up to the title | 7 s |
| Rest, then repeat | 3 s |

- Time starts when Collage appears, so it always opens on the title. Pausing holds it still.
- The title may be partly cropped while the view is on the face. The face matters more.
- **No face found:** move only as far as the title stays whole. *Blonde* is one, because his hand hides his face.
- The cut-out itself drifts by only 1 in Cover and Collage, and is 1.2% larger than the print, not 3%.

**All other covers** keep the slow sway of 40. If there are faces, the sway shrinks or shifts so they never leave the screen. A close-up taller than the screen loses its chin, never its eyes.

**Finding the face:** macOS face detection, on your Mac. Ignore faces under 4% of the cover's height. Add 20% below the box for the chin and beard. With several faces, use the area that holds them all. If that's taller than the screen, use the largest face. This finds where a face is, never who it is.

| Shared | Value |
| --- | --- |
| Chalk outlines | Three drawings in the order A, B, A, C, changing 5 times a second |
| Rings, dots, sound line, grain | Redrawn 10 times a second |
| Dots | A third of them hop by 6 on each beat |
| Cut-out | Drifts by 4, and lifts by 2 on the beat |
| Light, words and fades | Always at full frame rate. Only the drawing is stepped |

## Scene timing

| Change | When |
| --- | --- |
| Cover → words | Starts 2.4 s before the first word, so the words scene is nearly full when singing begins |
| Words → collage | After 5 s with no words, if the next word is over 9 s away |
| Collage → words | Starts 2.4 s before the next word |
| Another cover fades in | During the collage after 30 s, or between two lines if it's been 45 s since the last one. Never in the first 30 s or last 10 s of a song, or during a scene change |
| Anything → cover | New song. If singing starts within 8.4 s, it opens on Words instead |
| Cover ↔ collage | With no lyrics: 30 s of cover, then 45 s of collage |
| Controls appear | Mouse moves or a key is pressed. They leave after 3 s |

The prototype squeezes a song into 40 s, so its scenes come round sooner than this.

## Comfort limits

- No more than **three strong pulses a second**. Above 180 beats a minute, react to every second beat.
- **Reduce Motion:** the chalk and dots hold still, rings don't spread, words fade in without blur, lift or bounce, and the light moves steadily without beats. The dissolve stays, because it's only a fade.
