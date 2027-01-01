# Round 30 · Which hand is coming down?

**Follow-up.** [Round 31](ROUND-31.md) found losses on fast rolls in two new generated sets. The original controls below did not expose them. The next build checks for an intervening microphone attack before trusting older motion.

**Relearning two pads helped on two real setups.** The original four tabletop excerpts went from 64 to 68 correct out of 160 at 64 frames and from 59 to 63 at 32. All four fixes were on the edge exercise. A separate wood exercise improved from 12 to 26 out of 40 at both sizes. These setups were used in development. We have no independent real-world evidence of a gain on an unfamiliar setup.

## What changed for players

On a slow camera, the latest two pictures can show a hand already rebounding. A second comparison spans the latest three pictures. It uses signed vertical motion within each pad, compensates for a global exposure change, and requires opposite directions. The rising hand must already have been moving in the first interval. An isolated changing pixel is insufficient. Both capture intervals must be 30–50 ms, with at most one more frame of delivery delay. The oldest picture must be within 150 ms. The decision never waits for another frame.

Only the default single-voice route on two learned microphone pads can change. The outlines may touch along an edge but their projections along the center axis cannot overlap. The learned guides must be too similar for the usual chord test (cosine at least 0.68). Compact tip detection, multi-voice decisions, Ensemble, camera-only playing and microphone thresholds keep their existing behavior.

A six-tap guide must have shown this descent on the proposed pad. Any opposite vote on either pad vetoes the change. A saved profile can carry agreement or contradiction. An old profile has neither and cannot supply confirmation. Relearn both pads after changing the layout. During guide review, each tested example is excluded from the template and from the recorded evidence. Only numerical motion features and the result of the check are saved.

A player can now choose **Check pair** when at most half the usable guide taps picked the requested pad in a two-pad setup. The app names a rival only if it wins a strict majority. That matters on board edges, where the right pad improved from 0/6 to 2/6 guide votes at 64 frames, and from 1/6 to 3/6 at 32. It still got just 5/21 later targets right. The shorter guide does not predict a fast performance reliably.

## Real recordings

[Fixed delays by recording and mode](r30/fixed.csv) compare the same accepted guides and acoustic crossings with [Round 29](ROUND-29.md). Each row verifies emission times, velocities, matching, chords and counts. The old visual digests must match the historical ledgers. A correct assignment needs the correct pad and a time match within 35 ms without replacement.

| Native delivery | Targets | 64 vision | 32 vision | 64 assisted | 32 assisted |
|---|---:|---:|---:|---:|---:|
| Original tabletops | 160 | 64 → 68 | 59 → 63 | 64 → 64 | 62 → 62 |
| Wood | 40 | 12 → 26 | 12 → 26 | 12 → 26 | 12 → 26 |
| Rapid pen | 23 | 7 → 7 | 7 → 7 | 7 → 7 | 7 → 7 |
| Tile | 10 | 3 → 3 | 3 → 3 | 3 → 3 | 3 → 3 |
| Notebook, first passage | 22 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| Notebook, return | 22 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| 15 indoor recordings | 242 | 200 → 200 | 200 → 200 | 208 → 208 | 207 → 207 |

The notebook passages share a calibration. Some original excerpts also share a performance. With 30 ms added delay, wood improved from 22 to 30 at each size in both modes. All other delayed conditions were unchanged, including every 50 and 80 ms condition. No correct note was spoiled. The optional acoustic path still uses its original ranking evidence. Relative to the new camera at native timing it fixed four and spoiled eight on the original four excerpts at 64 frames, or fixed six and spoiled seven at 32. Its absolute scores stayed flat there.

The four excerpts still matched only 106 and 100 targets respectively. Wood matched 31. The 83 triggered indoor scrapes at each size remain. **Release is still blocked.**

### Variable delivery

