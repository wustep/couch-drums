# Round 28 · A camera timing trial for two reversed pads

**A two-pad player can now try earlier motion for one check.** A new wood-on-board recording improved from 12 to 23 correct out of 40 contacts when the first four accepted guide taps per side chose the timing. Changing the guide selection often removed the offer. The default stays unchanged. The four original tabletop excerpts still score 64/160 with 64-frame audio and 59/160 with 32. Camera accuracy remains a release blocker.

## In the app

Choose **Setups → New from template → Table pair** for a left hi-hat and right snare, or use any two mic pads. Align the outlines. In **Mic + camera**, leave Ensemble, surface audio and extra wait off. Open **Practice → Check a pair**. Alternate four taps per side, then rest for two seconds.

* The app needs all eight single mic responses, no misses and no extra notes. At least three responses on **each** pad must have triggered the opposite pad. An incomplete check, a chord or a rest hit rules out the offer.
* At each response, review the dominant outline on the last delivered camera frame and up to three earlier ones. Require at least three actual opposite votes per side on the latest frame. A missing or tied vote gives neither side credit. An earlier position must agree with at least three taps per side. Maximize agreement on the weaker side, preferring the more recent frame in a tie.
* **Try earlier motion** repeats the same check. It changes only single-voice camera proposals using already delivered motion. There is no extra wait. Silence, chords and the microphone detector keep their usual behavior. Invalid frame times, large gaps and expired corrections fall back to the original focus.
* Normal timing returns at the end of the trial, including cancellation. **Use earlier motion** appears only after both pads improve to at least three correct out of four, with all eight prompts answered and no extra notes. It lasts for this live session. The camera bar turns it off. Stopping, changing the setup or camera geometry, starting a recording or switching to sensor mode clears it. It is never written to a saved setup.

The app retains numeric votes during the first check and up to five of them during corrected play. A different stroke on the repeat can change the result. Slower alternating prompts cannot certify a fast roll.

## What the recordings test

The replay runs the production Swift camera masks, the shared vote selection and the single-voice routing rule. The guide consists of the first four **accepted** crossings per side from the original prefix. The later scored interval supplies no votes for choosing the offset. Each original emission trace must match the frozen timestamp, velocity and assignment fingerprint. The two notebook passages share a verified identical guide. They count as one setup.

This measures the **motion rule alone**. Recorded guide opportunities are not a live Pair check. The replay cannot certify the separate wrong-response criterion, the new repeat, OS delivery jitter or a player's decision to keep it. The live path publishes focus as frames arrive. The replay evaluates the latest available proposal at the input timestamp.

Each cell gives correct pads before → after. Native timing means no artificial camera delay. The two block sizes reuse the same contacts.

| Real recording | Targets | 64 frames | 32 frames | Earlier frames |
|---|---:|---:|---:|---:|
| Four original tabletop excerpts | 160 | 64 → 64 | 59 → 59 | 0 |
| Rapid pen, separate passage | 23 | 7 → 7 | 7 → 7 | 0 |
| Tile | 10 | 3 → 3 | 3 → 3 | 0 |
| Notebook, first | 22 | 2 → 18 | 2 → 18 | 3 |
| Notebook, later | 22 | 2 → 20 | 2 → 21 | 3 |
| Wood on board | 40 | 12 → 23 | 12 → 23 | 2 |
| 15 continuous indoor rooms | 242 | 200 → 200 | 200 → 200 | 0 |

At 30 ms the notebook still chose two frames back. At 50 and 80 ms nothing changed on any setup. Counts on the original eight exercises match the [previous timing study](ROUND-27.md) throughout. Of 64 original private conditions, 48 had sufficient guide crossings. The two new wood grids add eight eligible conditions. All 30 indoor conditions had sufficient crossings and kept the original assignments. Indoor emissions remain 365 and 366, including 83 annotated scrapes at each block size. The rolling timing correction cannot recover a missing onset or silence a scrape.

