# Round 27 · Does the camera see the wrong part of a stroke?

**A strong result on one setup, with no evidence yet of general transfer.** The first notebook passage went from 2 to 18 correct out of 22 taps at native timing. On a later passage with a wider view, the same rule and original guide took the score from 2 to 20. All six other private excerpts and 15 indoor controls kept their original assignments. The experiment leaves the app's default tracker alone.

## The question the guide can answer

On the first [notebook passage](ROUND-26.md#an-unseen-notebook-setup), the microphone found nearly every tap. The stronger motion often belonged to the other hand. Simulating later frame delivery changed the side decision. The first passage informed the rule. We fixed the rule before testing the later passage and the indoor controls.

For two pads, replay the **actual detected guide crossings**. The private guide accepts isolated labeled opportunities within 35 ms of a crossing. Indoor recordings use the original prompt blocks. Both use the six-tap cap and 200 ms debounce. For each crossing, compare the mean absolute luma change above nine levels in the two polygons. Ties abstain. Evaluate the last delivered frame and the preceding three. A missing picture or a stale frame pair cannot vote.

1. Require at least four accepted taps per pad. On **each** pad the latest frame must agree with at most one quarter of its taps.
2. For each earlier position within 150 ms of the latest picture, take the lower of the two pad agreement rates. Require at least 75%. Select the best such position, preferring the more recent frame in a tie.
3. Freeze that position before scoring. At each later single-note crossing, use the dominant region at that position if available. Leave silence, chords and all crossing times intact. No extra camera wait or next-hand prediction is involved.

This is a measurement of regional motion in fixed outlines. It uses the original engine's trigger times and preserves all unmatched events. It does not simulate capture jitter, auto-exposure compensation or moving anchors. The left guide supplied only four accepted examples and would not have completed normal six-tap profile learning. These counts cannot establish what happens in the app's slower Pair check.

## Two passages from one recording

The second continuous 5.96-second interval follows the first with no shared test contacts. Both use the same source clock, earlier twelve guide opportunities, two polygons and full history. The new interval includes two page turns, handling and rests. It contains 22 fingertip taps, 13 on the physical left and nine on the right. Two cross the middle and six are near it. The camera framing changes between passages. No media, label times or event lists are published.

The [64-frame comparison](r27/return64.csv) repeats R11 on main, R12 at `840e4bf`, current default and Ensemble. All four agree event for event at each delay. The [32-frame comparison](r27/return32.csv) includes both current modes. The guide accepted 4 and 6 taps in each case, with 0 and 0 correct at the latest picture versus 4 and 6 three pictures earlier at native timing.

Each cell is **correct pads at 64 frames / 32 frames**. The number of targets is 22 in every row.

| Passage and camera delay | Earlier frames | Current | Timing rule | Fixed | Spoiled |
|---|---:|---:|---:|---:|---:|
| First, native | 3 | 2/2 | 18/18 | 18/18 | 2/2 |
| First, 30 ms | 2 | 2/2 | 18/18 | 17/17 | 1/1 |
| First, 50 ms | 0 | 9/9 | 9/9 | 0/0 | 0/0 |
| First, 80 ms | 0 | 18/18 | 18/18 | 0/0 | 0/0 |
| Later, native | 3 | 2/2 | 20/21 | 19/20 | 1/1 |
| Later, 30 ms | 2 | 4/4 | 20/21 | 17/18 | 1/1 |
| Later, 50 ms | 0 | 10/11 | 10/11 | 0/0 | 0/0 |
| Later, 80 ms | 0 | 16/17 | 16/17 | 0/0 | 0/0 |

The first interval kept 20 time matches and 23 emissions. The later one kept 21 matches and 25 emissions at 64 frames, 22 and 26 at 32. At 64 frames, the later interval's native zoned F1 rose from 8.5% to 85.1%. Four unmatched notes remained.

**Could a simple swap explain this?** With two pads and a single voice per crossing, reversing the 20 matched assignments on the first passage would also give 18 correct. On the later passage at 64 frames the swap would give 19 at native timing and 17 at 30 ms, against 20 for the timing rule at both delays. Most of the measured gain could come from an inversion specific to this recording. A new player and checks that vary the order of strokes still matter.

## Other real setups

See all 94 pairs in the [64-frame](r27/timing64.csv) and [32-frame](r27/timing32.csv) ledgers. They check the original event fingerprints, guide acceptance and one-to-one time matches. The rule selected an earlier frame in eight conditions, all listed above. Both block sizes reuse the same recordings.

| Native controls | Targets | 64 before → after | 32 before → after |
|---|---:|---:|---:|
| Four original tabletops | 160 | 64 → 64 | 59 → 59 |
| Separate rapid pen | 23 | 7 → 7 | 7 → 7 |
| Tile | 10 | 3 → 3 | 3 → 3 |
| 15 continuous indoor rooms | 242 | 200 → 200 | 200 → 200 |

The dense couch has more than two pads. The timing rule does not apply there. The other response to the notebook failure, raising microphone sensitivity, kept the first passage at two correct while adding one emission at 64 frames and two at 32.

## Other ideas tested and left out

* **Opposing movement.** Compare signed vertical motion to the pad's own 52 ms history. Require a departing winner and a descending competitor in separate regions. This [experiment](r27/opposing.csv) gained one native correct assignment on the original tabletop set and lost one on the separate rapid pen at both block sizes. At 64 frames it lost one on tile at 50 ms. It did not affect the 15 guided rooms or the first notebook passage. The later passage was reserved for the timing test.
* **Learn handling noise.** Use the first three distinct annotated scrape triggers over 200 ms apart as demonstrations. Hold out each example in turn. Require two to be well separated from the six-tap strike profiles and closer to the other handling examples. Only score from 200 ms after the last example. Six of nine development rooms had enough examples. One passed separation. The 5 ms acoustic comparison stopped **0 of 27** later scrape triggers at both block sizes. Fifteen came from one room. The [per-room counts](r27/handling.csv) include 32 later targets. The confirmation set stayed closed for this test.
* **Surface audio follow-up.** On 29 earlier excerpts from 15 different recording prefixes, [Round 26's candidate](ROUND-26.md#should-direction-also-affect-the-sound-comparison) changed 116 visual margins and zero final assignments. The [historical table](r27/history.csv) shows 599 correct with vision and 610 assisted in both variants, with 847 emitted notes and 791 targets. This reinforces the decision to leave the change out.

## Generated scenes, separately

All five multi-limb scenes have more than two pads and are outside the timing rule. The opposing-movement experiment lost three native assignments, 480 → 477 of 573, including two hand strikes redirected to foot pads. Delayed totals stayed 415, 354 and 259 at 30, 50 and 80 ms. With all visual guides stripped in an additional diagnostic, it gained three synthetic assignments and none in the indoor rooms. There is no case for changing the default on this evidence.

## Verification

The following replays the primary timing study from local material, including the archived CLI builds. Only anonymous aggregates and fingerprints belong in source control.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B eval/round13.py --versions r11 r12 --build-only
python3 -B eval/camera_timing.py
for q in 32 64; do
  cmp "eval/r27/timing$q.csv" "build/r27/timing$q.csv"
  cmp "eval/r27/return$q.csv" "build/r27/return$q.csv"
done
python3 -B -m unittest discover -s eval -p 'test_*.py'
```

All 164 Swift and 80 Python tests passed. Release Mac, iOS Simulator and unsigned iPhone builds passed the bundle checks. The timing study is offline. The three auxiliary studies above are recorded as aggregate results from isolated experiments.
