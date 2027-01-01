# Round 45 · Review a change in tap timing

An apparently perfect mic sensitivity trial can catch the wrong sound. On a soft tap, a less sensitive mic can miss the first contact and respond to a louder rebound. A more sensitive mic can trigger just before the tap and ignore the contact itself. The reverse can be helpful too. Ignoring a stray sound can bring the response closer to the intended tap.

**Quick check** and **Check a pair** now show **Review timing** in place of **Save sensitivity** when an otherwise successful trial moves the first mic response to any shared prompt by more than 5 ms. The result names the first affected pad, its tap number and whether the trial was earlier or later. Save for all pads only if the notes followed your taps. **Done** keeps the previous sensitivity.

The comparison uses the same repeat at both settings. A newly covered prompt has no original crossing to compare. Missed responses, wrong-pad regressions, failed extra-hit checks, incomplete input and stale settings still prevent saving. A timing confirmation cannot override those checks. **Check for scrapes** continues to reject a shifted first response outright. No detector, camera, playback or default sensitivity changed.

## Default accuracy since Round 28

[Round 28 at `f84decb`](https://github.com/wustep/couch-drums/blob/f84decb/eval/ROUND-28.md) → Round 45, correct pad and time out of all targets at native delivery. The comparisons use the existing default vision replays with no optional corrections. The two buffer sizes reuse the same performances.

| Set | Targets | 64f | 32f |
| --- | ---: | ---: | ---: |
| Real · four original tabletops | 160 | 64 → 68 | 59 → 63 |
| Real · wood on board | 40 | 12 → 26 | 12 → 26 |
| Real · rapid pen, tile and two notebook passages | 77 | 14 → 14 | 14 → 14 |
| Real · 15 indoor recordings | 242 | 200 → 200 | 200 → 200 |
| Edited couch recording | 210 | 171 → 171 | 171 → 171 |
| Synthetic · five six-pad rooms | 573 | 480 → 480 | 478 → 478 |

Across the nine private tabletop excerpts, [the paired changes](r30/fixed.csv) total **90 → 108 of 277** at 64f and **85 → 103** at 32f. Four fixes were on board edges and fourteen on wood at each size. Both informed development. Several excerpts share a recording or guide. The two notebook passages still score 2/22 each. The indoor set still has 83 marked scrape triggers per size. Unfamiliar tabletops and scrapes remain release blockers.

The [later generated two-pad exercise](ROUND-33.md#mixed-sticking-used-to-develop-the-rule) has a [Round 29 reference](r31/window-vs29.csv). It improved from 814 to 836 of 960 at 64f and 811 to 833 at 32f, while losing three previously correct notes per buffer. It is separate from the Round 28 comparison.

## What the timing check can tell us

The [paired replay](r45/attack_guard.py) verified 408 combinations of input, mode, threshold and buffer size against the [Round 34](r34/comparison.csv) and [Round 40](r40/mic.csv) counts where they overlap. The usual threshold was 0.018. More sensitivity used 0.009 and less used 0.036. Use the guided mode when available and raw otherwise to avoid counting both modes together.

The table counts mic crossings more than 5 ms apart among marked tap groups matched by **both** settings within ±35 ms. These measure onset timing. A chord shares one onset group, so the denominator differs from pad accuracy.

| Input | Higher sensitivity, 64f / 32f | Lower sensitivity, 64f / 32f |
| --- | ---: | ---: |
| Nine private tabletop passages | 3/200 · 4/194 | 4/177 · 2/177 |
| All real recordings, including those passages | 10/1,851 · 11/1,825 | 21/1,805 · 24/1,770 |
| Generated rooms and controls | 0/674 · 0/671 | 0/643 · 0/642 |

A separate check used full ±300 ms windows with no other intended tap within 600 ms. Only 257 field and 79 indoor windows qualified. No private tabletop or generated example met this isolation rule.

- With lower sensitivity, the first response shifted in 15/326 shared windows at 64f and 16/320 at 32f. **Thirteen at each size moved from an unassigned first sound onto the marked tap.** A blanket rejection could block useful changes.
- With higher sensitivity, 9/330 and 13/328 moved. In eight and ten of those cases respectively the trial still contained a crossing within 5 ms of the original response.
- None of the isolated windows demonstrated a later sound outside ±35 ms replacing a lost marked tap. The [silent callback tests](../Tests/CouchDrumsCoreTests/AttackRetentionTests.swift) deliberately created that failure with an 80 ms rebound and also tested a 12 ms early sound. Both could score every prompted pad correctly.

These excerpts were not recorded as complete live trials. The windows cannot establish how often the app would offer a save, which sound caused a crossing or whether a player would prefer the trial. [Aggregate counts](r45/guard.csv) contain no per-event times or media.

## Verification

All 248 Swift tests, 136 existing Python tests and five focused Python tests passed. Both default grids matched all 78 conditions per buffer. The controller checked that a direct save fails for a shifted tap, confirmation succeeds on the current trial and a stale result or scrape failure stays blocked. Testing was offline.

```sh
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
python3 -B -m unittest discover -s eval/r45
```

For the full comparison, use the local replay inputs and both existing score directories under the same build tag.

```sh
swift build -c release --product couch-drums-eval
for q in 64 32; do
  python3 -B eval/check_replay.py --tag timingreview --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
python3 -B eval/r45/attack_guard.py --replays build/timingreview build/timingreview/guard.csv
cmp eval/r45/guard.csv build/timingreview/guard.csv
```
