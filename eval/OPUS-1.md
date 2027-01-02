# Opus round 1 · Offer camera timing from the learning guide

**The real score does not change.** On the nine private excerpts the default camera still gets 108 of 277 notes right at 64 frames and 103 at 32. None of those recordings, as made, would see the new offer.

On some two-pad setups the latest camera picture shows the wrong hand, and a picture one to three frames earlier shows the right one. The app could already test that, but only after a player failed a whole eight-tap pair check. The learning guide has the same evidence, because it knows which pad each tap was for.

After both pads are learned, the guide card can now say **"The camera mixes up these pads. Eight taps can test a fix."** with one button, **Test fix**. It runs the existing comparison of both timings on the same eight taps. Nothing changes unless that comparison improves both pads and the player chooses to use it. It lasts for the session, as before.

## When it appears

Both signals must agree:

1. **Timing votes.** In the first four taps on each pad, the latest picture pointed to the wrong pad at least three times, and one earlier picture was right at least three times.
2. **Guide review.** The app's own choice got at most half of the taps right on each pad.

A camera restart, rotation, new frame size or setup change withdraws the offer.

## Why both

Each cell is offers made, then how many helped and hurt in the later passage. A condition is one recording at one buffer size and camera delay, so the same performance counts several times.

| Set | Conditions | Votes alone | Both signals |
|---|---:|---:|---:|
| **Real** · nine private excerpts | 72 | 10 · 8 helped, 2 hurt | 0 |
| Real · notebook, four-tap guide allowed | 16 | 8 · 8 helped | 8 · 8 helped |
| Real · 15 indoor rooms, native timing | 30 | 0 | 0 |
| Generated · standard | 120 | 0 | 0 |
| Generated · rebound | 120 | 0 | 0 |
| Generated · window | 160 | 4 · 2 helped, 2 hurt | 0 |
| Generated · sticking | 192 | 4 · 4 helped | 4 · 4 helped |

- **Wood is why votes alone are not enough.** They would change a setup that already works and cost three notes, 26 → 23 of 40. Its guide review is 12 of 12, so no offer appears.
- **Requiring both misses some help.** On one generated desk at 80 ms of added delay, votes alone would have gained six notes.

## What this does not show

- The notebook is the only real setup that benefits, and it informed the original timing rule. Its left guide stops at four of six taps, so the app would still be waiting for two more. In an evaluator changed to accept four, it goes from 10 to 18 and from 10 to 20 of 22 at 64 frames, and from 10 to 18 and 21 at 32.
- All four generated offers come from one room at 80 ms of added delay.
- The scores apply the earlier timing directly. They do not replay the eight-tap comparison a player would do first.
- Nobody has tried this live.

## Checks

- 254 Swift tests pass, six of them new. 141 Python tests pass, five of them new.
- The Mac app and the iPhone simulator app both build.
- Offscreen controller checks cover the offer, stopping before the first tap, a comparison that does not help, one that does, and a withdrawn offer.
- Testing was silent and offline. [The ledger](opus1/offers.csv) holds totals only.

```sh
python3 -B eval/guide_offers.py --generated <rendered scenes> --partial <four-tap evaluator>
```
