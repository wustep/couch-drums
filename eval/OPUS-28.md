# Opus round 28 · Fixes from a fresh read of rounds 22 to 27

**Changing a pad while you play no longer undoes Follow camera shifts.** An independent review found this and seven smaller problems. It found no crashes or lost settings. The real score is still 108 of 277, because the recordings never change a pad partway through.

## The one that affects accuracy

If the camera had moved, the outlines followed it. Then learning, renaming or adjusting a pad restarted the tracker with the outlines back where they were drawn, and it took the moved picture as the new starting point. They stayed in the wrong place until the camera was restarted or the outlines were redrawn.

The tracker now keeps its first picture when the outlines themselves haven't changed. Moving an outline, choosing another setup or restarting the camera still starts fresh. A new test shifts a picture, edits a pad, and checks that the outline stays put and still returns when the picture does.

## Smaller fixes

- **iPhone sliders:** scrolling with a finger on a slider could change its value. The iPhone now uses the system slider.
- **Camera only:** Settings said "Go live" when you already were. It now offers **Turn on Mic + camera**, or says the mic is off for the app.
- **Paired iPhone:** changing the trigger, camera or audio device dropped the pairing. It now stays.
- **Speaker check:** the **Checked** tick goes away when the values it measured change. A failed check started from Settings during setup now says so.
- **Scrape check:** notes while sliding were counted twice, as extra and as sliding.
- **Felt:** the main screen kept offering it after you deleted it. Missing kits are in the **Sounds** kit list.
- **Mac keys:** Esc closes Settings, Setups, Sounds and check results. ⌘, opens Settings, ⌘O Setups and ⌘K Sounds.

Check results also use the same title bar as the other sheets.

## Checks

- Both apps build. 293 Swift tests pass and 1 is skipped. 165 Python tests pass. The offscreen controller checks pass, with new ones for the speaker tick and message.
- Real recordings: 108 of 277 at 64 frames and 103 at 32, with no note different.
- Of 419 pictures compared, only check results changed. Six new pictures cover Camera only.
- Esc was tested with the same button arrangement in a window that is never shown.
- **Not tested:** keeping a real iPhone paired through a restart, the iPhone slider's look and feel, and the new menu keys in the running app. iPhone pictures are drawn on a Mac and still show the Mac slider.
