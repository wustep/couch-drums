# Opus round 20 · Keep the fast phrases the mic misses

New recordings are how camera accuracy improves from here, so their labels have to be complete and right. A fast phrase gets labels only if the mic heard exactly eight taps. I checked how well that works on our nine real recordings.

**It loses most of them.** Of 214 stretches of eight labelled taps, only 44 were heard correctly. In 168 the count was wrong, nearly always because the mic missed taps. The worry from round 19, a miss and an extra sound adding up to eight, fooled the count in only 2.

## What changed

**New recordings now save every attempt at a fast phrase:** when it started and ended, which pads were asked for and how many taps were heard. Before, a miscounted attempt left no trace, although its taps are still in the saved sound. `couch-drums-eval takes` shows the counts, for example `heard 5, 6 of 8 taps`.

No screen, sound or tracking change. Older recordings still open.

## What I tried and did not ship

I tried to find the eight taps afterwards in the saved sound. [The script](phrase_labels.py) tests it on evenly played stretches of seven, eight and nine taps, since players miscount too. Only eights should get labels.

| | Stretches of 8 | All eight right | Other stretches | Wrong labels |
|---|---:|---:|---:|---:|
| Four recordings used to choose settings | 35 | 31 | 71 | 1 |
| **Five held out, tested once** | 65 | **44** | 132 | **10** |
| Live counting on the same five | 65 | 19 | 132 | 19 |

It found over twice as many as live counting and never mislabelled a true eight. But **it missed the rule I set beforehand**: at least 95% of labelled stretches right, and it got 44 of 54, or 81%. All ten mistakes were stretches of seven or nine. So it stays out of the app and the scoring.

Two cautions about these numbers. The stretches overlap and are cut from continuous playing, while a real phrase has quiet around it. And all 35 development eights came from one recording.

## What this points to

The finder worked because it looked at sharp changes in the sound instead of loudness. On the pen recording the live mic misses 30 of 42 taps, yet the finder got 31 of 35 stretches fully right. **Those taps are clearly there, and the live trigger may be able to hear them too.** That is the next round.

## Checks

- Both apps build and the controller checks pass. 287 Swift tests pass and one study is skipped by default. No screen changed.
- New tests cover a short first attempt, an unfinished one, and damaged attempt data.
- The live trigger and the camera code are untouched.
