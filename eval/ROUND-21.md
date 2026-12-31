# Round 21 · Recovering soft strikes without rewarding scrapes

**Keep the Round 20 detector.** A second attack test lifted the default from 61 to 77 correct tabletop notes out of 160 at native timing. Every extra correct note came from one pen performance. On 29 additional recordings that test fired on 13 more annotated scratches. A separate series of scrape filters lost real contacts. None of these experiments changes live behavior. The new checks are available for future detector work.

## Where notes disappear

At 64 frames the four original private excerpts lost 54 of 160 contacts before zone assignment. The additional rapid passage lost 11 of 23. An instrumented C replay reproduced the prefix counts and temporal totals of all five real and five synthetic scenes at native timing. It classified each missed contact by the furthest gate reached in its ±35 ms window. This is a diagnostic on the raw signal. A nearby noise burst can reach a later gate than the intended contact.

| Cause identified in that window | Four real tabletop excerpts | Separate rapid excerpt |
|---|---:|---:|
| Too little contrast above the recent peak envelope | 5 | 9 |
| Insufficient edge | 3 | 0 |
| Initial rebound protection | 9 | 1 |
| Weak strike without a large enough rise | 30 | 1 |
| Too quiet relative to a ringing tail | 7 | 0 |

The rapid recording suggests a masking problem. Shortening the 16 ms retrigger guard alone would leave these gates in place.

## Three controlled changes

* **Mean** also accepts simultaneous jumps of at least 6 dB in waveform and first-difference RMS over an 8 ms exponential mean of their powers. It requires peak and edge at least four times threshold, separation from the decaying peak and the existing absolute checks. This extra evidence can qualify a strike during the first 60 ms.
* **Late** preserves all existing rebound checks for those 60 ms. Afterwards it allows the new test only when there is already measurable slope energy to mask a strike.
* **Motion** additionally requires a new visual upswing since the previous strike, delivered no more than 67 ms earlier. A material monitor reference disables this extra path. Neither future video nor an added audio wait is used.

The variants were tested in that order. Later ones respond to failures of earlier ones. The private clips are development evidence here. The separate passage is a different time span in the same performance. The comparisons use the [existing protocol](ROUND-13-PROTOCOL.md) and the [rapid-play protocol](ROUND-20.md). Guides retrain from identical prompt opportunities. Counts are **correct side / emitted** on the default path.

| Original private · 160 | R20 | Mean | Late | Motion |
|---|---:|---:|---:|---:|
| 0 ms | 61/108 | 77/129 | 77/127 | 63/110 |
| 30 ms | 60/109 | 74/130 | 74/128 | 62/111 |
| 50 ms | 62/108 | 75/129 | 75/127 | 64/110 |
| 80 ms | 59/108 | 61/129 | 61/127 | 59/108 |

| Rapid real · 23 | R20 | Mean | Late | Motion |
|---|---:|---:|---:|---:|
| 0 ms | 7/12 | 9/17 | 7/14 | 6/13 |
| 30 ms | 7/12 | 9/17 | 7/14 | 7/13 |
| 50 ms | 8/12 | 13/17 | 10/14 | 9/13 |
| 80 ms | 8/12 | 9/17 | 8/14 | 7/13 |

Late recovered 19 timed contacts in the original pen excerpt and changed acceptance from 3/6 and 2/6 to 4/6 on each side. Both pads remained uncalibrated. At 80 ms, Late increased correct assignments by only two and reduced pooled zoned F1 from 44.0% to 42.5%. Motion traded most recovered contacts for fewer mistakes, yet it lost one correct assignment on the separate passage at native timing. A replacement onset can consume the guard before a better one.

| Other checks · native timing | R20 | Mean | Late | Motion |
|---|---:|---:|---:|---:|
| Dense couch · 210 | 171/195 | 171/195 | 171/195 | 171/195 |
| Nine indoor · 90 | 76/154 | 76/160 | 76/154 | 76/154 |
| Six indoor confirmations · 152 | 124/211 | 124/212 | 124/212 | 124/212 |
| Same 15, assisted · 242 | 208/365 | 208/372 | 208/366 | 208/366 |
| Synthetic multi-limb · 573 | 473/610 | 473/610 | 473/610 | 473/610 |

The added confirmation emission came from the fabric scene. Late also changed the room13 trace while preserving the count. With Ensemble at native timing the four originals scored 62/112 on R20, 78/131 with Late and 64/114 with Motion. Both Late and Motion preserved the previously scored couch and synthetic default traces across all four camera delays.

