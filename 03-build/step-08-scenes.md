# Step 8: Scenes

**Result:** the room moves between cover, words and collage by itself.

**Status: built on 27 December. You approved it the same day.**

**Read first:** [scene timing](../01-design/motion-spec.md)

## Tasks

- [x] Build `SceneDirector` as a plain function: song position, lyric gaps and settings go in, the wanted scene comes out. The dissolve handles the rest.
- [x] Add the timing rules. Look ahead in the lyrics so the dissolve starts 2.4 s before the first word.
- [x] Hold each scene for at least 3 seconds after its fade finishes, to avoid flicker between short gaps. *Within a song's plan. Skipping, or lyrics that arrive late, can change the scene sooner.*
- [x] Choose when to fade to another cover, using the timing rules.
- [x] Add manual choice (Cover, Words, Collage, Auto). Every button press uses the dissolve.
- [x] If singing starts within 8.4 seconds, open in the Words scene, with the title on its small paper scrap at bottom left (as in the collage frame) until 6 seconds have passed. The large title and lyrics never overlap.
- [x] Add the paused and stopped looks.

## Checks

- [x] Songs with a long intro, instant vocals, a long solo, no vocals and no lyrics all behave.
- [x] Press all four scene buttons quickly in any order. The picture always fades, and never jumps, flashes or restarts.
- [x] Pressing a scene button never makes the lyric line or cover jump. *Proved with pretend button presses, not yet by eye.*
- [x] Skipping into any point lands in the right scene.
- [x] Unit tests cover each rule using the fake Spotify link.

**Done when:** you can play an album without touching anything and nothing looks wrong. *Needs you to play one.*

## How to see it

Play any song. The room follows it by itself. Press `1`, `2` or `3` to pick Cover, Words or Collage, and `0` for Auto. Your choice stays until you press `0` or reopen Halation. The same choices are in **View > Scene**.

## How a song is planned

As soon as the lyrics are known, the whole song's scenes are worked out. The song's position alone picks the scene, so skipping always lands in the right one.

| Song | What happens |
| --- | --- |
| Intro of 8.4 s or longer | Cover, then Words 2.4 s before the first word |
| Singing starts sooner | Opens on Words, with the title on a paper scrap for the first 6 s |
| Over 14 s without singing | Collage after 5 s, then Words 2.4 s before the next word |
| A long ending | Collage until the end |
| No lyrics, or instrumental | Cover for 30 s, then Collage for 45 s, taking turns |
| Advert | Cover only |

Another cover can fade in once the last one has been up for 30 s in Collage, or 45 s elsewhere. If a title hides the face at first, the face gets its moment before that. It never does so while a line is on screen, in the first 30 s, in the last 10 s, or close to a scene change.

## Results, 27 December

- **16 real songs planned:** 8 open on the cover and 8 on their words. *Let It Happen* has the most changes, with collages for its solos.
- **Live:** one 62-second pretend song changed scenes by itself at the planned moments. Another window covered the room during its first change to Words, so that one wasn't drawn.
- **New songs:** in a full lap of pretend songs with 1.7 s lookups, every song change to one that sings at once opened straight on Words. 19 of 8,743 frames were late.
- **Tests:** 142 pass. One plans 400 invented songs and checks that somebody singing is always in Words, and that every scene lasts at least 6 seconds. Another presses scene buttons 60 times in quick succession.

## Changed from the plan

- Songs that start singing within 8.4 s open on Words, not 6 s. In between, the cover would have been gone too soon to enjoy.
- The large title no longer flashes up when Words arrives just before the singing.
- A new song waits up to 3 s for its lyrics before its picture appears. The old picture fades out as usual meanwhile. The first song after opening Halation doesn't wait, so it may show its cover before its words.
- A Collage with under 12 s left opens on the face, on covers where the title would come first.
- Songs without lyrics get Collage too, as the design brief says. The motion spec only had Cover.
