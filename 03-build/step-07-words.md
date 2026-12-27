# Step 7: Words

**Result:** the full lyric animation.

**Status: built on 27 December. You approved it the same day.**

**Read first:** [motion spec, Words](../01-design/motion-spec.md). Frames: [how words arrive](../01-design/frames/MotionWords.jpg), [a held note](../01-design/frames/5-HeldNote.jpg)

## Prove this first

Animate one 164-size word with blur and a held-note glow, over the Words scene, on the Sceptre. If a frame takes over 6 ms, switch to pre-drawn words in Metal before building the rest.

## Tasks

- [x] Draw text with a custom SwiftUI text renderer, so each word has its own blur, opacity, lift, size and light.
- [x] Drive every value from `SongClock`, not from started animations. Any moment should always look the same, which makes pausing and skipping correct for free.
- [x] Build Rise, Pop and Sweep from the motion spec. Letters never change width.
- [x] Lay out each line once, choose a size that stays clear of the cut-out, and keep every word in place.
- [x] Add the held-note glow in the album's colour.
- [x] Animate the old line up, smaller and out.
- [x] Use the system font for scripts Figtree doesn't cover. Support right-to-left lines.
- [x] Add the Lyrics setting: Rise, Pop or Sweep. In right-to-left lines, Sweep runs right to left.
- [x] Offer the current line to VoiceOver, without announcing every word.

## Checks

- [x] Pausing mid-word freezes it exactly.
- [x] Skipping back into a line shows the right state at once. *Every look is worked out from the song's position alone.*
- [ ] Fast rap, slow ballad, and one song each in Spanish and Japanese all look right. *Spanish, Japanese and Arabic look right with invented words. Not yet seen with real songs.*
- [ ] Words stay easy to read over the palest and busiest covers you own. *Yes on 16 real covers. The palest gave 7.8:1 contrast for the word being sung and 5.8:1 for sung words. The rest of your library isn't checked.*
- [x] No word shifts sideways after its line appears.
- [ ] Steady 60 fps with everything on. *Yes on the Sceptre. The MacBook averages over 90 but isn't steady.*

**Done when:** a held note gives you the feeling the reel did. **Then stop for your check-in.**

## How to see it

Play a song. Since step 8, the words appear by themselves. Change how words arrive in **View > Lyrics**: Rise, Pop or Sweep. `[` and `]` still move the words sooner or later.

## Results, 27 December

- **Speed test:** passed, so the words use Apple's own text drawing. With one 164-size word blurring in and glowing on repeat, the Sceptre held 110 frames a second, with 0 or 1 late in every 220.
- **Not measured:** the exact graphics time of the text by itself, because macOS doesn't report it. The 6 ms limit was judged from frames arriving on time and the graphics chip being 17 to 30% busy.
- **A full lap of pretend songs:** 17 of 7,856 frames were late.
- **MacBook:** 93 to 107 frames a second with the glowing word, and 11 to 24% of frames late. [Step 10](step-10-polish.md) deals with this.
- **Tests:** 132 pass. One steps through 32 seconds of singing, 2 ms at a time, in all three styles, and checks that nothing jumps.

## Changed from the plan

- The old line starts to leave 0.18 s before the new one, not 0.1, and up to 0.3 s before if the singer has finished it. In 12 real songs, 74% of line changes had no gap in the singing, and at 0.1 s the lines touched.
- In long gaps the title fades in and out. Lyrics that arrive late, or are swapped, fade in too.

## Known limits

- Only word-timed songs get the glow. Line-timed songs have estimated words, and a glow at the wrong moment looks worse than none.
- A word only glows if the file says when it ends. In 12 real songs, 142 held notes do. Another 107 long words might be notes or silences, so they don't glow. In *HUMBLE.* and the YOASOBI song, nothing glows.
- VoiceOver can read the current line. It hasn't been tried with VoiceOver turned on.
