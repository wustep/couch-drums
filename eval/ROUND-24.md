# Round 24 · How many hits depend on an audio block boundary?

**The 32-frame path lost five correct tabletop notes.** Mac asks for 32 frames, iPhone asks for 64, and the hardware can deliver another size. Both are now covered by the offline suite. The 64-frame results quoted earlier describe one operating point. We kept the input settings and detector unchanged. Changing the buffer would not resolve the room failures.

## Full replay

Each run learns the guide and plays the later interval with the same block size. These are software replays at the source rates, without hardware timing measurements. The camera still sees only frames available at the decision deadline. Each cell gives **correct zone / emitted notes**. The full ledgers include every take at each camera delay, guide acceptance, chords, extras and trace digests.

| Native real material | Targets | 64 default | 32 default | 64 Ensemble | 32 Ensemble |
|---|---:|---:|---:|---:|---:|
| Edited couch | 210 | 171/195 | 171/196 | 172/209 | 172/209 |
| 15 indoor, vision | 242 | 200/365 | 200/366 | 200/365 | 200/366 |
| 15 indoor, assisted | 242 | 208/365 | 207/366 | 208/365 | 207/366 |
| Four tabletops | 160 | 64/108 | 59/103 | 62/112 | 57/107 |
| Rapid pen passage | 23 | 7/12 | 7/11 | 7/12 | 7/11 |
| Third player, tile | 10 | 3/10 | 3/10 | 3/10 | 3/10 |

| Generated separately | Targets | 64 default | 32 default | 64 Ensemble | 32 Ensemble |
|---|---:|---:|---:|---:|---:|
| Five multi-limb rooms, native | 573 | 480/610 | 478/606 | 471/624 | 468/619 |

Compare the [32-frame full suite](r24/scores32.csv), [rapid](r24/holdout32.csv) and [tile](r24/tile32.csv) to their [64-frame](r22/scores.csv), [rapid](r20/holdout.csv) and [tile](r22/tile.csv) counterparts. All labels are shared. Only two of 156 entire rows were identical across sizes, including precise timing and velocity digests. Equal totals can hide differences.

The four tabletop recordings had 106/160 matched onsets at 64 and 100/160 at 32. The pen take alone fell from 12/42 to 6/42. The two pads there had just three and two accepted guide taps at either size. At 30, 50 and 80 ms camera delay the tabletop totals at 32 were 57, 56 and 55 correct in default mode. Tile still had all ten onsets, yet seven went to the wrong side at native timing.

The [indoor breakdown at 32](r24/indoor32.csv) shows 234 timed matches, the same total as at 64. Both sizes fired on 83 annotated scrapes, 11 other contacts and three bounces. Other unclassified emissions increased from 34 to 35. No change to the block size solves those false triggers.

## How stable are individual attacks?

The [alignment study](r24/stability.csv) reruns the production C detector from a cold start at eight equally spaced block offsets. Zero padding before the first block changes the buffer boundary while the clock for the original PCM stays fixed. We score only the original interval. We use 32 and 64 frames at thresholds 0.009, 0.018 and 0.036. These change relative sensitivity by about 6 dB in either direction. This does not model clipping, automatic gain control or a device's noise floor.

One reference is one onset group. Each detection consumes at most one reference within 35 ms. No guide floor, camera evidence or speaker reference enters this cold test. Its counts can differ from the calibrated replay above. The eight offsets reuse the same marks. They measure sensitivity to alignment and do not multiply the amount of evidence.

| Real targets, threshold 0.018 | Targets | Always hit, 64 | Sometimes, 64 | Never, 64 | Always hit, 32 | Sometimes, 32 | Never, 32 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Four tabletops | 160 | 99 | 15 | 46 | 96 | 10 | 54 |
| Rapid pen | 23 | 8 | 6 | 9 | 7 | 7 | 9 |
| Tile | 10 | 10 | 0 | 0 | 10 | 0 | 0 |
| 29 historical field excerpts | 1,443 | 1,405 | 13 | 25 | 1,386 | 15 | 42 |
| Four optical roll exercises | 181 | 0 | 17 | 164 | 0 | 12 | 169 |

On the **synthetic** scenes, 374 of 395 onset groups were always found at 64, four sometimes and 17 never. At 32 the counts were 371, seven and 17. Generated strokes and tile have much more reliable onsets than the real pen passages.

At 32 frames, reducing the threshold to 0.009 raised average tabletop matches from 101 to 130 out of 160. It also raised average extras from 3.38 to 9.00. Across the 29 field excerpts, average scrape detections rose from 267.38 to 279.75 of 358. Detections outside marks or repeated on the same mark rose from 943.38 to 1,211.88. Sparse annotations leave many of these detections unclassified. Raising the threshold to 0.036 reduced scrape triggers to 243.13 but lost about 35 marked hits. These results argue for testing sensitivity on the player's own taps before saving a change.

## Rejected camera filter

We tested whether three frame differences showing sustained motion across a learned strike axis could identify a scrape. The axis was the mean of doubled angles of six guide motions so either direction on the same line counted together. The check required four usable directions and axis coherence of at least 0.5. The dominant patch had to be twice as active relative to guide strength as the runner-up. All three differences had to reach one quarter of normal flow and contrast, with net coherence at least cos(30°) and motion at least 60° off the strike axis.

This was a veto simulation on the existing 64-frame crossings. It preserved trigger state and used the latest four available images about 33 ms apart. Added lag moved only the guide and veto frames. It used the indoor, couch and generated sets. No private clip was used in this experiment.

| Additional camera lag | Indoor scrapes stopped / 83 | Indoor targets lost / 234 | Couch groups lost / 172 | Synthetic groups lost / 374 |
|---|---:|---:|---:|---:|
| Native | 2 | 2 | 0 | 2 |
| 30 ms | 2 | 6 | 0 | 7 |
| 50 ms | 4 | 10 | 13 | 5 |
| 80 ms | 2 | 8 | 3 | 8 |

At native timing the two lost hits already had wrong vision assignments. A precision metric alone would reward removing them. Assisted routing had one correct, so it dropped to 207. We rejected the filter. See the [separate counts](r24/transverse.csv).

## Reproduce

Use the existing local media. Private inputs and their event traces stay under the ignored clip directory. The [field and roll sources](ROUND-8.md) and the [disjoint field roster](ROUND-21.md) retain their earlier splits.

```sh
swift build -c release --product couch-drums-eval
for q in 32 64; do
  python3 eval/check_replay.py --tag r24 --quantum "$q" --skip-build \
    --parts couch all confirm synthetic private holdout tile
done
python3 eval/onset_stability.py build/stability.csv
cmp build/stability.csv eval/r24/stability.csv
python3 eval/indoor_errors.py build/r13/trace/r24-32-default eval/r24/scores32.csv build/indoor32.csv
cmp build/indoor32.csv eval/r24/indoor32.csv
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
```

A second run reproduced all **156/156** 32-frame conditions. The 64-frame run matched the previous **156/156** conditions. The attribution tool reproduced every R21 indoor category count on all 15 recordings. The cold test made 2,112 starts across 44 excerpts and reproduced the aligned R21 field and roll counts. All 159 Release Swift tests and 62 Python tests passed. Release builds passed for Mac, iOS Simulator and unsigned iOS device. The operating system's actual buffer choices and resulting live behavior remain untested in this round.
