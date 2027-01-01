# Round 35 · Can the camera handle a repeat?

**Check a pair** now asks for **A B A B · A A B B**. The first pad you select is A. Follow the first four alternating cues, then tap the first pad twice and the second pad twice. Each pad gets four taps. The spacing, response windows, two-second rest and total duration of 9.9 seconds stay the same.

The highlighted pad now brightens and shows **Tap** at the moment to strike. This makes the fifth and sixth cues distinct even though they share an outline. The per-pad counters follow the actual requests. A repeat after learning, a sensitivity trial and an earlier-motion trial preserve the same order.

## What changed in the timing trial

When every cue switches sides, simply choosing the opposite of the preceding hand can give a perfect score after a good first guess. That strategy fails on consecutive strokes. A consistent reversal in the camera image can still pass the new check.

The [initial eligibility rules](ROUND-28.md) stay the same. On the second check, compare both camera choices at [the same eight microphone attacks](ROUND-29.md). A player can keep earlier motion only if the existing per-pad and clean-rest requirements pass and both of the following improve.

- Two taps repeat the requested pad. At least one must be fixed and neither may get worse.
- Five taps switch to the other pad. More must be fixed than spoiled.

The first tap counts toward the total and the per-pad score. It has no preceding prompt. The check groups responses by the order of the requested pads, even if the played notes arrive out of order. It never uses a previous prediction as a label. No prompt influences camera routing. Earlier motion is still optional and session-only.

### How much more conservative is this?

The [Swift tests](../Tests/CouchDrumsCoreTests/MixedPairTests.swift) try all four deterministic rules based on the previous requested pad and all sixteen based on the previous two pads. Each rule gets ideal guesses before it has enough history. The ordinary camera gets every tap wrong, allowing the largest possible gain. None of the twenty rules can pass. A genuine correction of an inverted pair still passes.

The [decision count](test_pair_orders.py) considers every combination of correct and incorrect responses on both routes, assuming a qualifying initial check and exactly one clean response per cue. Of 3,481 combinations that clear the earlier per-pad rules, 2,105 still qualify. Of the 1,376 further rejections, 1,132 show no change in the weaker group and 244 show a loss. A perfect repeat can therefore be declined if the ordinary route already had both same-pad taps right. Among accepted combinations, 680 still spoil at least one switch while fixing more. These are possible outcomes with equal weight. How often any of them occur with a player is unknown.

## Does the distinction matter on recorded strokes?

[Timing comparisons](r35/orders.csv) · [Order and cadence coverage](r35/order-support.csv) · [Paired replay](pair_orders.py)

We ran the two routing choices on each original performance after selecting an earlier position from the accepted guide crossings. This gives the timing comparison a chance even on partial guides. It does not simulate a player completing two live checks. Each condition verifies the ordinary event digest, input fingerprint, guide counts, timing, velocity, matched targets and score. All scores include misses. First contacts, chords and contacts immediately following a chord are kept separately from repeats and switches. No labels select a camera offset.

### Private real recordings

Of 36 conditions at each block size, 28 furnished at least four accepted guide taps per side. Five showed a strong latest-picture reversal on both sides and agreed on an earlier position. The remaining 31 retained their ordinary choices. Each row below shows **ordinary → earlier**. The two notebook passages share a guide.

| Passage | Added delay | Frames | Same pad | Switched pads | Total | Fixed / spoiled |
|---|---:|---:|---:|---:|---:|---:|
| Notebook, first | 0 ms | Both | 2 → 1 of 3 | 0 → 17 of 18 | 2 → 18 of 22 | 18 / 2 |
| Notebook, first | 30 ms | Both | 1 → 1 of 3 | 1 → 17 of 18 | 2 → 18 of 22 | 17 / 1 |
| Notebook, return | 0 ms | 64 | 2 → 2 of 3 | 0 → 17 of 18 | 2 → 20 of 22 | 19 / 1 |
| Notebook, return | 0 ms | 32 | 2 → 2 of 3 | 0 → 18 of 18 | 2 → 21 of 22 | 20 / 1 |
| Notebook, return | 30 ms | 64 | 2 → 2 of 3 | 2 → 17 of 18 | 4 → 20 of 22 | 17 / 1 |
| Notebook, return | 30 ms | 32 | 2 → 2 of 3 | 2 → 18 of 18 | 4 → 21 of 22 | 18 / 1 |
| Wood | 0 ms | Both | 1 → 1 of 1 | 24 → 21 of 38 | 26 → 23 of 40 | 3 / 6 |

The first passage shows how a large overall gain can hide a loss on repeats. On wood, every changed assignment was a switch. These are development excerpts. The change to the check does not repair those assignments.

### Generated exercises

All 296 conditions at each size furnished at least four accepted guide taps per side. The latest motion strongly favored the wrong pad on both sides in 37 conditions. Four also found sufficient earlier agreement, all at 80 ms extra camera delay. Both block sizes gave the same counts below.

| Take | Same pad | Switched pads | Total | Fixed / spoiled |
|---|---:|---:|---:|---:|
| Window, side desk at 22 fps | 6 → 4 of 11 | 15 → 22 of 36 | 21 → 27 of 48 | 15 / 9 |
| Window, sunroom at 22 fps | 2 → 3 of 11 | 20 → 17 of 36 | 23 → 20 of 48 | 11 / 14 |
| Sticking 02, ordinary movement | 7 → 10 of 18 | 16 → 17 of 29 | 24 → 28 of 48 | 15 / 11 |
| Sticking 02, added movement | 5 → 10 of 18 | 12 → 17 of 29 | 18 → 28 of 48 | 17 / 7 |

The final two rows share physical contacts. The first two rows have opposite tradeoffs. Their calibration prefixes contained six repeats and only one switch.

### Can these recordings predict who will pass?

Of 214 overlapping runs of eight consecutive single targets in private performances, 103 alternated and one had the new order, allowing either first pad. Of 2,449 generated runs, 507 alternated and 16 had the new order. **None** fit the eight live cue times at 800 ms spacing with a 300 ms response allowance on each side, even with free choice of start time. The original guide runs also had no timing match. We cannot estimate live qualification rates or claim any gain in playing accuracy.

## Reproduction

Use the ignored private inputs and the generated folders from [Round 33](ROUND-33.md#reproduction). The result ledgers contain only aliases and counts. The decision and ledger tests can run without the recordings.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
VECLIB_MAXIMUM_THREADS=1 python3 -B eval/pair_orders.py --jobs 4 --out build/r35 \
  --standard build/r33/standard/two --rebound build/r33/rebound/two \
  --window build/r33/window/two --sticking build/r33/sticking/two
cmp build/r35/orders.csv eval/r35/orders.csv
cmp build/r35/order-support.csv eval/r35/order-support.csv
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 199 release Swift tests and 113 Python tests passed. The rebuilt evaluator reproduced all 664 comparisons and 83 coverage checks byte for byte. The release Mac, simulator and unsigned device archive passed bundle checks. Offscreen controls and phone previews covered the cue change and the comparison. The installed Mac executable matched the build and the app reopened. Live play on a phone and speaker latency were not measured.
