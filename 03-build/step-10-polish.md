# Step 10: Polish

**Result:** a finished app in your Applications folder.

**Status:** installed on 27 December 2026. The hour-long run passed, apart from CPU. Your own checks are still open.

**Read first:** [test plan](../04-quality/test-plan.md)

## Tasks

- [ ] Measure frame time, CPU, GPU, memory and energy with Instruments. Fix the largest cost first. *Frame time, CPU and memory measured without Instruments. The largest cost is fixed. GPU use and energy aren't measured.*
- [x] Hold 120 frames a second on the MacBook. In step 5, Words ran at 80 to 95 there. In step 7, with a glowing word, 93 to 107.
- [x] Drop to 30 fps in quiet, slow moments. Stop drawing when paused and settled, or hidden.
- [x] Delay the light by what the speakers report, as the words already are.
- [ ] *Needs you.* Check it with Bluetooth headphones.
- [ ] Tune glow and timing in a dark room on both displays.
- [ ] Compare side by side with the reel for mood, not for matching details.
- [x] Add an app icon: a black square with one lit edge.
- [x] Build a release version and copy it to Applications.
- [ ] Run the whole test plan.

## Checks

- [ ] All targets in the [brief](../00-brief/design-brief.md) are met, or the misses are written down with a reason.
- [ ] The 100-song shuffle in the test plan passes.
- [ ] 4 hours of play without a restart.

## Results, 27 December 2026

**Late frames.** The room and the words went to the display separately and held each other up. They now go together.

| Test on pretend songs | Before | After |
| --- | --- | --- |
| MacBook, words | 2 to 24% late | 0 to 0.8% |
| MacBook, large glowing word | 5 to 17% late | 0 to 0.5% |
| Sceptre, large glowing word | not measured alone | 0.2 to 0.3% |

- The light and words move at the display's full rate: 120 on the MacBook, 110 on the Sceptre. The picture behind them is redrawn 30 to 60 times a second.
- **Slower when it can be:** 60 on the MacBook and 55 on the Sceptre without beats or words, about 30 when very quiet or paused.
- **Light:** only the edges are drawn. A test proves nothing is missing further in.
- **Beat:** waits for the delay the speakers report, up to half a second. Tested with made-up times, not with real headphones.
- **Drift** now rests during a pause.
- **Bar and Tune panel** are 35% smaller than first designed, as you asked.
- **CPU:** single readings ran from 4% of one core on a quiet cover to 49% just after opening. The brief's target is under 10% and doesn't say of what. As a share of one core, it's missed while words or beats move.
- **Tests:** 161 pass.

### Hour-long run

Passed on the MacBook at full size, with a new pretend song about every 12 seconds.

- **Late frames:** 220 of 433,380, or 0.05%.
- **Memory:** level. 528 MB at minute 10 and 565 MB at minute 60, moving between 503 and 648 MB with no steady climb.
- **CPU:** about 40% of one core on average from minute 10 on. That misses the brief's 10% if it means one core.
- **Crashes or logged errors:** none.
- **Limits:** a few pretend songs over and over, without real sound or the real Spotify. It can't prove the 4-hour target. The bar and Tune panel were made smaller after it started.

### Lower processor use

Halation was redrawing things that hadn't visibly moved. It now redraws the light when it has moved about half a pixel or changed by about one step of brightness, the picture 30 times a second unless it's fading, panning or on a beat, and the words only when they've changed enough to see. The rules are in `Drawing/Redraw.swift`.

Old and new, on the same pretend 200-second song:

| Test | CPU, share of one core | Work done (instructions) |
| --- | --- | --- |
| MacBook, cover with beats | 29% to 20% | 38% less |
| MacBook, words sung without a break | 38% to 38% | 33% less |
| Sceptre, words sung without a break | 41% to 40% | 33% less |

- **Why the share barely moves for words:** macOS moved the lighter work to its slower, low-power cores, where it takes longer.
- **Late frames:** none in these runs, and 3 of 2,636 while changing scenes and skipping.
- **Installed copy with real music on the Sceptre:** 30% before, 19 to 21% after. Different moments of the music, so only a rough comparison.
- **The brief's 10%** is still missed. What's left is mostly drawing words, light and beats at the display's full rate. On 27 December you chose to keep that smoothness and accept the miss, so don't lower the rate to save CPU.
- **Earlier numbers were too high for covers:** the pretend songs last 14 seconds, so the light ran about 15 times faster than it does in a real song.
- **Tests:** 166 pass.
- The hour-long run was not repeated after this change.

**Done when:** you leave it on for a whole evening because you want to.
