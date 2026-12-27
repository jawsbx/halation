# Step 1: App window

**Result:** a pure black full-screen window on the display you pick.

**Read first:** [system overview](../02-architecture/system-overview.md)

**Status: built on 27 December. A few checks need your eyes and the real cable.**

## Tasks

- [x] Create the Xcode project `Halation`: Swift, macOS 26, App Sandbox off.
- [ ] Sign it with your personal development identity. **Waiting on you:** this Mac doesn't have one yet. In Xcode, open Settings, then Accounts, and add your Apple account. Until then it runs fine, but macOS may ask for permissions again after each rebuild, from step 2 on.
- [x] Start a git repository with a `.gitignore` for Xcode files. Nothing is committed yet.
- [x] Add the folders from the system overview.
- [x] Bundle Figtree (variable font) with its licence file.
- [x] Open a borderless black window that covers the whole display, including behind the notch.
- [x] Choose the display: Sceptre if connected, else the built-in one. Remember the choice by display ID.
- [x] Handle a display being unplugged: move to the remaining one without quitting, and go back when it returns.
- [x] Hide the mouse pointer after 3 seconds without movement.
- [x] Escape leaves full screen. Command-Q quits. Control-Command-F goes back to full screen.
- [x] Add a debug overlay (press D) showing frame rate and the latest values from each part.

## Checks

- [x] Covers every point of either display, with no menu bar or Dock above it. Checked against macOS's own window list.
- [x] Looks right on both displays. You confirmed it.
- [x] Moves to the MacBook when the Sceptre goes away, and back again. Checked with a pretend unplug.
- [ ] The same with the real cable, within 2 seconds.
- [x] The pointer hides after 3 seconds.
- [ ] It comes back as soon as the mouse moves.
- [x] Escape shrinks the room to a small window, and full screen comes back over the same display.
- [x] Opens over an app that's already in full screen on the same display.
- [x] Steps behind when you use another app on that display, and stays on top while you use the other display.

**Done when:** you can open the app on either display and see nothing but black.

## Learned while building

- **Opening over a full-screen app:** macOS only allows it if the window is first shown while Halation is a background app. It becomes a normal app 0.4 seconds later. Don't change that order in `HalationApp.swift`.
- **Stepping aside:** the window has to go below the normal level. At the normal level it still covers an app that's in full screen.
- **Privacy dot (step 3):** macOS draws a small dot in the top right corner of every display while any app listens to sound. Halation doesn't listen yet, so the room is fully black for now. See [step 3](step-03-sound.md).
- **Permission requests:** the room drops to the normal level while macOS asks, so the question is never hidden. It worked in step 2.
