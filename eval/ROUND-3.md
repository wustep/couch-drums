# Round 3 · Vision-only attribution and audio timing

**The learned model helped at 30 and 50 ms of camera lag. It lost to flow at 80 ms and produced too many extra notes on the held-out section at zero lag.** It met the [selection rule](ROUND-3-PROTOCOL.md) frozen in `9e6daf7`, so the apps and CLI use it by default. The effect needs replication on other performances.

**The built-in Mac audio route accounts for most of the estimated round trip.** Across three verified 32-frame runs, the median from mic threshold to scheduled output was 2.94–3.60 ms. The estimated round trip was **49.08–49.74 ms**. Measured speaker-to-mic peaks were about 47.4–47.6 ms. The DSP number alone cannot establish a physical latency advantage over a browser.

## What changed and what was held out

- Re-extracting the 62.467 s, 60 Hz local clip produced the identical 524 labels at 419 times. The dev set contains the first 314 strikes in 235 groups. The test set contains the last 210 in 184 groups. The boundary is 38.766667 s, between groups. The full score includes training data. Previous rounds had already used this entire performance and its couch polygons. This is a chronological check on Round 3 changes, with no independent player or room.
- The camera input remains the top-left 1534 × 718 crop reduced to 320 × 150 luma. The rendered soundtrack supplies only onset timing and velocity. The camera queue publishes one chord of up to three zones. Audio has no instrument choices, brightness bands, mic cadence predictor or per-pad amplitude veto. An accepted note below its soft floor has velocity 1. Detector slope still helps distinguish an onset from bleed. A waveform substitution test changes spectrum and gain at fixed crossings and checks identical zone lists.
- **R2 visual** (`regional`) replays the Round 2 pre-audio camera proposal at `f04223e` with the shared detector. This ablation provides the vision-only comparison that the [original Round 2 report](ROUND-2.md) lacked. Its published 84.6% full-clip zone accuracy used timbre. We excluded that route throughout Round 3.
- **R3 flow** keeps the compact tip detector and adds independent hand and pedal evidence. A bounded search for repeated tip sequences works on camera timestamps alone. **R3 temporal** keeps the same compact path. On crowded frames a shared network scores each pad from quadrant motion, signed vertical flow, local energy history, a foot flag and the requested forecast horizon. A second output estimates camera-only strike peaks, trained with off-beat negatives. Network inputs omit absolute time, zone ID, pad coordinates and audio.
- The training command decodes only dev video, with audio disabled. It exports 2,325 frame differences and binary targets. [NumPy training](train.py) samples seven times over the preceding 200 ms, varies lag and frame phase, and fits 20 tanh hidden units with two sigmoid outputs, 2,202 parameters in all. Repeating the export and training reproduced the Swift weights byte for byte. Inference uses Swift on the video queue. Per-frame median/p95 was 0.023/0.294 ms on the full 64-frame run, including periodic feature anchoring. This cost did not justify adding a separate Core ML runtime.
- Evaluation waits only for frames available by the onset, with zero look-ahead. Injected lag changes availability. Disabling prediction sets the forecast horizon to zero and disables projection and repetition while retaining observed motion history. Test runs carry forward causal pre-roll, with predictions and references partitioned before matching. No threshold, polygon or weight changed after the held-out run.

## Fixture at zero injected lag

Precision, recall and F1 count nearest unused timing matches within ±35 ms, with same-zone preference for simultaneous ties. Zone accuracy is conditional on timing matches. Zoned F1 is twice the correct time-and-zone count divided by predictions plus references. A complete chord requires every member of a simultaneous reference group to match its zone. Extra notes still hurt precision and zoned F1. Velocity MAE uses MIDI units over timing matches. The overlay limits timing ground truth to video-frame precision.

