# Round 26 · When does surface audio help?

**Leave surface audio off by default.** In four tabletop excerpts at native timing and 64-frame input blocks, the optional classifier fixed five pad choices and spoiled five. It helped more on the edited couch clip and in the 15 indoor rooms. A new recording exposed a severe timing failure with only one usable guide. The switch cannot help there. Unfamiliar camera setups still block release.

## Same strikes, two routes

The old multi-limb benchmark deliberately discarded acoustic templates. It could test the visual tracker and learned mic floor, but could not measure the user-facing **Use surface audio** switch. The new comparison keeps a separate copy of each completed template. The ordinary visual run remains unchanged.

Each row now compares two choices at **the same microphone crossings and camera deadlines**. The second route is available only with two or more learned sound profiles, as in Studio. It uses the first 5 ms of microphone samples, the speaker bound when available and the production surface router. It cannot ask the camera for another frame. Direct contacts and existing visual chords remain protected. A partial final attack cannot finish an assisted decision. No such truncation occurred here.

We count correct pads after the standard one-to-one 35 ms assignment. A fixed or spoiled reference is a label that became correct or ceased to be correct after rematching. One rerouted attack can affect more than one label. We also rescore after adding the exact capture window to assisted note times. This is a lower bound on waiting time. It excludes queueing, hardware and speaker latency. The two fingerprints use different schemas. The visual one follows its original benchmark, while the assisted one includes times and zones with velocity zeroed.

The [32-frame](r26/surface32.csv) and [64-frame](r26/surface64.csv) ledgers each contain 134 conditions across both modes. All 268 visual fingerprints matched. All 60 indoor assisted fingerprints and their delayed scores also matched the earlier independent implementation. The ledgers include counts for every room, delay, guide availability, chord completion, corrections and regressions.

## Real recordings

Each cell gives **vision → assisted correct notes** at native timing, measured at the crossing. The denominator includes misses and rooms without two sound profiles. Mac requests 32 input frames and iPhone requests 64. Both are software simulations.

| Recording | Targets | Default 32 | Default 64 | Ensemble 32 | Ensemble 64 |
|---|---:|---:|---:|---:|---:|
| Four tabletop excerpts | 160 | 59 → 62 | 64 → 64 | 57 → 63 | 62 → 65 |
| Separate rapid pen passage | 23 | 7 → 7 | 7 → 7 | 7 → 7 | 7 → 7 |
| Tile | 10 | 3 → 3 | 3 → 3 | 3 → 3 | 3 → 3 |
| New notebook recording | 22 | 2 → 2 | 2 → 2 | 2 → 2 | 2 → 2 |
| 15 indoor controls | 242 | 200 → 207 | 200 → 208 | 200 → 207 | 200 → 208 |
| Dense couch | 210 | 171 → 176 | 171 → 174 | 172 → 179 | 172 → 176 |

Only three of the four tabletop excerpts had two acoustic guides. All three belong to one performance. On the 64-frame default path, the center take dropped from 22 to 21, the edge take rose from 17 to 18 and the other two tied. The 15 indoor rooms had nine fixes and one regression with 365 notes still emitted. The classifier cannot rescue a missing crossing or prevent handling noise from triggering the detector. Adding the 5 ms capture window cost two of the 176 correct couch assignments at 32 frames. There was no native tabletop difference after that shift.

| Default tabletop, 160 targets | 32 vision | 32 assisted | 32 after wait | 64 vision | 64 assisted | 64 after wait |
|---|---:|---:|---:|---:|---:|---:|
| Native | 59 | 62 | 62 | 64 | 64 | 64 |
| 30 ms | 57 | 61 | 60 | 62 | 68 | 67 |
| 50 ms | 56 | 58 | 57 | 62 | 66 | 65 |
| 80 ms | 55 | 53 | 52 | 59 | 61 | 60 |

### An unseen notebook setup

This private overhead recording contains 12 earlier guide opportunities and 22 later alternating fingertip contacts in a continuous 4.4-second interval. It includes about 1.86 seconds of handling without directed taps. The player crosses the page seam twice. Side follows the physical contact, and those two labels are uncertain. This is a different source and setup. Player identity is unverified. It supplies no evidence about simultaneous chords or feet. The recording, annotation and per-event traces remain local.

