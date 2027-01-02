# Opus round 9 · One less setup step

**Setup no longer asks for three claps.** In replay, the step overestimated the camera delay and made playing worse or no better. Setup is now three steps: place the outlines, check the speaker, learn the pads.

Tracking is unchanged, so **the real score is still 108 of 277.**

## What the claps did

The app needs to know how old each camera frame is. Most cameras say when a frame was taken, and the app uses that automatically. The clap step replaced it with one fixed number: the time from the sound to the frame with the most movement in the next 320 ms.

I ran that rule on the first three guide taps of each scene, where the true delay is known. On the real recordings the estimate was typically **about 150 ms too long**, and up to 268 ms. The most movement often comes from the hand lifting away, not from the hit.

Notes on the right pad at 64 frames, each pair scored on the same playing:

| Camera delay | Real, automatic | Real, claps | Generated, automatic | Generated, claps |
|---|---|---|---|---|
| 0 ms | 87 of 238 | 75 | 2634 of 2956 | 2477 |
| 30 ms | 91 of 238 | 87 | 2164 of 2956 | 2116 |
| 50 ms | 118 of 277 | 120 | 1809 of 2956 | 1814 |
| 80 ms | 133 of 277 | 130 | 1574 of 2956 | 1582 |

- **Claps mostly hurt with a fast camera.** From 50 ms the two are nearly equal.
- Across all 68 real conditions, claps gained at most 2 notes and lost up to 9.
- One recording has too few usable taps at 0 and 30 ms, so it is left out of both columns there.
- The 32-frame results show the same pattern and are in the [ledger](opus9/claps.csv).

## What changed

- **The clap step is gone from setup.**
- **Settings → Camera** offers the claps only when a camera doesn't report frame times. There, claps did better than nothing in generated scenes at 80 ms (1582 against 1421). On the real recordings they did not.
- **A lag saved by earlier claps stays until you change it.** **Use automatic lag** in the same place clears it.
- **The speaker result now follows the player to a new layout.** Each layout stored its own, so changing layout silently went back to the default. [Round 8](OPUS-8.md) showed why that matters with a loud speaker. A layout that already has its own result keeps it.

## Limits

- **These were taps, not claps.** Two hands meeting may give a different estimate. I had no recorded claps to test.
- The replay knows the exact frame times. A camera that reports wrong times would make automatic worse than shown here.
- I set out to keep the clap result when changing layout, and found this while measuring what losing it would cost. There was no rule fixed in advance for removing the step.

## Checks

- The [runner](clap_timing.py) writes totals only. Its automatic results with no delay match the Round 47 ledger for all nine recordings at both sizes.
- 271 Swift tests pass, one of them new, and one study is skipped by default. 153 Python tests pass, three of them new.
- An offscreen controller check covers the three steps, claps started from Settings, the speaker result on two layout changes, and a camera with and without frame times.
- Both apps build. Only the setup and Camera settings screens changed.
- **Not tested:** a live camera, mic or speaker.