| Fixture · frames · method | P | R | F1 | Zone | Zoned F1 | Chords | Vel. MAE |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Full · 64 · R2 visual | 0.995 | 0.760 | 0.861 | 0.658 | 0.567 | 0/89 | 19.9 |
| Full · 64 · R3 flow | 0.860 | 0.819 | 0.839 | 0.620 | 0.520 | 5/89 | 21.0 |
| Full · 64 · R3 temporal | 0.836 | 0.926 | 0.879 | 0.845 | 0.743 | 65/89 | 22.9 |
| Full · 32 · R2 visual | 0.988 | 0.754 | 0.855 | 0.651 | 0.556 | 0/89 | 20.2 |
| Full · 32 · R3 temporal | 0.837 | 0.922 | 0.877 | 0.843 | 0.739 | 65/89 | 24.9 |
| Held-out · 64 · R2 visual | 0.988 | 0.810 | 0.890 | 0.765 | 0.681 | 0/24 | 19.5 |
| Held-out · 64 · R3 flow | 0.878 | 0.824 | 0.850 | 0.682 | 0.580 | 3/24 | 20.6 |
| Held-out · 64 · R3 temporal | 0.684 | 0.867 | 0.765 | 0.731 | 0.559 | 9/24 | 24.3 |
| Held-out · 32 · R2 visual | 0.983 | 0.814 | 0.891 | 0.749 | 0.667 | 0/24 | 21.2 |
| Held-out · 32 · R3 temporal | 0.692 | 0.876 | 0.773 | 0.723 | 0.559 | 9/24 | 27.2 |

At 64 frames the full result was 410 correct zones in 485 matches, with 54 complete pairs and 11 complete triples. Dev zoned F1 was .882. Held-out zoned F1 was .559. The test section contains fewer chords per group, 24/184 versus 65/235 in dev. The learned model gained only three correct held-out notes over R2 visual, 133 versus 130, while increasing predictions from 172 to 266. There were 84 unmatched predictions, including **41 extra snares** and 31 extra kicks. All nine completed test chords were pairs. Held-out absolute timing error was 4.65 ms median and 8.67 ms p95.

| Correct zone at 64 frames | Full R2 visual → R3 | Held-out R2 visual → R3 |
| --- | ---: | ---: |
| Snare | 13 → 65 of 106 | 1 → 14 of 40 |
| Crash 1 | 0 → 0 of 1 | 0 → 0 of 1 |
| Crash 2 | 2 → 3 of 3 | No labels |

Nine held-out snares went to hi-hat and ten had no match. The sole test crash went to ride. Four crash references across the clip cannot establish generalization. Extra chord members divide the same mic peak among more voices, which can depress velocity estimates. Held-out MAE rose from 19.5 to 24.3 at 64 frames. The rendered samples cannot validate a cushion’s physical velocity response.

## Camera delay and model decision

Each entry below gives **zoned F1 with prediction off → on**. Synthetic scores average all six scenes equally. The three irregular chord scenes count as much as the three regular scenes. The input quantum is 64 frames.

| Set | ms | R2 visual | R3 flow | R3 temporal |
| --- | ---: | ---: | ---: | ---: |
| Held-out | 0 | 0.681 → 0.681 | 0.580 → 0.580 | 0.559 → 0.559 |
| Held-out | 30 | 0.324 → 0.334 | 0.346 → 0.382 | 0.556 → 0.541 |
| Held-out | 50 | 0.214 → 0.422 | 0.213 → 0.482 | 0.511 → 0.558 |
| Held-out | 80 | 0.137 → 0.512 | 0.144 → 0.538 | 0.274 → 0.453 |
| Synthetic | 0 | 0.993 → 0.993 | 0.993 → 0.993 | 0.993 → 0.993 |
| Synthetic | 30 | 0.562 → 0.576 | 0.562 → 0.728 | 0.574 → 0.726 |
| Synthetic | 50 | 0.646 → 0.654 | 0.643 → 0.728 | 0.650 → 0.716 |
| Synthetic | 80 | 0.391 → 0.341 | 0.386 → 0.406 | 0.362 → 0.422 |