Full paired results include [original 64](r28/pair64.csv), [original 32](r28/pair32.csv), [wood 64](r28/wood-pair64.csv), [wood 32](r28/wood-pair32.csv), [rooms 64](r28/rooms64.csv) and [rooms 32](r28/rooms32.csv). They include all changed assignments, fixes, spoiled assignments and the earlier six-example study for comparison.

## Independent wood exercise

The new private exercise shows two wooden blocks on a board from an oblique angle at 30000/1001 fps. The 48 kHz mono input comes from the accompanying stereo capture. Twelve earlier guide opportunities precede 40 physical contacts in a continuous 6.37-second passage, 21 left and 19 right. The median separation is 149 ms with a 66–284 ms range. Two contacts are very soft and two pairs have overlapping ±35 ms matching windows. There are no marked simultaneous strikes. This is another setup. We cannot verify performer independence. The input and labels were frozen before scoring. Media, labels and event traces remain private.

| Additional camera delay | R11 main | R12 `840e4bf` | Default | Ensemble | Earlier motion | Matched onsets |
|---|---:|---:|---:|---:|---:|---:|
| Native | 12/31 | 12/31 | 12/31 | 12/31 | 23/31 | 31/40 |
| 30 ms | 22/36 | 22/36 | 22/36 | 22/36 | 22/36 | 31/40 |
| 50 ms | 23/39 | 23/39 | 23/39 | 23/39 | 23/39 | 31/40 |
| 80 ms | 26/39 | 26/39 | 26/39 | 26/39 | 26/39 | 31/40 |

The first five columns of scores give correct / emitted notes. R11, R12 and both current modes agree event for event at each delay in the [64-frame archive comparison](r28/wood64.csv). The [32-frame current modes](r28/wood32.csv) have the same counts. The native correction fixed 11 assignments and spoiled zero. A simple left-right swap would have scored 19. Nine missed onsets remain.

**Selection matters.** Four taps per side gave 0 and 1 correct votes on the latest frame, with 4 and 3 opposite votes. Two frames earlier gave 4 and 3 correct votes. Using all six gave 0 and 2 latest, 6 and 4 earlier, which would leave the rule off ([64](r28/timingWood64.csv), [32](r28/timingWood32.csv)). A separate [64](r28/subsets64.csv) and [32](r28/subsets32.csv) regional-motion sensitivity check tried all 225 four-of-six combinations. At each size, 165 chose normal timing, 12 chose one frame earlier and 48 chose two. Both earlier offsets scored 23. This is sensitivity analysis on one recording. The app always uses the actual four responses and never searches subsets for a favorable result.

## Generated scenes and regression checks

The five generated multi-limb scenes and the dense couch have more than two pads, so the correction is unavailable. Native synthetic scores stayed at 480/573 and 478/573 for default and 471/573 and 468/573 for Ensemble at 64 and 32 respectively. Dense couch stayed at 171/210 for default and 172/210 for Ensemble. All 312 baseline comparisons matched. No synthetic improvement motivated the trial.

## Reproduction

The private replays require the existing local inputs. The Python tests read the anonymous aggregate ledgers. The controller test uses generated pixel changes and no capture or playback.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
PYTHONPATH=eval python3 -c 'import round13 as r; [r.build(v) for v in r.ARCHIVES]'
python3 eval/wood_replay.py
python3 eval/pair_replay.py
for q in 32 64; do
  python3 eval/check_replay.py --tag r28 --quantum "$q" --skip-build \
    --parts couch all confirm synthetic private holdout tile
done
for result in eval/r28/*.csv; do cmp "$result" "build/r28/${result##*/}"; done
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
bash scripts/render.sh
```

All 172 Release Swift tests and 85 Python tests passed. Rebuilding both archived evaluators reproduced the wood scores. The silent controller checks covered an early cancellation with an outstanding correction, an incomplete repeat, edit invalidation, explicit use and stopping. Offscreen layouts were inspected on Mac and at a 320-point phone width. Release Mac, iOS Simulator and unsigned device builds passed. The unsigned iOS archive passed the bundle ID, privacy resource and absent encryption key checks. No live capture or audible test was run.
