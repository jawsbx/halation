# Step 9: Controls and setup

**Result:** controls, the Tune panel, first run and every error state.

**Status: built on 27 December. You approved it the same day.**

**Read first:** [screens and copy](../01-design/screens-and-copy.md). Frames: [Controls](../01-design/frames/Controls.jpg), [Tune](../01-design/frames/Tune.jpg), [First run](../01-design/frames/FirstRun.jpg)

## Tasks

- [x] Controls appear on mouse move or key press and leave after 3 seconds, except when focused or paused.
- [x] Update the play button at once, then confirm with Spotify.
- [x] Build the Tune panel. Changes apply live and are remembered.
- [x] First run: ask for each permission only after its button is clicked.
- [x] Build every state in the copy table, including the ones without a frame.
- [x] Add the keyboard shortcuts.
- [x] Add a menu: display, look up lyrics, try other lyrics, album colour, hide this cover, clear saved files.
- [x] Keep the screen awake only while music plays and Halation is showing.
- [x] Label everything for VoiceOver, show clear focus rings, and follow Reduce Motion.

## Checks

- [x] Everything works by keyboard alone.
- [ ] *Needs you.* Refuse each permission, then allow it in System Settings. The app recovers without a restart, or says a restart is needed.
- [x] The Mac sleeps normally after pausing. *Halation lets go of the display as soon as the song pauses. Not yet left long enough to watch it sleep.*
- [x] All text matches the copy table.

**Done when:** you could delete the app's settings, start again and never feel stuck.

## How to use it

| Do this | What happens |
| --- | --- |
| Move the mouse over the room, or press a key | The bar appears for 3 seconds. It stays while paused, while Tune is open, or with VoiceOver on |
| `T`, or the last button on the bar | Opens and closes Tune |
| `Tab` | Moves through the buttons. `Space` or `Return` presses one. `Left` and `Right` change a row |
| `Escape` | Closes Tune, then lets go of the button you're on, then leaves full screen |
| **Halation > Set Up Again…** | Shows the first-time screen again |
| **Halation > Clear Saved Covers and Lyrics** | Deletes only what can be fetched again. Your choices stay |

## Decided while building

- **Glow** runs from 0 to 150%. 100% is the look you approved. It changes only the soft light, never the thin line.
- **Setup finishes by itself** two seconds after Spotify's sound first arrives. You can also leave it with "Continue without the beat".
- **macOS never says whether audio was refused.** Halation treats 4 seconds of silence while Spotify plays as a refusal. It tries again each time you come back to it.
- **The play button** changes at once. If Spotify hasn't agreed within 1.5 seconds, it changes back.
- **The no-lyrics line** lost "Staying on the cover", because the collage takes turns with the cover since step 8. It shows once per song, for about 8 seconds.

## Results, 27 December

- **Tests:** all pass. They send real key presses and mouse clicks through the window, and read every button's name the way VoiceOver does.
- **Speed:** on the MacBook display, 0 to 2 frames in about 240 were late, the same with Tune open or closed.
- **Display sleep:** macOS listed Halation as keeping the display awake while a song played, and no longer did once it paused.
- **Not tried yet:** the bar's play, pause and skip against your real Spotify, refusing a permission for real, listening with VoiceOver itself, and macOS's questions on a Mac that has never seen Halation.
