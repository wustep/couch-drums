# Round 2 measurements

**Keep audio-first triggering, zero look-ahead and the 32-frame Mac default.** At that setting the fixture yielded 461 timing matches out of 524 strikes, with 82.4% of matches in the right zone. The final native run measured 3.73 ms median and p95 with zero queue drops. The most important remaining failures are quiet snare motion, overlapping arms and unpredictable contacts that have not yet appeared in a delayed frame.

These are development measurements on an M5 Max, macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. The comparison uses [Round 1](ROUND-1.md) at `4fa164c`, the same camera crop, couch polygons, 524 labels and scoring rule. A 60 Hz overlay gives frame-level ground truth. It cannot establish the physical instant of contact to sub-millisecond precision.

## Fixture

Predictions see only the 320 × 150 luma reduction of the top-left 1534 × 718 camera crop and the 48 kHz mono soundtrack. Each prediction takes the nearest unused reference within ±35 ms. Exact timing ties prefer the same zone. Precision, recall and F1 count timing matches. Zone accuracy is conditional on a match. Zoned F1 requires the time and zone to agree. Velocity MAE is measured in MIDI units over all timing matches. Except where indicated, the input quantum is 64 frames.

| Condition | Zone accuracy R1 → R2 | Zoned F1 R1 → R2 | Recall R1 → R2 | Velocity MAE R1 → R2 |
| --- | ---: | ---: | ---: | ---: |
| Zero delay | 49.5% → **84.6%** | .404 → .766 | .813 → .878 | 29.8 → 21.2 |
| 32-frame input | 49.2% → **82.4%** | .384 → .741 | .737 → **.880** | 28.9 → 22.7 |
| 50 ms late, prediction off | 18.1% → 40.4% | .146 → .365 | .758 → .859 | 29.9 → 20.8 |
| 50 ms late, prediction on | 19.2% → **70.0%** | .158 → .633 | .756 → .865 | 29.8 → 20.8 |
| 20 ms look-ahead | 56.4% → **87.1%** | .450 → .780 | .788 → .872 | 29.9 → 21.1 |
| Camera alone | 47.1% → 60.7% | .253 → .411 | .834 → .733 | 34.8 → 26.6 |

| Round 2 condition | Predictions | Matches | Precision | F1 | Absolute error median / p95 | Complete pairs / triples |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Zero delay | 492 | 460 | .935 | .906 | 4.04 / 8.56 ms | 40 / 5 |
| 32-frame input | 502 | 461 | .918 | .899 | 4.67 / 8.00 ms | 44 / 6 |
| 50 ms late, prediction off | 473 | 450 | .951 | .903 | 4.06 / 8.56 ms | 7 / 0 |
| 50 ms late, prediction on | 478 | 453 | .948 | .904 | 4.02 / 8.56 ms | 25 / 0 |
| 20 ms look-ahead | 496 | 457 | .921 | .896 | 19.33 / 26.71 ms | 48 / 2 |
| Camera alone | 611 | 384 | .628 | .677 | 16.67 / 33.33 ms | 11 / 0 |

Twenty milliseconds of waiting bought 2.5 percentage points of zone accuracy over the immediate 64-frame path. The signed timing error changed from −0.46 to +19.07 ms. With 50 ms injected camera delay, enabling prediction recovered 29.6 points over the same Round 2 pipeline without prediction. The delay test models arrival time. No paired Continuity Camera was timed.

### Where the strikes went

The original 419 timestamps contain 330 singles, 73 pairs and 16 triples. Of the pairs, 46 include a foot and 27 have two stick notes. A complete group requires every reference member to be assigned to its own zone. Unmatched extra notes are counted separately. The Round 1 zero-delay matrix showed just 4 complete pairs and no complete triples. It also showed 20 rides assigned to snare and 16 right kicks assigned to left kick. Under lag, only 6 hits on each pedal landed correctly and 40 snares became hi-hats.

