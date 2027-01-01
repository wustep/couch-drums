# Round 31 · Whose stroke was it?

A roll can put two attacks in the time covered by three camera pictures. [Round 30](ROUND-30.md) sometimes switched a correct note to the hand that played the previous one. This showed up in two new generated tests. On real recordings the clearest benefit this round is on one board exercise with optional surface audio. **Tabletop accuracy and scrape rejection still block release.**

## The decision at each tap

The camera still computes the usual single-pad choice and the [guide-confirmed longer motion](ROUND-30.md). When they disagree it now keeps both choices. It checks whether the preceding microphone crossing could have contributed to the longer camera motion.

- If the previous crossing predates the oldest picture, the app can use the longer motion.
- If that crossing was on or after the oldest picture, the most recent pair of pictures must also favor the proposed hand. The app compares exposure-compensated downward flow between the two pads. An unmeasurable pad contributes zero. A tie or a reversal keeps the short-motion choice.

The input callback saves the preceding crossing on each attack, even if that crossing played no note. The output callback selects one prepared route. There is no wait for another picture, no new detector threshold and no feedback from the pad chosen on the last tap. For the optional earlier-frame trial the player hears the requested frame and the comparison uses the ordinary choice for that particular crossing. Chords are unchanged.

With surface audio on, a corrected pad used to enter the acoustic comparison at a disadvantage inherited from the rejected camera ranking. When the correction survives, the selected pad now receives the top visual rank. If the old ranking favored the other pad, the scores tie. A confident acoustic match can still win. Falling back restores both original ranks. Ignoring the ranks altogether and bypassing the pooled classifier both gave the same fixed-delay scores on board edges and wood. Tying the ranks preserved the independent acoustic decision and required no new margin.

## Private real recordings

[Paired decisions and playback](r31/surface.csv) use the same local contacts, guide, camera deadlines and input samples at each buffer size. Each score counts correct target assignments. The table compares Round 30 to Round 31 at native delivery. The two sizes are repeated measurements of each take.

| Exercise | Targets | Camera 64 | Camera 32 | Assisted 64 | Assisted 32 |
|---|---:|---:|---:|---:|---:|
| Original tabletops | 160 | 68 → 68 | 63 → 63 | 64 → 67 | 62 → 63 |
| Wood | 40 | 26 → 26 | 26 → 26 | 26 → 26 | 26 → 26 |
| Rapid pen | 23 | 7 → 7 | 7 → 7 | 7 → 7 | 7 → 7 |
| Tile | 10 | 3 → 3 | 3 → 3 | 3 → 3 | 3 → 3 |
| Notebook, first passage | 22 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| Notebook, return | 22 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |

The assisted fixes all came from board edges, which informed the design. They survive the five-millisecond playback shift. Wood and both notebook passages have been used in development, and the two notebook passages share calibration. The 15 indoor recordings remain at 200/242 with the camera, 208/242 and 207/242 with assistance, and 83 marked scrape triggers at each size. We have no new real-world evidence of an improvement on an unfamiliar setup.

The delivery comparison includes all nine real exercises at four fixed delays and twelve extra schedules on board edges, wood and both notebook passages. The schedules repeat jitter, drops, stalls and a step in camera delay at three phases. They are repeated trials of the same performances. The earlier-frame experiment is also replayed on every perturbed schedule. The selected rule preserved every camera and earlier-frame assignment. With assistance, it corrected 18 assignments at 64 frames and eight at 32 across the perturbed schedules. There were no losses and all improvements survived the playback shift. The [Round 30 ledger](r30/delivery.csv) supplies the reference for each ordinary and earlier camera score. The acoustic route now exports assignments for these schedules too. Each pairing checks guide counts, emission times and velocities, matches and chord stability. The assisted trace records pad and time only, with velocity set to zero.

## Generated exercises

All rows compare identical input fingerprints, guide counts, note times, visual velocities, matching and chord completion. The numbers in parentheses count correct notes gained and lost against Round 30. The two buffers, four delays and two modes reuse the same takes.

### A fast alternating roll · 15 takes, 540 targets

[Inputs](r31/rebound-frozen.csv) · [Compared with Round 29](r31/rebound-vs29.csv) · [Compared with Round 30](r31/rebound-vs30.csv)

Echo and Shadow keep the six prompts per side in sequence while the other hand makes silent gestures. Flam uses interleaved pairs of real contacts in the guide, an offline stress case. Five room geometries per family use 24, 25 or 30 fps. The player moves through a slow phrase, an alternating phrase and an 85 ms roll. The native losses all came from one Flam scene. With 30 ms added delay each of the sequential-guide families also lost ten correct notes in Round 30. Every lost visual note selected the previous pad.

| Frames | Added delay | Camera, 29 → 30 → 31 | Assisted, 29 → 30 → 31 |
|---:|---:|---:|---:|
| 64 | 0 ms | 497 → 495 → 502 (+7, −0) | 516 → 517 → 517 |
| 32 | 0 ms | 496 → 494 → 501 (+7, −0) | 513 → 514 → 514 |
| 64 | 30 ms | 467 → 447 → 470 (+23, −0) | 497 → 491 → 500 (+9, −0) |
| 32 | 30 ms | 467 → 447 → 470 (+23, −0) | 496 → 490 → 499 (+9, −0) |

