# Round 25 · Try a mic setting for one check

A more sensitive mic caught **19 more correct tabletop notes** at both block sizes. All 19 came from one pen performance. It also picked up 17 or 18 more indoor scrapes. The default stays at 0.018. You can now try a different setting against the same prompts and save it only if the result improves.

## Using the trial

Finish a Quick check or Pair check with **Mic + camera**. Open the result list. The app offers one repeat when the pattern has at least four prompts, the mic picked up at least one response and every pad uses mic triggering.

* **Try higher sensitivity** appears after two or more misses and no extra notes. It halves the amplitude threshold.
* **Try lower sensitivity** appears when every prompt received a response and there was a hit during rest, or when every prompt was correct and at least two extra notes played. It doubles the threshold.
* One miss, a completely silent check, conflicting evidence or wrong pads alone do not justify a change. The trial stays within the existing slider range. Imported values outside that range are left alone.

Repeat the same strokes at the same strength. A mic threshold affects the whole setup and also scales the learned floor. The saved setup, camera guides and hardware gain stay untouched during the trial. The original threshold returns as soon as the check ends, even when cancelled. No recording is saved.

The app compares the same prompts and the same rest period. Neither misses nor wrong assignments can increase **on any pad**. Total extras and rest hits cannot rise. Higher sensitivity must recover responses and correct taps. Lower sensitivity must reduce extras. A worse, tied or incomplete comparison has no Save action. A device restart or setup edit invalidates the offer. **Save sensitivity** explicitly keeps the new value. **Done** leaves the old setting active.

One repeat cannot separate a change in playing from an effect of the mic setting. Quick check and Pair check use broad cue windows. They cannot certify rapid rolls or distinguish a scrape from speaker bleed. Test other surfaces after changing sensitivity.

## Independent replay of both settings

The offline study forces both choices on every default recording. Guide acquisition uses the original threshold for all three columns. The scoring run uses the trial setting from the start of each recording, including detector warm-up before the cut. The guide is fixed. Camera data, guide acceptance, profiles and labels stay the same. This estimates the cost of an indiscriminate change. It cannot predict which players would qualify for a trial or whether they would accept one. Each cell gives **correct zone / emitted notes** at native camera timing.

| Real recordings | Targets | 32 saved | 32 higher | 32 lower | 64 saved | 64 higher | 64 lower |
|---|---:|---:|---:|---:|---:|---:|---:|
| Four tabletop excerpts | 160 | 59/103 | 78/140 | 53/89 | 64/108 | 83/142 | 54/90 |
| Separate rapid pen passage | 23 | 7/11 | 8/13 | 5/8 | 7/12 | 8/13 | 5/8 |
| Third player on tile | 10 | 3/10 | 3/10 | 3/10 | 3/10 | 3/10 | 3/10 |
| Dense couch | 210 | 171/196 | 171/196 | 162/186 | 171/195 | 171/195 | 165/192 |
| Indoor vision | 242 | 200/366 | 206/401 | 196/355 | 200/365 | 206/400 | 196/355 |
| Indoor assisted | 242 | 207/366 | 213/401 | 203/355 | 208/365 | 213/400 | 204/355 |

| Generated scenes | Targets | 32 saved | 32 higher | 32 lower | 64 saved | 64 higher | 64 lower |
|---|---:|---:|---:|---:|---:|---:|---:|
| Five multi-limb rooms | 573 | 478/606 | 489/627 | 452/568 | 480/610 | 486/621 | 453/569 |

At 64 frames the higher setting increased matched tabletop onsets from 106 to 135. The other three excerpts each kept the same number of correct native notes. The higher sensitivity recovered six indoor assignments across three rooms at 64 frames and across four at 32. At 80 ms delay the four tabletop scores went from 59/108 to 63/142. Zoned F1 fell from 44.0% to 41.7%. Matching the right hand remains a release blocker.

Across the 15 continuous rooms the higher setting recovered six matched contacts at each block size. At 64 frames the 35 additional emissions included 17 more scrapes, 11 more unclassified notes and one other physical contact. Lower sensitivity removed just one annotated scrape while losing four matched contacts. The [32-frame](r25/rooms32.csv) and [64-frame](r25/rooms64.csv) breakdowns keep these categories separate.

The paired [32-frame](r25/paired32.csv) and [64-frame](r25/paired64.csv) ledgers cover 78 conditions per direction at each size. Each includes both event fingerprints and the original and trial counts. The endpoints are 0.009 and 0.036 for the standard 0.018 setup. Earlier [block alignment work](ROUND-24.md) isolated the cold detector. These replays include calibration and zone routing. No synthetic gain justified a live change.

## Verification

```sh
swift test -c release
swift build -c release --product couch-drums-eval
for q in 32 64; do
  python3 eval/check_replay.py --tag r25 --quantum "$q" --skip-build \
    --parts couch all confirm synthetic private holdout tile
  python3 eval/level_trials.py --quantum "$q"
  cmp "build/r25/paired$q.csv" "eval/r25/paired$q.csv"
  cmp "build/r25/rooms$q.csv" "eval/r25/rooms$q.csv"
done
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 164 Release Swift tests and 65 Python tests passed. Both 156-condition unchanged-setting suites matched their frozen baselines. The final executable reproduced all 96 private trial conditions from the isolated level experiment, including their event digests. The silent controller checks covered cancellation, restoration, invalidation, a single explicit save and a repeat at the saved value. We inspected offscreen Mac, phone and 320-point layouts. Release builds passed for Mac, iOS Simulator and unsigned device. A fresh unsigned iOS archive contained the expected privacy manifest, bundle ID and no export declaration. The user trial itself has not been evaluated with a live player.
