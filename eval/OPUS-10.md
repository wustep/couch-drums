# Opus round 10 · Does predicting ahead cost real notes?

**No part of the camera-delay prediction is worth removing. Nothing in the app changed, and the real score is still 108 of 277.**

In [round 9](OPUS-9.md), real recordings scored slightly better when the app was told the camera had no delay: 126 against 118 of 277 at 50 ms. I switched off one use of the delay at a time to find out why.

## The rule, set before scoring

Ship a part only if, at both block sizes, all of these hold:

- the real total is no lower at 30, 50 and 80 ms, and at least 5 notes higher at two of them
- no real recording loses more than 1 note
- no generated family loses more than 0.5% of its targets

## Results

Change in right notes at 64 frames, at 30, 50 and 80 ms. Nothing changes at 0 ms.

| Switched off | Real (277) | Generated (3,292) | Worst generated family |
|---|---|---|---|
| Trusting pad position less as delay grows | +2, +4, −3 | +17, −31, −161 | −85 of 960 |
| Using movement history | 0, 0, 0 | −1, +3, +3 | −1 |
| Following a moving stick tip | 0, 0, 0 | +2, 0, −1 | −1 |
| Predicting repeated strokes | 0, 0, 0 | 0, 0, 0 | 0 |
| Early scoring of a moving tip | 0, −1, −1 | 0, 0, 0 | 0 |
| All five | +2, +3, −4 | +18, −29, −157 | −86 of 960 |

- **Every part fails the rule.** None gains 5 real notes at any delay.
- Only the first part matters much. It helps generated scenes clearly and makes little difference to real ones.
- Results at 32 frames are within 3 notes of these for each group.
- Switching off all five doesn't reproduce round 9's gain of 8. Round 9 also changed how the guide was learned. I did not look further, because these nine recordings have been used too often to trust a gain that small.

Together with [round 4](OPUS-4.md), this is a second sign that tuning on these nine recordings has run out. New recordings are needed, and [round 6](OPUS-6.md) made those quick to capture.

## Files

[Scores per scene](opus10/delay.csv) and the [study change](opus10/study.diff), which is not applied to the app. No tests were run, because no code changed.
