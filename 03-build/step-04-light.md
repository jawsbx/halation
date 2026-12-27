# Step 4: Light

**Result:** the edge light, travelling one lap per song and swelling with the beat.

**Status: built on 27 December, and you gave the go-ahead for step 5 the same day.** Items still unticked below haven't been confirmed one by one.

**Read first:** [motion spec, Light](../01-design/motion-spec.md). Frame: [how the light works](../01-design/frames/MotionLight.jpg)

## Tasks

- [x] Set up the Metal view, timed to each display's own refresh rate.
- [x] In the shader, work out each pixel's distance to the edge and its place along the path (0–1 from top centre, clockwise).
- [x] Draw the core line from that distance. Draw the bleed and spill very small (a half and a quarter of 720p), then blur them. That's just as cheap as a formula and has no seams in the corners.
- [x] Draw the head with a tail that fades, and the trail behind it. Both use the one album colour.
- [x] Cap the tail at the distance travelled.
- [x] Add slight noise to the spill so dark gradients don't show bands on the Sceptre.
- [ ] Follow the MacBook's rounded corners. The Sceptre has square corners. The MacBook uses the storyboard's small rounded corner, which still needs checking against its real corners with you.
- [x] Add skipping, paused behaviour, and the song change: old light fades out, new one fades in.
- [x] Add Drift and Still. They're in the menu under View, then Light, until step 9 adds the Tune panel.
- [x] On the XDR display, let the core go brighter than normal white by up to 1.6×. It's off by default, in the menu under View. Not looked at on the display yet.
- [x] Use one fixed red for every song until step 5 reads real covers.

## Checks

- [x] The head is at bottom centre exactly halfway through a song.
- [ ] No visible steps in the tail and no banding in a dark room. The pictures show none. Your eyes on the real displays decide.
- [x] A new song never shows a line behind the starting point. The soft glow spreads slightly past it, as in the storyboard.
- [x] GPU time under 2 ms a frame on both displays. On average 1.4 ms on the MacBook at 120 frames a second, and 0.65 ms on the Sceptre at 110. Single frames reached 4.7 ms on the MacBook, which still fits in a frame.

**Done when:** you could tell roughly how far through a song you are from across the room.

- [ ] The light and the words look right together on screen. macOS doesn't let Claude take a picture of the window, so only you can check.
- [ ] The light moves and pulses with real music.

## How close it is to the storyboard

Twelve positions were drawn by Halation and by the storyboard's own formula. The soft glow differs by less than half a brightness level out of 255 on average. The biggest differences are at the corners, by up to 29 levels at single points. The storyboard's tail had faint steps. Halation's is one smooth fade.