With prediction enabled, the mean over 30, 50 and 80 ms was **.5175 temporal versus .4675 flow** on the holdout and **.6212 versus .6206** on synthetic scenes. The frozen rule required at least +.02 on the holdout and at worst −.01 on synthetic scenes. The gain is concentrated at 30 and 50 ms. Prediction itself made the temporal result slightly worse at 30 ms. The synthetic difference between models is negligible.

A post-hoc sensitivity check resampled 12 contiguous two-second blocks, including the shorter last block, with replacement 10,000 times using seed 3. Each draw paired the same blocks across models and delays, kept original matches and recomputed zoned F1 from counts. The central 95% interval for the held-out difference was **−.058 to +.173**. This short sequence does not establish reliable superiority. A fresh player, room and camera placement are the next useful test. The [block counts](results/blocks.csv) and [calculation](summarize.py) are available for review.

### Selected model across delays

At 0 ms prediction on and off are identical. Chord counts are summed across scenes. All other synthetic columns are scene means.

| Set · lag · prediction | P | R | F1 | Zone | Zoned F1 | Chords | Vel. MAE |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Held-out · 0 · on | 0.684 | 0.867 | 0.765 | 0.731 | 0.559 | 9/24 | 24.3 |
| Held-out · 30 · off | 0.771 | 0.881 | 0.822 | 0.676 | 0.556 | 10/24 | 22.6 |
| Held-out · 30 · on | 0.759 | 0.871 | 0.812 | 0.667 | 0.541 | 9/24 | 21.8 |
| Held-out · 50 · off | 0.771 | 0.867 | 0.816 | 0.626 | 0.511 | 9/24 | 22.9 |
| Held-out · 50 · on | 0.718 | 0.862 | 0.784 | 0.713 | 0.558 | 9/24 | 22.3 |
| Held-out · 80 · off | 0.744 | 0.857 | 0.796 | 0.344 | 0.274 | 6/24 | 21.6 |
| Held-out · 80 · on | 0.754 | 0.848 | 0.798 | 0.567 | 0.453 | 6/24 | 21.9 |
| Synthetic · 0 · on | 0.997 | 0.995 | 0.996 | 0.997 | 0.993 | 48/48 | 15.9 |
| Synthetic · 30 · off | 0.992 | 0.940 | 0.965 | 0.598 | 0.574 | 24/48 | 16.2 |
| Synthetic · 30 · on | 0.992 | 0.940 | 0.965 | 0.751 | 0.726 | 24/48 | 16.1 |
| Synthetic · 50 · off | 0.975 | 0.930 | 0.951 | 0.683 | 0.650 | 23/48 | 16.2 |
| Synthetic · 50 · on | 0.977 | 0.930 | 0.952 | 0.748 | 0.716 | 23/48 | 16.2 |
| Synthetic · 80 · off | 0.909 | 0.883 | 0.895 | 0.406 | 0.362 | 1/48 | 16.5 |
| Synthetic · 80 · on | 0.913 | 0.883 | 0.897 | 0.466 | 0.422 | 1/48 | 16.5 |

### Synthetic scenes at zero lag

| Scene | P | R | F1 | Zone | Zoned F1 | Chords | Vel. MAE |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| synthetic-0 | 0.985 | 1.000 | 0.992 | 0.984 | 0.977 | — | 12.2 |
| synthetic-1 | 1.000 | 0.984 | 0.992 | 1.000 | 0.992 | — | 12.0 |
| synthetic-2 | 1.000 | 0.984 | 0.992 | 1.000 | 0.992 | — | 11.3 |
| chords-0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 16/16 | 21.2 |
| chords-1 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 16/16 | 19.2 |
| chords-2 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 16/16 | 19.3 |
| All six · mean | 0.997 | 0.995 | 0.996 | 0.997 | 0.993 | 48/48 | 15.9 |

The regular scenes include rolls and 62.5 ms alternation. The irregular scenes have 16 pairs each. At 50 ms lag, temporal zoned F1 averaged .838 on regular scenes and .594 on irregular scenes, with 23/48 complete pairs. At 80 ms only one pair survived. The fastest simulated contacts first appear 37 ms before impact, so a delayed view may contain no evidence of the approaching note. The scenes were available during development and are regression tests.