Before running any detector, we froze the 25 fps images, mono 48 kHz waveform and side labels together. [R11 on main, R12 at 840e4bf, current default and Ensemble](r26/paper64.csv) produced identical visual event fingerprints at each delay. The [32-frame runs](r26/paper32.csv) reproduced the same counts. At native timing all four engines matched 20 of 22 taps, chose the correct side **twice**, and emitted three extra notes. The incomplete 4/6 and 6/6 guides gave the learned pair classifier only one usable pad. R12 had no effect on this failure.

| Simulated camera delay | Native | 30 ms | 50 ms | 80 ms |
|---|---:|---:|---:|---:|
| Correct pad out of 22 | 2 | 2 | 9 | 18 |
| Emitted notes | 23 | 23 | 23 | 23 |

A clock audit found regular 40 ms video and 20 ms audio packets and accounted for the partial first audio packet. That rules out a gap in preparation. It cannot certify physical synchronization at the camera. As an exploratory check, compare the mean absolute luma change above nine levels inside each half. The more active side of the last frame before the label agreed with **0/12 guide taps and 2/22 later taps**. Two frames earlier it agreed with 11/12 and 20/22. On the original pen-table excerpt the same change went the other way, from 35/42 to 19/42. A fixed offset would put other players at risk. These observations use annotation times and are diagnostic only.

## Generated scenes, separately

| Five rooms, 573 targets | Default 32 | Default 64 | Ensemble 32 | Ensemble 64 |
|---|---:|---:|---:|---:|
| Native | 478 → 477 | 480 → 479 | 468 → 471 | 471 → 474 |
| 30 ms | 413 → 430 | 415 → 431 | 414 → 430 | 415 → 429 |
| 50 ms | 349 → 364 | 354 → 368 | 345 → 366 | 348 → 369 |
| 80 ms | 257 → 295 | 259 → 293 | 244 → 285 | 246 → 283 |

The 64-frame default still completed 90 of 151 native chords. Large simulated gains at late camera deadlines do not justify enabling assistance for everyone.

## Should direction also affect the sound comparison?

The default tracker can already favor a descending hand over a rising one at low frame rates. The acoustic comparison still gets the scores from before that adjustment. We froze a [two-line candidate](r26/direction.diff) that supplies the adjusted score of every eligible rival, including candidates that lost. Ensemble returns earlier. The visual decision and the acoustic weights stay the same. We required gains across real performances at both block sizes before adopting it.

| Default with surface audio | Native | 30 ms | 50 ms | 80 ms |
|---|---:|---:|---:|---:|
| Real tabletops, 32 | 62 → 67 | 61 → 62 | 58 → 60 | 53 → 59 |
| Real tabletops, 64 | 64 → 70 | 68 → 69 | 66 → 67 | 61 → 63 |
| Generated scenes, 32 | 477 → 477 | 430 → 431 | 364 → 366 | 295 → 294 |
| Generated scenes, 64 | 479 → 479 | 431 → 434 | 368 → 371 | 293 → 298 |

At 64 frames the candidate fixed seven and spoiled one native tabletop assignment. At 32 it fixed seven and spoiled two. Every changed real trace in the [32-frame](r26/variant32.csv) and [64-frame](r26/variant64.csv) suites came from the center and edge takes of the same board performance. The dense couch, 15 indoor controls, third player on tile and remaining private recordings produced identical assisted event traces. Two incomplete pen guides and the notebook did not exercise the classifier. No visual decision changed. We left the candidate out of the app.

## Verification

All 164 Release Swift tests and 71 Python tests passed. Both archived evaluators were rebuilt from local git and reproduced the notebook ledger. Release Mac, iOS Simulator and unsigned iPhone builds passed the bundle checks. This was silent offline replay.

From the repository root with existing local inputs, use the following to reproduce the results. The tests can audit all six public ledgers without any recordings.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B eval/round13.py --versions r11 r12 --build-only
python3 -B eval/paper_replay.py
python3 -B -m unittest discover -s eval -p 'test_*.py'
sandbox=$(mktemp -d "$PWD/build/r26/experiment.XXXXXX")
mkdir "$sandbox/eval"
cp -R Package.swift Sources Tests "$sandbox/"
cp eval/Info.plist "$sandbox/eval/"
(cd "$sandbox" && patch -p1 < "$OLDPWD/eval/r26/direction.diff" && swift build -c release --product couch-drums-eval)
for q in 32 64; do
  python3 -B eval/surface_comparison.py --quantum "$q"
  python3 -B eval/surface_comparison.py --quantum "$q" --variant "$sandbox/.build/release/couch-drums-eval"
  for table in paper surface variant; do
    cmp "build/r26/$table$q.csv" "eval/r26/$table$q.csv"
  done
done
```
