# Round 22 · Which hand is coming down?

**Keep the limited camera correction. Release remains blocked.** At native timing, the default tracker now assigns 64/160 tabletop notes correctly, up from 61/160. It corrected four notes and spoiled one. These gains come from a single performer. The additional room checks were flat in aggregate. A previously unseen player on a tiled floor still got just 3/10 correct at native timing despite perfect onset recall.

## Change and scope

At about 30 fps and below, a hand can move too far between pictures for signed motion at any one pixel to be reliable. The learned scene vector therefore discards that direction. Two similar gestures can leave the same bright outline, even when one hand is rising and the other is falling.

The tracker now sums vertical flow inside each learned outline before discarding it. An almost stationary patch contributes little, using the same 62% guide-level floor as the existing local detector. The typical motion weight is estimated from the saved brightness template. A single winning pad can yield to a descending competitor when their outlines are separated and the second pad already matches the scene. Similar guides get the largest correction. Older frames carry less weight. The algorithm never assumes that hands alternate.

The change runs on the camera path and uses only the latest delivered picture and its predecessor. It adds no wait for a future frame. Chords, Ensemble, the fast-camera branch, the microphone gates, evidence for the optional acoustic classifier and the saved guide format stay unchanged. A dropped frame on a faster camera can put that frame pair on the low-rate path.

We explored guide centering, directional smoothing and local normalization using the original tabletop and generated inputs. We froze one Swift candidate before checking the other recordings and the later player. The integrated version reuses a vector buffer and indexes learned sources in their original geometric order. Its 13 changed traces in the original suite reproduced the frozen candidate exactly.

## Real recordings

Each cell is **correct / emitted**. Timing, emissions, guide acceptance and complete chord counts in the original suite were preserved. These are [R21's reference scores](r13/scores.csv), [R22's full scores](r22/scores.csv) and the [changed assignments](r22/swaps.csv). The earlier detector deliberately remained in place in [Round 21](ROUND-21.md).

| Original tabletop · 160 | R21 default | R22 default | Ensemble, both | Corrected / spoiled |
|---|---:|---:|---:|---:|
| 0 ms | 61/108 | 64/108 | 62/112 | 4/1 |
| 30 ms | 60/109 | 62/109 | 60/110 | 2/0 |
| 50 ms | 62/108 | 62/108 | 62/108 | 0/0 |
| 80 ms | 59/108 | 59/108 | 59/108 | 0/0 |

Native zoned F1 rose from 45.5% to 47.8%. Board center gained one correct assignment, desk paper gained two, and pen table was unchanged. On board edges the split went from 29 left and zero right to 27 left and two right. One right strike was recovered and one left strike was lost. Only 1 of 21 right strikes was correct. The dominant failure persists.

### Separate rapid tests

The [previous pen exercise](r20/holdout.csv) still has incomplete guides. All traces were unchanged at 7/12, 7/12, 8/12 and 8/12 for the four delays. Eleven of 23 strikes never reached routing.

The [new tile exercise](r22/tile.csv) uses a third performer, two hands and a fixed 30 fps view of a tiled floor. The 44.1 kHz track has distinct acoustic attacks for all ten landings. Each engine accepted six separate guide attempts per side. The scored burst lasts just 0.847 seconds. Intervals span 37–103 ms and five gaps are shorter than the combined ±35 ms matching windows. Each emission can match only once. An apparent edit separates parts of the exercise, and video appears to trail audio by roughly two frames. We kept the original alignment, froze labels before replay and tested the same fixed delays. The clip offers little information about false triggers during rest.

| Tile · 10 | R11 main | R12 original | R21 | R22 default | R22 Ensemble |
|---|---:|---:|---:|---:|---:|
| 0 ms | 3/10 | 3/10 | 3/10 | 3/10 | 3/10 |
| 30 ms | 5/10 | 5/10 | 5/10 | 5/10 | 5/10 |
| 50 ms | 6/10 | 6/10 | 6/10 | 6/10 | 6/10 |
| 80 ms | 5/10 | 5/10 | 5/10 | 6/10 | 5/10 |

R11 (`8b5d78b`), R12 (`840e4bf`), R21 and Ensemble had identical emissions at each respective delay. R22 changed one condition. The differing delays reuse the same ten marks and cannot establish the best camera setting for another room.

### Other real controls

| Source | Targets | Vision before and after | Assisted before and after |
|---|---:|---:|---:|
| Nine continuous indoor | 90 | 76/154 | 78/154 |
| Six indoor confirmations | 152 | 124/211 | 130/211 |
| 14 additional fixed excerpts | 523 | 413/545 | 421/545 |
| 15 additional historical blind excerpts | 268 | 186/302 | 189/302 |

Both modes preserved all 15 continuous indoor traces and the edited couch assignments. Native couch scores remain 171/195 default and 172/209 Ensemble on 210 references. See [Round 13](ROUND-13.md) for each delay. There are still 131 unmatched indoor emissions.

The [additional rooms](r22/rooms.csv) use reviewed windows in older recordings. Excluding the indoor and training prefixes leaves 29 excerpts from 15 other recording sessions. They are historical checks. All 58 score rows stayed identical. In take05 a leaf-to-rock error disappeared and another appeared on a different strike. The old evaluator exports the visual error list but no assisted per-note trace. Equal assisted scores cannot rule out swapped decisions.

## Synthetic recordings

| Five scenes · 573 | R21 default | R22 default | Ensemble, both | Corrected / spoiled |
|---|---:|---:|---:|---:|
| 0 ms | 473/610 | 480/610 | 471/624 | 8/1 |
| 30 ms | 413/576 | 415/576 | 415/594 | 5/3 |
| 50 ms | 349/563 | 354/563 | 348/576 | 10/5 |
| 80 ms | 260/542 | 259/542 | 246/530 | 6/7 |

Only the two 30 fps rooms changed. The 80 ms default lost one correct note. The decision to keep the change rests on the real two-hand improvements with no net loss on the additional real recordings. Physical device performance and generalization to more players remain unverified.

## Verification

The four new Swift tests cover opposing directions under either contrast polarity, reversed pad order, disjoint and overlapping regions, cold fallbacks, stale frames, and unchanged acoustic evidence. The previous camera implementation failed 13 assertions on these cases. The integrated implementation passed all 156 Release Swift tests and all 51 Python tests. Release Mac, iOS Simulator and unsigned device builds passed the bundle checks. No hardware capture or speaker playback was used.

With the local media and a Release evaluator from R21 at `a37bf20`, run the following. The app and simulator builds are independent of the private material. All per-event private data stays inside the ignored directory. The checked-in tests can audit the tables without recordings.

```sh
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/check_replay.py --tag r22check --parts couch all confirm synthetic private holdout tile
python3 eval/camera_controls.py --before "$R21_EVAL" --out build/rooms.csv
python3 eval/holdout.py --case tile --r21 "$R21_EVAL"
```

The final command also requires the archived R11 and R12 evaluators described in the [original protocol](ROUND-13-PROTOCOL.md). The full R22 comparison uses the R20 rapid ledger separately from the tile ledger.