Round 31 kept all five native and three delayed visual fixes over Round 29. Both sizes also emitted 164 extra voices at native timing and 145 at 30 ms. These were simultaneous second voices on single targets, unchanged in all three builds. Timing matched 540 targets at 64 frames and 539 at 32. This set helped develop the guard.

### Mixed repeats and alternation · 20 takes, 960 targets

[Inputs](r31/window-frozen.csv) · [Compared with Round 29](r31/window-vs29.csv) · [Compared with Round 30](r31/window-vs30.csv)

The second set was frozen before scoring the first two candidate rules. It crosses five rooms with 22, 24, 27 and 31 fps, new geometry, staggered pad depth, varying shutter and wrist height, sequential guides and 144, 111, 93 and 77 ms passages. No take was filtered by guide success. The renderer and pressure model are shared with the first set.

| Frames | Added delay | Camera, 29 → 30 → 31 | Assisted, 29 → 30 → 31 |
|---:|---:|---:|---:|
| 64 | 0 ms | 814 → 813 → 828 (+15, −0) | 873 → 877 → 884 (+7, −0) |
| 32 | 0 ms | 811 → 810 → 825 (+15, −0) | 868 → 872 → 879 (+7, −0) |
| 64 | 30 ms | 621 → 623 → 636 (+14, −1) | 799 → 795 → 801 (+6, −0) |
| 32 | 30 ms | 617 → 619 → 632 (+14, −1) | 795 → 791 → 797 (+6, −0) |

**One delayed repeat got worse at both buffer sizes** relative to Round 30. Relative to Round 29, native visual changes were +25/−11 and delayed changes +17/−2. Assisted changes were +13/−2 and +3/−1. Nine of the eleven native visual losses were repeats where the preceding attack already predated the oldest frame. The struck hand could rise and turn back down within the comparison. All three builds matched 959 targets at 64 frames and 955 at 32, with no extra notes at these two delays.

The strict candidate vetoed every overlap. It gave up 11 native and 13 delayed visual fixes per buffer compared with Round 30 here, plus three native board-edge fixes in the real development data. The selected rule allows a supporting last interval even when it straddles the preceding attack. A subsequent candidate required a fully clear interval. That restored the other two native visual losses here, but cost four correct camera assignments per buffer in the real delivery tests. Those four trials used the same board excerpt with phase 10 of jitter, dropped frames, stalls and step changes. We rejected the stricter rule.

At 50 and 80 ms all event digests remained unchanged in both new sets. The [original 15 two-pad controls](r31/standard.csv) kept every event at all four delays. The separate six-pad synthetic scenes remained at 480/573 and 478/573 at native timing. The edited dense couch remained at 171/210 at each size.

## Reproduction

Only aggregate counts, generated input fingerprints and event digests are tracked. The local private-input check stops on missing or changed recordings. The comparison adds only the optional surface reporter to the Round 30 delivery tool. Use a clean build folder and the same generator environment as [Round 30](ROUND-30.md).

```sh
export VECLIB_MAXIMUM_THREADS=1
mkdir -p build/r31
for ref in 48f6aab 4c6fe55; do
  mkdir -p "build/r31/$ref"
  git archive "$ref" Package.swift Sources Tests eval/Info.plist | tar -xf - -C "build/r31/$ref"
  cp Sources/DrumsEval/DeliveryStudy.swift "build/r31/$ref/Sources/DrumsEval/"
  swift build --package-path "build/r31/$ref" -c release --product couch-drums-eval
done
swift test -c release
swift build -c release --product couch-drums-eval
after=.build/release/couch-drums-eval
r29=build/r31/48f6aab/$after
r30=build/r31/4c6fe55/$after
python3 -B eval/surface_rebound.py --before "$r30"
cmp build/r31/surface.csv eval/r31/surface.csv
python3 -B eval/two_pad_replay.py --before "$r30" --after "$after" --out build/r31/standard
cmp build/r31/standard/two-paired.csv eval/r31/standard.csv
for set in rebound window; do
  python3 -B eval/two_pad_replay.py --before "$r30" --after "$after" --family "$set" --out "build/r31/$set-vs30"
  python3 -B eval/two_pad_replay.py --before "$r29" --after "$after" --family "$set" --out "build/r31/$set-vs29" \
    --inputs "build/r31/$set-vs30/two"
  for v in 29 30; do cmp "build/r31/$set-vs$v/two-paired.csv" "eval/r31/$set-vs$v.csv"; done
done
for q in 64 32; do
  python3 -B eval/check_replay.py --tag astra31 --quantum "$q" --skip-build --modes default \
    --parts couch all confirm synthetic private holdout tile
done
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
```

The selected release passed 189 Swift tests, 98 Python tests and 78 default replay comparisons at each buffer size. The Mac app, iOS Simulator app and unsigned device archive passed the bundle checks. Offscreen trials covered normal routing, the earlier-frame comparison and setup controls. We did not test live playing or use a physical phone or speaker probe.