| Reference | Labels | Correct R1 → R2 | Correct at 50 ms lag R1 → R2 |
| --- | ---: | ---: | ---: |
| Left kick | 81 | 47 → 66 | 6 → 58 |
| Right kick | 142 | 70 → 125 | 6 → 101 |
| Snare | 106 | 15 → 57 | 6 → 57 |
| Rack tom | 28 | 15 → 23 | 11 → 15 |
| Floor tom | 24 | 12 → 14 | 3 → 8 |
| Hi-hat | 69 | 38 → 59 | 44 → 59 |
| Ride | 70 | 12 → 45 | 0 → 19 |
| Crash 1 | 1 | 0 → 0 | 0 → 0 |
| Crash 2 | 3 | 2 → 0 | 0 → 0 |

The Round 2 zero-delay confusion matrix follows. Rows are labels. Columns are predictions in the same order. The final column counts missed references.

```text
Reference      LK  RK  SN  RT  FT  HH  RD  C1  C2 miss
Left kick      66   1   2   0   0   3   0   0   0    9
Right kick      1 125   1   0   0   0   0   0   0   15
Snare           3   4  57   7   0  17   2   1   0   15
Rack tom        1   0   1  23   0   1   0   0   0    2
Floor tom       0   0   4   4  14   0   0   0   0    2
Hi-hat          0   0   4   0   0  59   0   0   0    6
Ride            2   0   1   0   0   5  45   2   0   15
Crash 1         0   0   1   0   0   0   0   0   0    0
Crash 2         0   0   1   0   2   0   0   0   0    0
Extra           1   1  30   0   0   0   0   0   0
```

The dominant residual error is snare. It accounts for 30 of 32 extra predictions, and 17 true snares went to hi-hat. Both crashes need more examples. Round 2 missed all four crash assignments, down from two correct. At 50 ms lag no triple was complete. These are priorities for guided takes with independent viewpoints.

### What changed

- **Transient timing.** A partial attack in one 32-frame block could raise the comparison floor enough to hide its next block. The detector now leaves one block out of the historical noise estimate and fires on the current first crossing. This adds no waiting. The 32-frame recall gap closed even with the 42 ms refractory interval unchanged.
- **Regional flow.** Luma changes above the exposure-corrected noise threshold weight a bounded estimate of signed vertical flow. The direction separates an approaching pedal from the other foot's rebound. Two time-smoothed estimates of lifting motion become more important as frames age. Recent activity keeps weak or occluded targets in contention.
- **Spill and chords.** Motion returning to the anchor tone is discounted. Compact fragments crossing a polygon boundary are grouped and the deepest edge wins. Two separated, localized tips can sound together. Wider fields use visual evidence plus a coarse brightness cue from first-difference RMS divided by signal RMS. The video queue prepares four possible routings. The render callback selects one, with up to three voices. The physical zone role stays independent of the kit or remapped playback sample.
- **Late fast rolls.** A strike that first appears 37 ms before contact cannot be seen through 50 ms of camera lag. When camera age is near one inter-onset interval, a bounded history of 24 observations can advance a repeated three-contact sequence by one stroke. It stores only actual visual observations. A rest, chord or setup change clears context. Pattern changes remain a risk.
- **Camera only.** An isolated tip must advance inside a polygon. In crowded scenes a foot must push down, while a hand candidate must show an impulse or slow after a local peak. Neighboring hand peaks compete. Fixture precision rose from **39.7% to 62.8%**, with 665 → 227 unmatched predictions. Recall fell by 10.1 points. Correct pedal assignments rose from 124 to 164 out of 223. Camera-only snare remained weak at 6 of 106.
- **Dynamics and bleed.** New zones use a hard peak of 0.68 and exponent 0.53 to leave headroom. Saved calibrations are retained. Simultaneous notes divide estimated impact power before per-zone mapping. An independent bound on the rendered signal's first difference can admit a quiet sharp strike during a bass-heavy return. Older guided bundles and unequal hardware sample rates fall back to the level gate. Individual forces within a chord are still estimates.