## Additional tests of the audio detector alone

The [new runner](attack_controls.py) replays all 29 earlier fixed or blind recordings whose long-recording prefix occurs in neither the 68 training takes nor the 15 continuous controls. This leaves 15 recording prefixes. These sources have appeared in prior rounds. They are independent of those splits and are not newly collected rooms. We use the original full-length 96 kHz left microphone channel, cold detector, threshold 0.018 and original 16 ms guard. We check the source hashes and count at most one trigger per disjoint ±35 ms mark. The sparse marks leave many events unclassified. A crossing outside every mark is not necessarily an error.

The [Mean pairs](r21/mean.csv) and [Late pairs](r21/late.csv) include all unclassified marks, duplicates and crossings outside the windows. Motion needs camera input, so it was tested separately in the full system above.

| Field recordings | R20 | Mean | Late |
|---|---:|---:|---:|
| 64 frames · marked hits found / 1,443 | 1,415 | 1,417 | 1,417 |
| 64 frames · scratches triggered / 358 | 281 | 294 | 294 |
| 64 frames · emissions outside all marks | 864 | 1,000 | 931 |
| 32 frames · marked hits found / 1,443 | 1,392 | 1,399 | 1,398 |
| 32 frames · scratches triggered / 358 | 270 | 282 | 282 |
| 32 frames · emissions outside all marks | 884 | 1,072 | 984 |

**Real rolls.** Using the [four Oslo exercises and independent optical timing](ROUND-8.md#real-two-mallet-rolls), 64-frame matched / emitted changed from 3/4 to 11/15 with Mean and 10/12 with Late. At 32 frames the same totals were 6/7, 45/68 and 34/47. These gains carry substantial uncertainty from ringing, alignment and the ±35 ms window. Even the highest count misses three quarters of the 181 estimated contacts.

**Synthetic controls.** Both versions retained all 300 generated attacks at each block size. In the 60-strike trial with a 45% scaled copy 20–60 ms later, extra triggers at 64 frames changed from 34 to 41 with Mean and stayed at 34 with Late. At 32 frames they went from 37 to 46 and 37. The modulated noise control acquired one additional trigger at 32 frames with both proposals. These in-memory copies test rebound ambiguity. There is no speaker feedback measurement here.

## Why the scrape filters stayed out

The [indoor breakdown](r21/indoor.csv) assigns the 365 emissions to 234 matched targets, 11 other physical contacts, 83 annotated scrapes, three rebounds and 34 unclassified extras. Only seven annotated scrapes followed a trigger by less than 180 ms. A broad short-gap veto would also reject 159 of 172 matched dense couch onsets.

The [rejection counts](r21/vetoes.csv) are simulations on the saved crossings. Rejected events still consume the original guard. Models used the 68 training takes from 60 recording prefixes, grouped by prefix for five-fold validation. Thresholds targeted 0.5% and 2% training hit loss. The six confirmation recordings stayed out of fitting. Several exploratory variants used windows too long for live play.

The strict current-block classifier removed eight extras from the original nine rooms without losing a target. It then lost four targets in confirmation and 59 dense couch crossings. Training with 48 and 96 kHz inputs and overlapping strikes improved the dense result. Even the strict 5 ms version that kept every dense crossing removed only two annotated scrapes and one unknown while losing a real confirmation hit. Sustained sound from the preceding stroke was also a poor predictor. Two elevated tails cost 21 indoor hits for six rejected scrapes.

## Reproduce

The field and roll sources are credited with their licenses in [Round 8](ROUND-8.md). All media stays local. The research helper writes only to a new directory and reconstructs the abandoned detector variants from the R20 commit. The generated controls alone need no media.

```sh
mkdir -p build/r21
python3 eval/attack_controls.py build/r21/generated.csv --generated-only
for gate in mean late; do
  python3 eval/r21/candidates.py "$gate" "build/r21/$gate-dsp"
  python3 eval/attack_controls.py "build/r21/$gate.csv" --dsp "build/r21/$gate-dsp"
  cmp "eval/r21/$gate.csv" "build/r21/$gate.csv"
done
python3 eval/check_replay.py --tag r21 --parts couch all confirm synthetic private holdout
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
```

Both cold ledgers reproduced byte for byte. The retained engine matched all 40 private and rapid conditions against the frozen scores and trace digests. The retained binaries passed 152 Release Swift tests. All 47 Python tests passed, along with Release builds for Mac, iOS Simulator and unsigned iOS device. The holdout runner writes new results under `build/` so later experiments cannot replace the frozen Round 20 ledger.
