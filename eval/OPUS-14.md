# Opus round 14 · The speaker check knows its own click

**The speaker check could pass without hearing the speaker.** It took any sound above 0.001 as its click. On real room sound with no click played, it passed every time. With headphones on, or someone tapping nearby, it saved a random delay and a strength that had nothing to do with the speaker.

The check now looks for the shape of its own click, and for three clicks that come back after the same delay. **It missed the rule I set for it, and I shipped it anyway.** The reasons are below.

Tracking is unchanged: the nine real recordings still give **108 of 277** (103 with 32-frame audio blocks), and no row differs from round 9.

## What changed

- **Setup plays 3 to 12 clicks**, four a second, and stops as soon as three agree. Before, it played one.
- **If no click is heard, the setup card says so.** "Fine with headphones. With a speaker, turn it up." The buttons are **Try again** and **Continue**, and the old values are kept. Before, this was an error alert.
- **Measure return** in Settings uses the same check. The latency test still uses the old one.

I did not skip this step for headphones automatically. A headphone jack often feeds desk speakers, and [skipping with a loud speaker](OPUS-8.md) makes most sounds retrigger.

## Results

Each take mixes real room sound, much of it nonstop tapping, with the click as it would return from one of seven generated speakers. "Right" means heard, with the delay within 3 ms. This is the shipped code on sound that was not used to design it:

| Click loudness at the mic | Old check right | New check right | New: not heard | New: wrong delay |
|---|---|---|---|---|
| No click, 488 takes | passed 488 | passed 0 | 488 | |
| 0.05 | 16% | 64% | 36% | 1 of 1,141 |
| 0.1 | 18% | 87% | 13% | 0 |
| 0.2 | 22% | 97% | 3% | 1 of 1,141 |
| 0.4 | 28% | 100% | 0% | 0 |
| 0.8 | 35% | 100% | 0% | 0 |

Takes overlap in time, so they are not independent. [All conditions](opus14/clicks.csv) are saved, including the recordings used for tuning. `python3 eval/click_return.py` prints the summary.

## The rule I missed

Before testing, I required three things: at most 1% false passes, at most 1% wrong delays, and at least 99% heard at loudness 0.2 and up with every speaker. If nothing passed, I would leave the check alone.

1. **Five fixed clicks** passed on the tuning recordings, then failed on four held-out ones: 88 to 94% heard at 0.2.
2. **Up to twelve clicks**, tuned on all nine recordings and tried on unused sound, also failed: 94.5 to 98.2% at 0.2. It met the other two limits on the unused sound. On the tuning recordings, wrong delays went over 1% for some speakers.

**I shipped the second one because the rule left out the current check.** That check hears a click every time only because it accepts any sound: every take without a click passed, and most delays were wrong. The new one was right more often in all 70 conditions with a click. When the new check misses, it says so and offers another try. The old one saved a wrong value and moved on. (Correction from round 23: later rounds build on this commit, so a plain revert now conflicts.)

## Limits

- **No real speaker or mic has run this check.** If a device changes the click's shape a lot, the check could keep saying "No click heard" on that device. **Try it on a Mac and an iPhone before release.**
- The generated speakers don't distort, and I chose their shapes myself.
- The unused sound comes from the same kind of tapping videos as the tuning recordings.
- A quiet speaker may not be heard. In round 8, a speaker at 0.1 or less added no extra notes even without the check.
- Delays over about 210 ms can't be found, which may rule out some Bluetooth speakers.

## Checks

- While testing, I found that the same click could be counted more than once, because the last window was still open when the next click was requested. Each capture now belongs to one click, and the tests check for repeats.
- 275 Swift tests pass and one study is skipped by default. Four tests are new. 157 Python tests pass, four of them new. Both apps build.
- The offscreen controller check covers the silent result in setup and in Settings, trying again and continuing.
- Only the four speaker step screens changed.