### Cost and architecture

| Release path | Median | p95 | Calls |
| --- | ---: | ---: | ---: |
| Camera frame including periodic anchoring | 0.0110 ms | 0.2836 ms | 3,748 |
| 64-frame detector | 0.083 µs | 0.125 µs | 46,850 |
| 32-frame detector | 0.042 µs | 0.042 µs | 93,700 |
| Apple Vision hand pose | 4.989 ms | 11.017 ms | 375 |

Vision found usable tips in 164 of 375 requests. Running it every tenth frame left fixture F1 and zone accuracy unchanged while the complete frame p95 rose to 5.87 ms. Regional flow remains the default. A custom model would need independent training and validation takes. No Core ML model was trained. Timings exclude FFmpeg decode, capture and display. Very short detector timings approach clock resolution and exclude mixing. The camera queue allocates Swift arrays. The C capture and render paths use fixed storage and lock-free queues.

## Synthetic controls

Each original 64-contact scene includes slow contacts, 75 ms rolls, 62.5 ms alternation, different camera angles and lighting, and synthesized speaker bleed. The camera, mic and monitor streams were byte-compared with the pre-change generator output. The default velocity calibration changed. The monitor metadata now identifies raw PCM so replay can compute its slope.

| Scene | Zero-delay zone R1 → R2 | 20 ms look-ahead R1 → R2 | 50 ms late R1 → R2 | Zero-delay zoned F1 R1 → R2 | Velocity MAE R1 → R2 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 90.0% → 98.4% | 100% → 100% | 73.3% → 85.9% | .871 → .977 | 34.8 → 12.2 |
| 1 | 85.2% → 100% | 100% → 100% | 72.1% → 82.5% | .825 → .992 | 34.7 → 12.0 |
| 2 | 96.4% → 100% | 100% → 100% | 75.0% → 81.0% | .900 → .992 | 33.6 → 11.3 |

| Scene | 32-frame recall R1 → R2 | 32-frame zone R1 → R2 | Camera precision R1 → R2 | Camera recall R1 → R2 | Camera velocity MAE R1 → R2 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | .875 → 1.000 | .893 → .984 | .537 → .900 | .672 → .984 | 36.3 → 27.4 |
| 1 | .891 → .969 | .842 → 1.000 | .500 → .806 | .656 → .906 | 33.0 → 28.7 |
| 2 | .891 → 1.000 | .947 → 1.000 | .506 → .826 | .672 → .891 | 32.8 → 28.9 |

At 64 frames, the three runs together produced 190 matches, one extra and two missed strikes. Turning the speaker reference off produced 192 matches and 78 extras. Round 1 with the reference had one extra and 15 misses. The fixture has no separate monitor stem. The simulation cannot establish rejection in an arbitrary room.

### Extra irregular chord test

A first pass that favored audio brightness on busy frames scored 85.1% on the fixture but only 46.8–52.5% on the three original scenes. Giving isolated contacts priority fixed that failure. Three additional `--challenge` scenes then exposed cases where two clear impacts were being collapsed into one. That led to the two-region decision and the check for motion spanning a whole polygon. These are now regression cases. They were used during development and are not independent field validation.

Each added scene has 48 irregularly spaced timestamps, 16 foot-plus-stick or hand pairs, and 32 singles. The Round 1 binary replayed the same saved challenge sessions, including their Round 2 calibration. It understands the level reference. Round 2 also uses the slope. This comparison isolates the pipeline on identical media.

