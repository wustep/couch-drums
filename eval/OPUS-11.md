# Opus round 11 · Learn every pad without touching the device

**After a clean pad, the guide now moves to the next one by itself.** Before, it waited for **Next** after every pad. On the nine-pad couch layout that meant eight trips back to the device, and each click was a sound near the mic.

Tracking is unchanged, so **the real score is still 108 of 277.**

## What changed

- **The guide moves on after two seconds.** It shows "Learned. Next: Floor tom" and marks the next pad straight away. The mic is not learning during the pause, so there is time to move. **Retry** and **Next** still work.
- **It still stops when there is something to read or decide:** a warning, a tip, a timing fix, a rejected guide or the last pad. It also waits while Settings is open.
- **The pad name and taps left are large and on the camera view**, next to the pad instead of on top of it. The card text is larger too, as is the setup card on the Mac.
- **One tip no longer appears where it has no use.** "Sounds like Snare … leave surface audio off" showed in the guide even with surface audio off, which is the default. It stays in Settings, next to that switch.

## Limits

- **The iPhone screenshots draw some text too small.** They are rendered on a Mac, where the standard text styles are smaller: 11 points where an iPhone uses 15, and 13 where it uses 17. This affects the iPhone screenshots in earlier rounds too, so none of them prove that text fits on a real iPhone. In particular, the speaker line from [round 8](OPUS-8.md) may wrap. The next round fixes the screenshots.
- Two seconds is a guess. If a player brushes the next pad early, that sound can count as a tap.
- I don't know how often real couch layouts trigger a tip and stop.

## Checks

- An offscreen controller check covers the pause, an open sheet, retrying, a rejected guide, the last pad and one pad opened by itself. **Learning two pads hands-free gave exactly the same result as pressing Next.**
- 271 Swift tests pass and one study is skipped by default. 153 Python tests pass. Both apps build.
- 40 existing screens changed, all of them guide or Mac setup screens.
- **Not tested:** a live camera or mic, VoiceOver, or reading the screen from across a room.
