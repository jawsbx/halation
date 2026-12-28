# Step 11: Wallpaper

Shows the room as the desktop background, with your icons, menu bar, Dock and windows on top.

**Built on 27 December.** The code is in `App/Wallpaper.swift` and `App/RoomWindow.swift`.

## How it works

| Part | What it does |
| --- | --- |
| Window | Sits above macOS's own wallpaper and below the desktop icons, on every space. Your real wallpaper isn't changed |
| Clicks | Go to the desktop and its icons, never to the room |
| Menu bar item | Song name, play or pause, next, previous, Tune, full screen, window, quit |
| Tune | Opens in a small window of its own, top right |
| Switching | **Show as** in Tune, or Control-Command-W |
| Next launch | Wallpaper is remembered |
| Setup | Comes forward as full screen, because it has buttons, then goes back |
| Display sleep | A wallpaper never keeps the display on. Full screen still does |
| Displays | One at a time, picked under Display in Tune |

## Checked

- [x] 168 tests pass, including the real window's layer, clicks passing through, Tune's place and keys, and setup coming forward.
- [x] The installed app, on the Sceptre: directly below Finder's icons and above macOS's wallpaper.
- [x] It stops drawing on a display where no desktop is showing.
- [x] CPU: about 28% of one core over 10 seconds of singing, without the beat.

## Not checked

- [ ] How it looks behind real icons, and whether the menu bar's text is easy to read over it
- [ ] Moving between spaces, Mission Control and Show Desktop
- [ ] The MacBook's desktop. An app was in full screen there

## Known limit

A window that covers nearly all of the desktop doesn't stop the drawing, because a strip still shows behind the menu bar.
