# Step 5: Cover

**Result:** the album fills the room. Its cover becomes a torn-paper collage, its main colour drives the light, and other covers fade in when they exist.

**Status: built on 27 December. You approved it the same day.** It has played your real songs on the Sceptre. macOS doesn't let Claude take a picture of the window, so its screens were judged from pictures drawn by the same code.

**Read first:** [motion spec, Collage](../01-design/motion-spec.md), [colours and mixed media](../01-design/visual-system.md), [finding other covers](../02-architecture/data-and-timing.md). Frames: [how the collage is made](../01-design/frames/MotionCollage.jpg), [how the album takes over](../01-design/frames/AlbumArt.jpg)

## Prove these first

**Cut-outs.** Run the subject cut-out on 30 covers: 10 albums, 10 EPs and 10 singles, taken from a shuffle rather than hand-picked. Count how many are clean, how many need the clean-up rules, and how many must fall back to the torn print. If over half fall back, stop and decide together before building the collage.

**Titles.** On the same 30 covers, count which have lettering over or above the artist, and how often it's found and separated cleanly. Early tests on real covers: *DAMN.* and *Blonde* worked, and *Rumours* was too thin.

**Picture size.** Check the pixel size of the cover the Spotify app provides. Filling the Sceptre enlarges it to 1920 wide, so a small one will look soft. If it does, use a larger archive copy of the **same** cover for the background only. Keep taking the colour from Spotify's copy.

### Results

| Question | Result |
| --- | --- |
| Cut-outs on 30 random covers, recounted with the final rules | 21 cut out, 9 use the plain torn print. The limit was half. By eye, about 17 of the 21 are clean and 4 are rough |
| Titles on the same covers | Separated on 3. Unclear ones stay on the print. *DAMN.* and *Blonde* work, and *Rumours* stays as printed |
| Size of Spotify's cover | 640 × 640. Filling the Sceptre makes it a little soft. The film grain hides some of it, so no larger copy is fetched yet. Judge it from the sofa |
| Time to study a new cover | Usually 0.3 to 1 second, while the plain print shows |
| Drawing against the storyboard | Eight frames differ by 0.9 to 1.8 brightness levels out of 255 on average |

## Tasks

- [x] Download the cover from the address Spotify gives. Save it by address.
- [x] Fade in only when fully loaded. Until then, show title and light.
- [x] Build every fallback in the brief's table, including the paper look for a song with no cover. Each part must be able to fail alone.
- [x] Follow the first-play order in data and timing.
- [x] Pick the album colour with the rules in the visual system. Save it with the cover. Add a per-album override.
- [x] Cut out the subject with Vision's foreground mask. Apply the clean-up, edge and reject rules. Trace its outline. Save all of it with the cover.
- [x] Find lettering that covers the artist or sits above them. Cut out each letter with its own white line, in front of the artist, using the rules in the visual system.
- [x] Find faces on the cover, and move the Collage view by the rules in the motion spec.
- [x] Make the blurred copy of the cover that sits under every scene, darkest on the left.
- [x] Draw the torn print: shadow, album-colour strip, cream fibre, picture.
- [x] Draw the cut-out with its cream rim and shadow.
- [x] Draw the marks: chalk outlines, sound line, dots, rings and doodles. Redraw them 10 times a second into their own layer, and reuse it between redraws.
- [x] Keep every mark behind the cut-out, except its own outline.
- [x] Connect the sound line to the 24 bands, smoothly joined.
- [x] Lay out the three scenes: Cover, Words and Collage.
- [x] Lay paper texture and grain over the finished picture.
- [x] Build the lookup for other covers. Identify it as `Halation/0.1`. **MusicBrainz also asks for contact details. Never add your name or email without asking you.**
- [x] Build the dissolve. Use the same one for other covers and new songs. The blurred covers cross-fade while the sharp picture is out.
- [x] Add the Other covers switch, and "Hide this cover" in the menu.
- [x] Add the Marks setting: Full, Light and Off.

## Checks

- [ ] Nothing looks blocky or jagged at Sceptre size, from the sofa or close up.
- [x] With no sound, the chalk line rests nearly straight and the rings stop.
- [x] A cover with no clear subject still looks finished.
- [ ] Shuffle through 30 songs you've never played with Halation. All look finished with no fixing. The 30 random covers were pictures only. A few of your own songs have played so far.
- [x] Searching the code finds no album, artist or song names outside the test fixtures.
- [x] No mark ever crosses a face.
- [x] *DAMN.* shows its whole title, full stop included, with a white line around every letter. No letter is chopped. The cover itself trims the right side of the full stop, so its line stops there too.
- [x] In Collage, *DAMN.* opens on the full title and drifts down until his whole face shows, beard included.
- [ ] On the 30 covers, every face that's found is fully visible at some point in Collage. Proven on hundreds of made-up face positions, not on each of the 30. A close-up taller than the screen loses its chin, never its eyes.
- [ ] The clock never covers a cover's lettering. It moves for cut-out titles and faces. Lettering left on the print can still end up under it.
- [x] Two sharp pictures never show at once, even when skipping quickly.
- [ ] On the same 30 covers, the colour is the one you'd name. Add black-and-white, nearly black, nearly white and very busy covers if the shuffle missed them. Looked right on every screen viewed, but not judged one by one on all 30.
- [x] On *DAMN.*, the red title shows in the cover and collage scenes, the hair has no spikes, and words stay clear of the white shirt.
- [x] *DAMN.* gives red. *Rumours* gives a soft neutral.
- [x] An album with one cover looks finished, with nothing missing.
- [x] The song always opens on Spotify's cover, and the glow doesn't change when another cover appears.
- [ ] Check the alternates found for 20 of your albums. Record how many are wrong, near-copies or poor scans. Five checked: four have other covers, all from the right album, and *Blonde* has none. None were wrong. One was a near-copy: *Rumours* inside a black "Super Deluxe" frame. Use Hide This Cover for those. One was only 429 pixels wide, so anything under 600 is now left out.
- [x] With Other covers off, no requests go to MusicBrainz or the archive.
- [x] Skipping quickly through 10 songs always ends on the right cover.
- [ ] No white flash from pale covers. Needs your eyes.

**Done when:** you could guess the album from the doorway. **Then stop for your check-in.**

## Speed

| Display | Frames a second | Graphics time a frame |
| --- | --- | --- |
| Sceptre | 110, its full rate, with your real music | About 1 to 1.5 ms, or up to 8 ms when macOS runs the graphics chip slowly |
| MacBook, Cover and Collage | Settles at its full 120, after several seconds at 80 to 115 | About 2.4 ms once settled |
| MacBook, Words | **80 to 95. It didn't reach 120 in the 9 seconds measured** | About 6 ms, for the same reason |

The picture is redrawn 60 times a second and the light at the display's full rate. Getting the MacBook to hold 120 is in [step 10](step-10-polish.md).

## Good to know

- **After each new version, macOS asks again whether Halation may listen.** Until you allow it, the room shows but doesn't move to the beat.
- **MusicBrainz is often busy.** Other covers can take half a minute, or wait until the next time you play the album. It asks apps for contact details, which might help. Halation sends none unless you decide to add them.
- **Keys:** 1 for Cover, 2 for Words, 3 for Collage. The rest is in the View menu.
