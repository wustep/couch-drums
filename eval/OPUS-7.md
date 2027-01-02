# Opus round 7 · Help when the guide stops hearing taps

**On the four real recordings where the guide gets stuck, accepting the new offer takes the score from 21 to 58 of 109.** The default sensitivity and the tracking code are unchanged, so **the usual score is still 108 of 277.**

## The problem

The learning guide needs six taps on each pad. If the mic missed them, the card kept showing "Tap 4 of 6" and gave no help. [Round 4](OPUS-4.md) found that four of our nine real recordings get stuck there.

Most of those taps were only slightly too quiet. With half the mic threshold, both notebook recordings went from 10 to all 12 guide taps, and the pen table from 5 to 11 of 12. `pen-patterns` only went from 8 to 9.

## The change

After six seconds without a tap, the guide asks **Not hearing your taps?** and offers **Hear softer taps**.

- It raises mic sensitivity one step for every pad. The taps already learned stay, and the guide carries on.
- It goes no lower than the level tested here. If taps are still not heard, it says to tap harder or move the mic closer.
- To undo it, lower **Settings → Playing → Sensitivity**.

## Scores

Each recording ran twice, with the softer setting used for both the guide and the playing. No camera delay:

| Real recordings | Block | Right notes | Heard | Extra notes |
|---|---|---|---|---|
| Four that get stuck | 64 | 21 → 58 of 109 | 65 → 91 | 7 → 11 |
| | 32 | 17 → 54 of 109 | 59 → 86 | 7 → 13 |
| Five that finish | 64 | 87 → 87 of 168 | 135 → 145 | 2 → 7 |
| | 32 | 86 → 86 of 168 | 135 → 145 | 3 → 10 |

- **The offer is the point, not a new default.** Where the guide already finishes, the softer setting mostly adds extra notes.
- The stuck group also gains at 30, 50 and 80 ms. The gain shrinks to 5 notes at 80 ms with 64-frame blocks and 4 with 32.
- One recording, `paper-return`, loses 1 to 3 notes at 50 and 80 ms.
- Of the notes heard in the stuck group, 64% are now right, up from 32%. That matches recordings that finish normally. It is still far from good enough for release.
- None of the 74 generated scenes gets stuck, so they cannot test this.

## Limits

- All nine recordings had been inspected before, and I chose the step after seeing that it recovers these taps. It is an existing step in the app, not one tuned here, but new recordings should confirm the gain.
- Two recordings still do not finish the guide with the taps they contain. A live player could keep tapping.
- The app cannot tell a quiet tap from no tap, so the question also appears if the player pauses for six seconds.

## Checks

- The [runner](guide_sensitivity.py) writes [totals only](opus7/guide.csv). Its usual results match the Round 47 ledger for all nine recordings at both sizes.
- 268 Swift tests pass, four of them new. 150 Python tests pass, three of them new.
- An offscreen controller check covers the wait, the single step, carrying on, the next pad and cancelling. Camera timing evidence from [round 1](OPUS-1.md) is kept when the sensitivity changes.
- Both apps build. No existing screen changed.
- **Not tested:** a live mic, including whether six seconds is the right wait.