## Camera only

The camera-only evaluation emits notes at frame arrival without running the mic detector. The temporal branch looks for a local contact peak in crowded hand motion and keeps the independent pedal and compact-tip paths.

| Camera only | P | R | F1 | Zone | Zoned F1 | Chords | Vel. MAE |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Full · R2 visual | 0.628 | 0.733 | 0.677 | 0.607 | 0.411 | 11/89 | 26.6 |
| Full · R3 temporal | 0.714 | 0.748 | 0.731 | 0.888 | 0.649 | 35/89 | 25.9 |
| Held-out · R2 visual | 0.720 | 0.733 | 0.726 | 0.734 | 0.533 | 7/24 | 27.1 |
| Held-out · R3 temporal | 0.692 | 0.686 | 0.689 | 0.868 | 0.598 | 3/24 | 26.3 |

Full recall rose from 73.3% to 74.8% and precision rose from 62.8% to 71.4%. Held-out recall fell from 73.3% to 68.6%. The model assigned more of the surviving hits correctly but missed every held-out snare in this mode. **Camera-only recall remains unresolved.**

Across all six synthetic scenes at zero lag, camera-only mode matched 341 of 384 strikes in 405 predictions, versus 340 matches in 416 predictions for R2 visual. Pooled precision improved from 81.7% to 84.2% and recall from 88.5% to 88.8%. To reproduce, run `synthetic --camera` with each of `--model regional` and `--model temporal`, then repeat both with `--challenge` added.

## Native latency