The [delivery table](r30/delivery.csv) repeats the [Round 29 schedules](ROUND-29.md#delivery-stress-test-on-real-recordings) on both notebook passages, wood and board edges. Each block size has 208 paired conditions. Each condition separately scores ordinary routing and the earlier-frame rule whenever it qualifies. All original guide votes and offsets stayed the same. The ordinary route fixed 235 repeated assignments at 64 frames and 236 at 32. With the optional timing rule evaluated in both builds, it fixed 114 and 115. Neither route spoiled a matched note. Each row reuses one of four recordings. These numbers cannot be interpreted as additional independent contacts or live trial outcomes.

| Repeated schedule | Ordinary fixes, 64 / 32 | With timing rule, 64 / 32 |
|---|---:|---:|
| Constant | 26 / 26 | 12 / 12 |
| Jitter | 73 / 73 | 33 / 33 |
| Dropped | 62 / 63 | 38 / 39 |
| Stalled | 70 / 70 | 30 / 30 |
| Added delay | 4 / 4 | 1 / 1 |

## Generated exercises, scored separately

The six-pad scenes remain at 480/573 and 478/573 at native timing. The edited dense couch remains at 171/210 for each size. Neither can exercise the new rule. We generated [15 two-pad scenes](r30/two-frozen.csv) with the existing room, sensor and pressure models. [All 120 comparisons](r30/two-paired.csv) preserved every visual and assisted event digest, across 0, 30, 50 and 80 ms of delay at 64 and 32 frames.

| Five rooms per family, native | Vision at both sizes | Assisted at both sizes | Complete visual chords |
|---|---:|---:|---:|
| Two independent hands | 243/270 | 259/270 | 19/30 |
| One hand on adjacent pads | 156/180 | 180/180 | 0 offered |
| Silent parallel hand during the guide | 156/190 | 182/190 | 3/10 |

The first version dropped independent hands from 243 to 239. Limiting changes to similar guides prevented those losses. Ten further rooms were frozen before scoring that narrower rule. It dropped native vision from 312 to 310 out of 370 and gained two different notes at 30 ms. One loss involved one active pixel on the wrongly selected pad. The other involved a silent second hand. Requiring prior movement and multiple changing pixels removed those losses. A slow parallel guide still lost five correct reviews. Requiring evidence from the other calibration taps removed that failure and gave up the two delayed simulated fixes and one delayed development fix on board edges. All three families are now development controls.

## Reproduce

Private media, note times and individual predictions stay local. The earlier package receives only the evaluator's optional delivery trace writer. The production engines have no diagnostic switch. The Python tests audit the aggregate results without recordings.

```sh
export VECLIB_MAXIMUM_THREADS=1
mkdir -p build/r30/previous
git archive 48f6aab Package.swift Sources Tests eval/Info.plist | tar -xf - -C build/r30/previous
cp Sources/DrumsEval/DeliveryStudy.swift build/r30/previous/Sources/DrumsEval/
swift build --package-path build/r30/previous -c release --product couch-drums-eval
swift test -c release
swift build -c release --product couch-drums-eval
before=build/r30/previous/.build/release/couch-drums-eval
python3 -B eval/stroke_replay.py --before "$before"
python3 -B eval/two_pad_replay.py --before "$before" --after .build/release/couch-drums-eval --out build/r30
for f in fixed delivery two-frozen two-paired; do cmp "build/r30/$f.csv" "eval/r30/$f.csv"; done
for q in 64 32; do
  python3 -B eval/check_replay.py --tag astra30 --quantum "$q" --skip-build --modes default \
    --parts couch all confirm synthetic private holdout tile
done
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 184 Release Swift and 94 Python tests passed. Both sizes passed 78 default replay comparisons each, with one updated [64-frame](r30/changed64.csv) and [32-frame](r30/changed32.csv) condition. The Mac app, iOS Simulator and unsigned device archive passed bundle checks. The controller check and offscreen Mac, narrow and landscape phone renders covered the weak-guide action. No live playing, physical phone or speaker probe was used.
