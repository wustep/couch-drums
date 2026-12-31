# Round 23 · Can calibration catch a confused pair?

**One warning caught a real failure. A quiet guide is no guarantee.** On board edges, five of the six right-side guide taps looked like the left side. During later play, 10 of the 11 right-side contacts that produced a match went left. Another ten had no matched note. The warning leads directly to [Check pair](ROUND-19.md). It never swaps pads or changes the detection threshold.

## What the player sees

When learning a surface, each accepted camera example is tested against a profile made from the other examples on that pad. The other saved pads keep their existing profiles. At least four usable motion examples and another trained pad are required. The guide must have finished its usual six taps. One rival must win **more than half** the usable examples. No decision and multi-voice decisions count in the denominator.

The guide names the other physical pad and gives the count. **Check pair** ends learning, alternates eight prompts and checks two seconds of rest. **Learn zones** resumes with the first unlearned pad. A player who came from an earlier check can still return directly to that check. Retry and Next work as before. No individual examples are written to the layout. The temporary review holds numeric features and the delivered frame's age, with no image or audio recording.

This tests the learned motion classifier. It uses the same lag, contact support, signed local motion and optional Ensemble response as the camera. It does not simulate microphone onset recovery, compact-tip overrides, regional fallback or assisted audio decisions. Results from slower, separated guide taps need not carry over to fast playing.

## Prefix predictions versus later play

The [per-pad ledger](r23/guides.csv) uses default vision. Each first pass simulates learning in layout order with later pads still cold. Each repeat tests one pad with all the other completed prefix profiles available. These are two views of the **same** guide. The scorer reads the subsequent play separately, matching references once within ±35 ms. Unmatched extra emissions have no reference pad and are covered by the full replay check below. A zero in the reviewed column means the check could not run.

| Real inputs at native timing | First pass eligible / pads | Repeat eligible / pads | Warnings on each pass | Later correct / targets |
|---|---:|---:|---:|---:|
| Four tabletop excerpts | 3/8 | 6/8 | 1 | 64/160 |
| Rapid pen passage | 0/2 | 0/2 | 0 | 7/23 |
| Third player on tile | 1/2 | 2/2 | 0 | 3/10 |
| 15 continuous indoor controls | 15/30 | 30/30 | 0 | 200/242 |

| Board edges, right pad | Guide votes for left | Later sent left / matched | Later correct / targets |
|---|---:|---:|---:|
| Native | 5/6 | 10/11 | 1/21 |
| 30 ms | 5/6 | 9/11 | 2/21 |
| 50 ms | 6/6 | 10/11 | 1/21 |
| 80 ms | 5/6 | 10/11 | 1/21 |

This was the only flagged pad at any tested delay. Replaying it at four delays gives one example of a useful warning. On tile, five of six right-pad guide taps looked correct, yet **none of five** later right strikes went there at native timing. The pen guides lacked enough taps to offer a comparison. The warning cannot certify a room, and the effects of responding to it remain unmeasured.

**Synthetic scenes separately.** The five multi-limb scenes gave 25 eligible pads out of 30 on a first pass and 30/30 on repeat at each of four delays. No warnings fired. At native timing 480/573 targets were correct. A lack of warnings in generated scenes says little about unfamiliar camera views.

## Why automatic correction stayed out

We also tried centering the decision boundary between two learned pads. For each guide tap the score was the difference in the two whole-scene similarities plus the usual age-weighted contact support difference. Each pad contributed equally to the midpoint. The second variant held out the tested tap from its own centroid. The third used that estimate, shrank the adjustment toward zero by two estimated standard errors and skipped reversed means. All three kept the Round 22 directional correction and operated only on sparse, disjoint two-pad single votes with both global similarities above 0.12.

| Real inputs, correct assignments | R22 | Midpoint | Held out | Conservative |
|---|---:|---:|---:|---:|
| Four tabletop, native | 64 | 60 | 60 | 62 |
| Same, 30 ms | 62 | 63 | 61 | 61 |
| Same, 50 ms | 62 | 61 | 60 | 63 |
| Same, 80 ms | 59 | 60 | 59 | 60 |
| 15 continuous indoor, vision | 200 | 198 | 199 | 199 |
| Same, assisted | 208 | 208 | 208 | 208 |
| 29 historical excerpts, vision | 599 | 601 | 601 | 601 |
| Same, assisted | 610 | 612 | 612 | 612 |

The board-edges emission split changed from 27 left and two right to 11 left and 18 right with either midpoint. Correct assignments fell from 17 to 16. With the conservative variant only one additional historical recording prefix improved. The third player was excluded from this experiment. The private regression and mixed indoor results rule out shipping any of these offsets.

## Verification

Run from the repository root with the existing offline fixtures and ignored private inputs.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 eval/guide_review.py build/r23-guides.csv
cmp build/r23-guides.csv eval/r23/guides.csv
python3 eval/check_replay.py --tag r23 --skip-build --parts couch all confirm synthetic private holdout tile
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 159 Release Swift tests and 55 Python tests passed. Both modes matched all **156/156** frozen [R22](r22/scores.csv), [rapid](r20/holdout.csv) and [tile](r22/tile.csv) conditions including event digests. The new runner validated 396 first-pass and repeat rows against 59 default camera conditions. Mac, iOS Simulator and unsigned iOS device Release builds passed. The controller smoke test verified the pair action, stale rival rejection and return after relearning. We inspected the Mac, 320-point and landscape offscreen layouts. No live camera, mic or listening test was performed.
