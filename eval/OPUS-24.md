# Opus round 24 · One score per check, one word for each thing

**Every check now says how many taps were right, then lists only what went wrong.** Scoring, trial rules, saved files and tracking did not change, so the real score is still 108 of 277.

## One score

The same check used to be reported in two ways. The strip under the camera showed two percentages with different totals. The results page counted taps, but never said how many went to the wrong pad.

| For the same 18 taps | Before | After |
|---|---|---|
| Strip | Hits 89% 16/18 · Right zone 94% 15/16 · 1 extra | **15/18 right** · 2 missed · 1 wrong · 1 extra |
| Results page | Correct taps, Missed, Extra hits | Right, Missed, **Wrong**, Extra |

- Right, missed and wrong now add up to the number of taps. A test checks this.
- A clean check says **No mistakes**.
- Each pad lists only the problems it had, with one thing to try. A missed tap says "Tap harder or move the mic closer", the same advice the guide gives.
- The sensitivity cards name the two settings by their values ("45% heard 6/8, 59% heard 8/8") instead of "Usual" and "Trial".

## One word for each thing

The app called the same thing a zone, a pad or an outline. Now a **pad** is what you hit, and an **outline** is its shape on the camera view. **Learn zones** is **Learn pads**, **Zones** is **Outlines**, and **Show zones** is **Show outlines**. Code, saved setups and recordings still use `zone`, so old files open as before.

## Checks

- Both apps build. 287 Swift tests pass and 1 is skipped. All Python tests pass. The offscreen controller checks pass.
- I checked the strip on the smallest iPhone at the largest standard text size. The problem list wraps there, and **Details** becomes a list icon.
- **Not tested:** a live check, and VoiceOver.