Measurements used built-in input and speakers on an M5 Max with macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. AUHAL reported 48 kHz on both devices. The benchmark queries the devices actually bound to the audio units off the audio thread. [Apple’s I/O timestamp definitions](https://developer.apple.com/documentation/coreaudio/audiodeviceioproc) and the SDK’s `AudioHardwareBase.h` distinguish device/stream delay from the position at which it is safe to perform I/O.

| Route | Device frames | Stream frames | Hardware ms | Safety frames | Safety ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mic input | 26 | 1,439 | 30.521 | 48 | 1.000 |
| Speaker output | 60 | 690 | 15.625 | 48 | 1.000 |
| Both | 86 | 2,129 | 46.146 | 96 | 2.000 |

Device plus stream plus safety totals 48.146 ms. The two 1 ms safety margins are already inside the callback timestamp span. At 32 frames, the output scheduling lead of about 1.676 ms closely follows 1 ms of safety plus a 0.667 ms buffer. At 64 frames it was 2.340 ms. The estimated round trip therefore adds only the 46.146 ms of hardware to the observed DSP interval. An external sensor would be needed to measure physical impact to audible response directly.

### Verifying the click

The old fixed .002 probe threshold accepted ambient input in the first buffer. One diagnostic run found only 4/12 thresholds within 10 ms of the return peak, with a median crossing just 0.205 ms after probe output. Even at 30% of measured peak one attempt verified only 11/12. Those runs are excluded from the verified table. Historical scheduling measurements lack this check.

The CLI now uses five return probes and a threshold of half the median captured peak with a .002 minimum. It checks all twelve response times against the median return peak, reports all responses and exits unsuccessfully if any response is missing or more than 10 ms away. The live test uses a calibration click and a separate response click. There is no forced response time. Calibration changes benchmark sensitivity only. No voice-processing effect or extra audio buffer was introduced.

| Run | Frames | DSP median / p95 ms | Buffer start to start, median ms | Enqueue to voice, median ms | Estimated round trip median / p95 ms | Acoustic peak, median ms | Verified | Drops |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| R1 published | 32 | 3.45 / 3.52 | — | — | — | — | unchecked | 0 |
| R2 published | 32 | 3.73 / 3.73 | — | — | — | 47.40 | unchecked | 0 |
| R3 A | 32 | 2.939 / 2.939 | 3.377 | .019 | 49.085 / 49.085 | 47.394 | 12/12 | 0 |
| R3 B | 32 | 3.398 / 3.544 | 3.543 | .189 | 49.543 / 49.689 | 47.598 | 12/12 | 0 |
| R3 C | 32 | 3.597 / 3.619 | 3.639 | .284 | 49.743 / 49.764 | 47.586 | 12/12 | 0 |
| R3 D | 64 | 5.584 / 5.625 | 5.690 | .997 | 51.730 / 51.771 | 47.397 | 12/12 | 0 |

**Why did the R2 median move?** Between A and C the buffer-to-buffer interval changed by .262 ms, while the measured wait from detector enqueue to scheduling changed by .265 ms. The threshold sample also moves within its input buffer. DSP starts at that sample, so A’s late crossing shortens its reported interval. Independent callback phase and crossing position can explain a shift of the size observed between R1 and R2. We cannot reconstruct those old callback phases or attribute the change to a particular code revision. Retain 32 frames. The counters measure application queue overflow. They cannot detect every device underrun. Percentiles follow the existing nearest rounded index on a small sample. [Raw verified logs](results/latency.txt) include sample offsets.

## Guided recording and ENST

A generated 18.4 s take supplied 1,104 grayscale frames with 12 ms arrival delay and 27,600 mic blocks of 32 samples at 48 kHz. The 24 impulses varied by up to 34 ms around the prompts. The check used the live route mapping, C input and output callbacks, PCM and speaker reference rings, `SessionRecorder`, the independent 4 ms peak-rise labeller and the normal `session` CLI. All eight snares, eight hi-hats and eight right kicks were labelled and matched once each, in order, in both the recorded output and replay. Median absolute errors against the weak labels were 4.17 ms scheduled and 1.00 ms replayed. The simulated output offset is 3.5 ms. This tests the software path with generated inputs. It provides no independent timing or accuracy measurement on a player. A separate test confirms that silent cues stay unlabelled.

No local ENST-Drums copy was available. The generated loader fixture used whitespace, CRLF, numbered cymbals, simultaneous events, missing paths and malformed rows. The FFmpeg smoke test decoded a local WAV and a frame from a separate AVI. Two clicks matched two of three annotations because two annotations shared a timestamp. There is no ENST performance claim. See [local paths and distribution-specific licenses](../README.md#optional-enst-drums-adapter-and-rights).

## Verification and reproduction

- Both `swift test` and `swift test -c release` passed 39 tests, including the hardware property read. Release Xcode builds succeeded for the ad-hoc signed arm64 Mac bundle and iOS Simulator 27.2. The Mac signature was verified. Xcode still reported a CoreDevice/CoreSimulator service mismatch. No simulator launch or physical iPhone test was performed.
- Inspected both offscreen shared SwiftUI renders at `build/screenshots/r3-mac.png` and `build/screenshots/r3-ios.png`. The Mac badge uses run C. The 393 × 759 point portrait layout has no fabricated phone latency. The screenshots and media stay local.
- Repeating the sweeps reproduced all non-cost columns in 360 rows and all 108 block counts. The raw CSV files cover the [64-frame fixture](results/fixture.csv), [32-frame fixture](results/fixture-32.csv), [camera-only fixture](results/camera.csv), [regular synthetic scenes](results/synthetic.csv) and [irregular pairs](results/irregular.csv). Processing costs measure the whole causal run, including pre-roll.

```sh
swift test
swift test -c release
swift build -c release
bin=.build/release/couch-drums-eval
./scripts/sweep.sh fixtures/couch-drums.mp4 build/r3/results
python3 eval/summarize.py build/r3/results
"$bin" fixture fixtures/couch-drums.mp4 --split heldout --matrix
"$bin" guided-check build/r3/new-take.drumsession
"$bin" session build/r3/new-take.drumsession --compare --matrix
./scripts/check-enst.sh
"$bin" latency 32
"$bin" latency 64
./scripts/build.sh
./scripts/render.sh 3.597
```