| Scene | Zero-delay zoned F1 R1 → R2 | 20 ms zoned F1 R1 → R2 | 50 ms late zone R1 → R2 | 50 ms late zoned F1 R1 → R2 | Camera precision R1 → R2 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | .959 → 1.000 | .942 → .992 | .583 → .625 | .487 → .560 | .541 → .821 |
| 1 | .942 → 1.000 | .885 → .898 | .627 → .661 | .557 → .583 | .543 → .765 |
| 2 | .942 → 1.000 | .908 → .968 | .600 → .627 | .517 → .578 | .532 → .786 |

All 48 new pairs were complete at zero delay with both buffer sizes. The late, irregular sequences are much harder than steady rolls. The scene 1 look-ahead result also illustrates why both metrics matter. Conditional accuracy slipped from 93.1% to 91.9% while more correct hits were recovered. The camera and soundtrack in the inspiration clip come from a produced performance. A mattress, wooden desk and practice pad can have very different acoustic signatures from the instruments assigned to them. Test on more real rooms before drawing broader conclusions.

## Native latency

The built-in microphone and speakers ran at 48 kHz, with direct AUHAL reporting 32 frames for both devices. The CLI plays five return probes, then twelve quiet click-triggered responses. The response interval runs from the first detected mic sample to the scheduled output buffer hosting the drum voice. Physical impact-to-audible-speaker time would require an external measurement. The speaker return is a separate calibration measurement.

| 32-frame run | Response median | Response p95 | Responses | Queue drops |
| --- | ---: | ---: | ---: | ---: |
| Published Round 1 repeat | 3.45 ms | 3.52 ms | 12/12 | 0 |
| Round 2 during development | 3.750 ms | 3.751 ms | 12/12 | 0 |
| Round 1 control A | 3.464 ms | 3.464 ms | 12/12 | 0 |
| Round 2 repeat B | 3.296 ms | 3.421 ms | 12/12 | 0 |
| Round 1 control B | 3.561 ms | 3.582 ms | 12/12 | 0 |
| Round 2 repeat C | 3.937 ms | 3.938 ms | 12/12 | 0 |
| **Round 2 final build** | **3.729 ms** | **3.729 ms** | **12/12** | **0** |

The final median was 0.28 ms above the published Round 1 repeat. Every measured Round 2 run stayed under 4 ms at p95. Run-to-run variation and the small sample count preclude a claim of identical latency. The final acoustic return peak measured 47.396 ms median and 47.604 ms p95. Two development runs had isolated late peaks above 170 ms in their five-probe calibration windows. The peak finder can pick up other room sounds. Recalibrate in a quiet room and check repeated readings.

## Verification and reproduction

- `swift test` and `swift test -c release` each passed 30 tests, up from 20. The tests cover guard-block onset detection, bleed, three simultaneous render routes, prediction resets, tip spill, silent kicks, mixed triggers, irregular chords without reference labels, and guided slope replay.
- Both Release schemes built using `xcodebuild`. The copied Mac app is arm64 and passed strict deep ad-hoc signature verification. The iPhone Simulator bundle targets iphonesimulator27.2. This host still reports a CoreSimulator service mismatch and a CoreDevice plug-in error. The simulator was not launched and physical iPhone timing remains unmeasured.
- The two offscreen screenshots use the real shared SwiftUI pad layout at 2×, including the 393 × 759 point iPhone portrait content area. The renderer seeds a labeled hit excerpt, with the measured Mac latency supplied separately. It does not read the user's library. Both images, the minimum Mac window and the live overlays on a local camera crop were visually inspected. No screenshot or video is tracked.

```sh
swift test
./scripts/build.sh
./scripts/evaluate.sh
.build/release/couch-drums-eval latency 32
./scripts/render.sh 3.728542
```

See [Evaluation](../README.md#evaluation) for individual comparisons. Run `synthetic --challenge --compare --matrix` for the extra matrices. The local outputs are `build/Release/CouchDrums.app`, `build/Release/CouchDrumsIOS.app`, `build/screenshots/r2-mac.png` and `build/screenshots/r2-ios.png`.
