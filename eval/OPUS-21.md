# Opus round 21 · Fast taps hidden in the last tap's ring

**Nothing in the app changed.** I tried to make the mic hear more fast taps. It works a little and looks safe, but it missed the rule I set, so it is saved as [a patch](opus21/hidden-taps.patch) and not built in.

## The idea

The mic misses 77 of the 277 taps in our real recordings. In fast play the last tap is still ringing when the next one lands, so the level hardly rises, but the edge is still sharp. [Round 21](ROUND-21.md) tried a fixed sharpness test and added scratches. This version learns from the guide how sharp a real tap is on this surface. Between 45 and 250 ms after a hit, it accepts an edge at least half that sharp.

## Results

Nine real recordings, 277 taps, no added camera delay. Each cell shows before → after.

| | Guide | Right pad, 64 | Right pad, 32 | Extra notes, 64 / 32 |
|---|---|---:|---:|---:|
| Usual mic | as recorded | 108 → 108 | 103 → 103 | 9 → 10 / 10 → 11 |
| Usual mic | as if finished | 108 → **116** | 103 → **111** | 9 → 10 / 10 → 11 |
| Softer mic | as recorded | 145 → 145 | 140 → 140 | 18 → 19 / 23 → 24 |
| Softer mic | as if finished | 145 → 146 | 140 → 144 | 18 → 19 / 23 → 24 |

"As if finished" matters because several recordings stop before the guide has heard six taps on each pad. A player would keep tapping.

On 29 field recordings with marked scratches it added **no scratches** (201 of 267 before and after at 64 frames, 191 at 32). Notes outside all marks rose from 668 to 687 and from 686 to 703.

## Why it is not in the app

I required at least 10 more correct notes at both block sizes, with gains in at least three recordings. It gave 8 and 8 in the best case. Every one came from two recordings of the same pen player. Lowering the bar until it passes would mean tuning on recordings I have already studied.

It is worth another look when there are new recordings of fast playing. [The script](hidden_taps.py) explains how to run it.

## The softer mic rows are not a new finding

The softer mic setting takes these recordings from 108 to 145 right. All of that is in the four recordings whose guide gets stuck at the usual setting, and [round 7](OPUS-7.md) already offers the softer setting exactly there. The other five stay the same and only gain extra notes. So there is no case for changing the default.

## Checks

- The patch was removed again. `Sources/` is identical to round 20.
- My first version had a rounding mistake that hid about half the gain. The results above are with it fixed.
