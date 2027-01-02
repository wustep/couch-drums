# Opus round 16 · Reading the whole branch for bugs

Fifteen rounds had each been checked one at a time. This round I read the combined changes to the audio engine, the app controller, saved data and camera tracking, looking for problems that screenshots and replays can't show. I found two bugs and one gap, and fixed all three. There are no new features. Tracking is unchanged: the nine real recordings still give **108 of 277** (103 with 32-frame audio blocks), and no row differs from round 9.

## What I fixed

**1. Tapping during the speaker check could play drums over its clicks.** This came from my round 14 change. The engine ignores the mic for 240 ms after each click, but the next click can come slightly later. A tap in that gap played a drum sound over the next click. In a generated room with a knock every 0.23 seconds:

| | Drum sounds during the check | Clicks needed |
|---|---|---|
| Before | 4 | 6 or 7 |
| After | 0 | 3 |

The delay it found was right both ways. Round 14's tests missed this because no pad was in focus, so nothing could play. The mic no longer triggers notes during the check, which is how the latency test already worked.

**2. One unreadable setup could erase all the others.** Saved setups loaded as a single list. If one couldn't be decoded, for example because it used a kit from a newer version, the app started over with the templates, and the next save replaced the file. This was already there before this branch. Each setup now loads separately. If any is left out, the original file is first copied to `library-unread.json` in the same folder.

**3. Nothing asked the system to keep the screen on.** The iPhone app stops playing when it goes to the background, and nobody touches the screen while a loop or the click is running. The app now keeps the screen on during live play, loops, the click and phone pairing, then lets it sleep again.

I don't know how often the third one happened. I first assumed it also stopped live play. A search result then suggested that iOS already keeps the screen on while the camera runs, but I couldn't open the [Apple forum thread](https://developer.apple.com/forums/thread/827599) to confirm it.

## Limits

- **The screen setting has not been tried on a device.** The tests only cover when it turns on and off. Start a loop on an iPhone with Auto-Lock at 30 seconds and leave it alone for a minute.
- I read the changes to `Apps/`, `Sources/CouchDrumsCore/` and `Sources/DrumDSP/`, but not every file as closely. The recording, MIDI and check-result code got the lightest read.

## Checks

- 280 Swift tests pass and one study is skipped by default. Five are new. 157 Python tests pass. Both apps build.
- The offscreen controller check fails if the first fix is removed, and passes with it. It also covers when the screen is kept on.
- No screen changed.
