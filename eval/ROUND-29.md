# Round 29 · Did earlier motion help on the same taps?

**The repeat now scores both camera choices on the same eight taps.** A player can do better on a second try even if the timing correction never changes a note. In that case the app keeps the usual timing. A test with changing frame delivery also found a case where the existing correction actively hurt. We kept the default tracker and the microphone gates unchanged.

## What counts in the app

[Round 28](ROUND-28.md) still determines when to offer the trial. During the repeat the camera sends the ordinary pad index alongside a changed single-pad choice. The render callback returns that index on the note it actually played. A new camera frame can change the ordinary choice while the audible pad stays the same. The command queue now distinguishes those cases. A chord, silence, manual note or loop repeat never carries a two-pad correction. The extra index has no effect on the sound.

The result compares the ordinary and earlier choices, including how many wrong choices became correct and how many correct choices became wrong. **Use earlier motion** requires a net gain on each physical pad against both the original check and the ordinary choices during the repeat. The player still needs at least three correct responses per pad, one mic response to every prompt and a clean rest. Lost audio queue writes invalidate the comparison. The new check keeps only numeric results in memory. It adds no audio wait, makes no recording and changes no saved setup.

This measures which pad the same delivered frame would have chosen. It cannot measure how a player would have reacted to hearing a different note, how often a live check qualifies, or how well a slow check predicts a fast roll.

## Delivery stress test on real recordings

The [64-frame](r29/delivery64.csv) and [32-frame](r29/delivery32.csv) tables use two notebook passages with one shared guide and the separate wood-on-board exercise. They represent **two setups**. Each block size has 12 constant-delay controls plus 144 perturbed runs. All 24 controls reproduced the corresponding Round 28 counts, guide votes and chosen offset. The same recording, delay and perturbation are used for the ordinary, earlier and experimental choices. The play labels enter only after the choices are made.

Each recording starts at 0, 30, 50 or 80 ms of camera delay. Repeat a fixed 17-frame cycle of −8 to +8 ms of jitter at three phases. Clamp negative delays to zero and queue successive deliveries at least 1 ms apart. Test jitter alone and three separate additions to it.

- Drop every fifteenth frame. Retain the original capture times for the others.
- Stall one frame in forty by 55 ms and queue its successors.
- Add 40 ms after the guide. The change begins 50 ms after the last offered guide cue.

The guide uses the delivered frames at each accepted crossing and relearns the surface profiles. The timing review uses the first four accepted contacts per side. The existing correction looks back a fixed number of delivered frames. The experimental alternative measures the age of that selected picture at the latest delivery during the guide, then uses the median of at least six valid observations. During play it chooses the nearest age among the latest four available pictures, preferring the more recent picture in a tie. A gap of more than half a nominal frame, a zero offset or an invalid vote leaves the ordinary route in place. Neither choice can request a future picture. The ledgers also show the unconditional one-, two- and three-frame alternatives as diagnostics.

The table shows only runs where the guide selected earlier motion. Counts are correct assignments across **repeated** targets. The other 98 runs per block size kept the ordinary route. The denominator varies because a dropped guide frame can prevent a choice.

| Schedule | Selected / runs | Repeated targets | 64 ordinary → earlier → age | 32 ordinary → earlier → age |
|---|---:|---:|---:|---:|
| Constant | 5/12 | 128 | 22 → 99 → 99 | 22 → 101 → 101 |
| Jitter | 15/36 | 384 | 65 → 290 → 290 | 66 → 296 → 296 |
| Dropped pictures | 8/36 | 212 | 47 → 147 → 141 | 47 → 150 → 144 |
| Stalls | 15/36 | 384 | 70 → 288 → 288 | 71 → 294 → 294 |
| Added delay | 15/36 | 384 | 164 → 256 → 295 | 168 → 260 → 302 |

**Reject automatic age matching.** With dropped pictures it fixed two assignments and spoiled eight at each block size. With a delay jump it fixed 57 and spoiled 18 at 64 frames, and fixed 59 and spoiled 17 at 32. Three of the 15 selected delay-jump runs at 64 and two at 32 lost ground. Even the existing earlier choice lost to ordinary timing on the first notebook passage at 30 ms, phase 10, after the jump. It scored 15 instead of 17 at 64 and 15 instead of 16 at 32.

This is a replay of the motion rule on recorded guide opportunities. It does not model the two live checks, operating-system camera jitter or a player's decision. The score uses one-to-one time matches within 35 ms. Every alternative keeps all emissions and their times. The diagnostic columns named `fixed` and `spoiled` compare earlier motion to ordinary routing. The `age_` columns compare age matching to earlier motion.

## Unchanged controls

The four original real tabletops still score 64/160 and 59/160 at native timing for 64 and 32 frames. Rapid pen remains 7/23 and tile 3/10 at both sizes. The 15 indoor recordings remain at 200/242 for vision and 208/242 and 207/242 with assistance. Unmatched indoor events still include 83 annotated scrapes at each size. These are release blockers.

**Generated separately.** The five multi-limb scenes score 480/573 and 478/573 at native timing. They and the edited couch (171/210 at each size) have more than two pads and cannot use this timing trial.

## Reproduce

Run from this round's commit with the same ignored local inputs. The Python tests audit the aggregate tables without opening the private recordings.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B eval/pair_delivery.py
python3 -B eval/pair_replay.py --out build/r29/pairs
for q in 64 32; do
  cmp "build/r29/delivery$q.csv" "eval/r29/delivery$q.csv"
  python3 -B eval/check_replay.py --tag astra29 --quantum "$q" --skip-build --modes default \
    --parts couch all confirm synthetic private holdout tile
done
for result in build/r29/pairs/*.csv; do cmp "$result" "eval/r28/${result##*/}"; done
python3 -B -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

## Verification

All 175 Release Swift and 88 Python tests passed. Both block sizes reproduced all 78 default replay conditions each. All 102 paired timing rows across both sizes matched Round 28. The Mac and simulator builds and unsigned iPhone archive passed the bundle checks. I inspected the repeat result on the Mac and a narrow phone rendering. The installed Mac app matched the Release executable. Live playing and a physical iPhone remain untested.
