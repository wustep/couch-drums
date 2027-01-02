# Opus round 8 · Setup, checked from start to finish

**Coming back to finish learning now asks only for the pads that are left.** I walked setup from first launch to playing and fixed three things. Tracking is unchanged, so **the real score is still 108 of 277.**

## What changed

- **Only the pads that are left.** The setup card could say "3 pads still need six taps", but **Learn** then went through every pad after the first missing one. With pads 3, 5 and 8 of 9 left, that meant seven pads (42 taps). Now it is three pads (18 taps), and the card counts "Pad 2 of 3".
- **The right pad is marked.** During the guide, the pad grid kept the last played pad lit while the card asked for another. It now marks the pad to tap.
- **The speaker step says why it is there.** It now reads "Avoids extra notes. Skip with headphones."

Once every pad is learned, **Learn zones** still goes through all of them.

## Does a more sensitive mic hear the app's own speaker?

[Round 7](OPUS-7.md) added **Hear softer taps**, which halves the mic threshold after the speaker was checked. I tested whether the app would then trigger itself. The test plays all 36 built-in sounds at three strengths into a generated room, with no audio device open.

Extra notes after 108 sounds, with a 12 ms return delay:

| Speaker loudness at the mic | Checked | Checked, softer taps | Skipped | Skipped, softer taps |
|---|---|---|---|---|
| 0.1 | 0 | 0 | 0 | 0 |
| 0.2 | 0 | 0 | 4 | 18 |
| 0.4 | 0 | 0 | 99 | 99 |
| 0.8 | 0 | 0 | 104 | 108 |

Loudness is the gain of the direct sound in the generated room. Results at 47 ms are nearly the same, and [all 24 conditions](opus8/speaker.csv) are saved.

- **Hear softer taps is safe once the speaker has been checked.** No extra notes appeared in any checked condition.
- **Skipping the check is the real risk.** With a loud speaker, nearly every sound triggers another.

## Limits

- The room is generated and simple: a fixed echo, little noise and no distortion. A real phone speaker at full volume may behave worse.
- The skipped runs were given the correct return delay, which a real player would not have. Real results after skipping could be worse.
- I have not measured how loud real speakers are at the mic, so I can't say how often players would hit this.
- The speaker result is saved with each layout. A player who changes layout goes back to the defaults. That is the next round.

## Checks

- 270 Swift tests pass, two of them new. One more is a study that runs only on request: `COUCH_SPEAKER_SWEEP=1 swift test -c release --filter SpeakerReturnTests`.
- 150 Python tests pass. Both apps build.
- An offscreen controller check covers resuming with three pads left, opening one pad by itself and repeating the full guide.
- Six existing or new screens differ from before, and all six are in the before and after pairs. No other screen changed.
- I looked at the whole flow on iPhone. On the Mac I looked only at the guide.
- **Not tested:** a live camera, mic or speaker.
