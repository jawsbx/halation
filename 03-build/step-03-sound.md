# Step 3: Sound

**Result:** a plain test meter with 24 levels, and a beat dot, moving to Spotify's audio. This is for checking only and never appears in the finished app.

**This is the riskiest step.** If the tap can't be made reliable, we need to know before building visuals on it.

**Status: built on 27 December and hearing real music. You confirmed the meter. The unticked checks below are still open.**

## What the sound test showed (27 December)

A small test app in [05-sound-test](../05-sound-test/) listens to Spotify and shows a plain meter. It isn't part of Halation, but its beat finder and Spotify link can be reused here.

| Question | Result |
| --- | --- |
| Can we hear Spotify? | **Yes.** 48 kHz stereo, with no gaps in 88 seconds of music |
| Is it only Spotify? | **Yes.** Another app kept playing while Spotify was paused, and the meter read zero |
| Which process makes the sound? | The main Spotify app, not a helper. Match any bundle ID starting with `com.spotify.client` anyway |
| Do we need the speakers in the private device? | No. A device holding only the tap works, so a headset's microphone is never involved |
| Does it reconnect after pausing or reopening the test app? | Yes |
| Are beats found correctly? | On made-up songs: every main beat, about 10 ms after the hit, with 3% extras or fewer. On real music: **yes, you confirmed the dot is in time** (27 December). The five-style check below still applies to the finished step |
| Spotify restarted, or the output changed? | **Not tested yet** |

**The privacy dot.** While any app listens to sound, macOS shows a small dot in the top right corner of every display, above everything else. It was there during the sound test and went away when the test closed. Halation will cause it whenever it follows the beat.

- Halation must not try to cover or remove it. It's a macOS safety feature.
- Apple offers a [setting that hides it on external displays](https://support.apple.com/118449) while an app is in full screen. It includes a step in macOS Recovery and affects every app, so it's your choice and yours to do. It can't be hidden on the main display.
- Not known yet: whether Apple's setting counts Halation's window as full screen.

What to carry over:

- Compare each rise with the loudest moment in the **50 ms** before it. Comparing with an average gave up to 74% false beats, because a kick drum's tail and the bass briefly cancel out.
- Bring outputs above 64 kHz down to about 48 kHz first, so every speaker behaves the same.
- Don't show or rely on a tempo number. On a 64-a-minute song it counted the triplets and read 192. Use the beats themselves.
- The first start takes a few seconds, because it waits for your answer to macOS. After that it takes about 30 ms. Halation starts it off the main thread, so the window never freezes.

## Prove these first

| Question | How |
| --- | --- |
| Which process makes Spotify's sound? | It may be a helper, not the main app. List audio processes while music plays and match by bundle ID |
| Does the tap survive a Spotify restart or an output change? | Quit and reopen Spotify, connect AirPods, unplug the monitor |
| Does the tap return real audio? | Check that levels aren't zero. A refused permission can look like silence |

**Fallback:** tap all system audio except Halation's own. It works the same way, but other sounds will also move the light.

## Tasks

- [x] Create a process tap for Spotify, unmuted, and read it through a private aggregate device.
- [x] In the audio callback, only copy samples into a ring buffer.
- [x] Reuse the analyser from the sound test. Every 11 ms, analyse the latest 2,048 samples (1,024 for the beat) with Accelerate's FFT.
- [x] Group results into 24 bands from 40 Hz to 14 kHz, spaced the way hearing works.
- [x] Level each band automatically over about 8 seconds, so quiet and loud songs both move.
- [x] Smooth with a fast rise (about 10 ms) and slower fall (about 180 ms).
- [x] Find beats from sudden rises in low-band energy against the 50 ms before. Ignore a second beat within 180 ms.
- [x] Limit strong pulses to three a second.
- [x] Rebuild the tap when the output device or Spotify's process changes. Written, but not tried with real speakers or a Spotify restart yet.
- [ ] Look at the privacy dot on the black room with you, and decide whether to live with it, use Apple's setting, or turn the beat off.
- [x] Release the tap on quit and when paused for over 10 seconds. This also removes the privacy dot.
- [x] Record short analysis results (numbers only, not audio) as test fixtures. 25 seconds of a real song, in `Tests/RealSong.json`.

## Checks

- [ ] You confirmed the meter overall, but not style by style. The beat dot matches your foot-tap on five songs in different styles.
- [ ] A quiet acoustic song still moves the meter.
- [ ] A notification sound doesn't move anything. Another app's sound didn't in the sound test, but a real notification hasn't been tried.
- [ ] Music sounds exactly the same with Halation open.
- [ ] 1 hour of play with 5 output changes, with no crash and no silence.

**Done when:** the meter feels connected to the music. **Then stop for your check-in.**
