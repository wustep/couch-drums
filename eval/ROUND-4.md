# Round 4 · What works at playing speed

**The release checks recovered the Round 2 visual baseline at zero lag. The 90% zone and .95 hit-F1 targets remain open.** At 64 frames on the last 210 strikes, zone accuracy rose from 73.1% in Round 3 to 76.5%, hit F1 from .765 to .890 and zoned F1 from .559 to .681. This comes at a real cost. The conservative policy completed **zero of 24 chords** and found the right zone for only **one of 40 snares**. This build still needs work before performance use.

On the built-in MacBook Pro route the fastest tested configuration remains separate AUHAL devices at 32 frames. Median callback scheduling was 3.14–3.63 ms and **estimated mic-to-output round trip was 49.29–49.78 ms**. Device and stream latency dominated.

## Validation and release decision

[Commit `ac991f6`](ROUND-4-PROTOCOL.md) froze the candidate, its weights, the noncausal experiment and the release vetoes before Round 4 final scoring. The setup geometry, onset defaults, scoring and 38.766667 s cut stayed fixed. The last 210 strikes have prior published results, and the template originated on this video. Treat this as a regression test of one player. It cannot certify generalization.

The Swift export stops the decoder at the cut, skips audio and yields 2,325 frames of motion differences for 314 strikes. The five contiguous validation blocks each contain 47 contact groups. Every chord, lag and timing jitter variant for a contact stays in one fold. Training excludes one second on each side of the validation interval. Quantiles and scaling are fitted inside each training fold. The visual tracker carries causal, unlabeled history forward. The purge exceeds the explicit history window but cannot erase every trace of the slowly adapting background.

[Training](validate.py) compares 24 logistic configurations and 12 ensembles. Shared features cover local energy and direction, lift and approach, spatial cells, relative movement and a foot indicator. Each lag has its own fit. No sample brightness, spectrum, level, audio history, clip time, pad ID or reference labels enter live routing. The camera picks a complete chord before the mic supplies an onset and velocity. Tests change signal spectrum, level and replay annotations while preserving onset times.

| Dev cross-validation | Zone | Hit F1 | Zoned F1 | Penalized objective |
| --- | ---: | ---: | ---: | ---: |
| Best L2 logistic | .732 | .856 | .623 | .681 |
| Best boosted, 96 depth-three trees | .814 | .898 | .733 | .765 |

These development scores condition on known group times with three frame phases. They assess the learned chord scorer alone. They omit detector misses and the live compact-tip override. The tree winner used regularization 3 and a .40 extra-contact threshold. Its five zoned F1 values were .759, .765, .879, .756 and **.509**. The last fold already showed sensitivity to changes in playing pattern. Retraining reproduced the Swift weights byte for byte. See the [full CV log](r4/cv.txt).

The [fixed release check](gate.py) requires zone accuracy and zoned F1 at least as good as the R2 regional control at **both** quanta. A candidate must also clear the eligible previous default’s zoned F1. All four challenger heads failed. The app and CLI share one automatic dispatcher. The nearest tested horizon after subtracting look-ahead selects conservative regional scoring with compact-tip repetition below 15 ms and at or above 65 ms, and the existing temporal model in between. Disabling prediction selects a zero horizon. These are predeclared fallback decisions made at final scoring. No fitting or threshold revision followed the test. This policy needs a fresh blind evaluation.

| Held-out, 64 frames | 0 ms | 30 ms | 50 ms | 80 ms |
| --- | ---: | ---: | ---: | ---: |
| R2 regional | .765 / .681 | .374 / .334 | .476 / .422 | .574 / .512 |
| R3 temporal | .731 / .559 | .667 / .541 | .713 / .558 | .567 / .453 |
| Boosted challenger | .717 / .573 | .676 / .518 | .642 / .487 | .654 / .511 |
| R4 automatic | **.765 / .681** | **.667 / .541** | **.713 / .558** | **.580 / .517** |

Entries are zone accuracy / zoned F1. At 80 ms the boosted model gained conditional accuracy while overproducing notes, with 248 predictions and 179 matches. A separate diagnostic flow variant reached .618 / .538 at that delay. It was outside the frozen candidate and rollback rule, so there was no post-hoc switch to that row. At 30 and 50 ms the temporal policy gains correctly routed notes over R2 at the expense of timing F1. At zero the full-clip zone score fell from .845 in R3 to .658. The best full-clip boosted result (.856 / .776 at zero) includes its own training data.

## End-to-end replay with zero look-ahead

Hits match the nearest unused reference within ±35 ms. Simultaneous ties prefer the same zone. Precision, recall and hit F1 count matched notes regardless of zone. Zone accuracy is correct zones divided by matches. Zoned F1 is twice the correct count divided by predicted plus reference counts. Chords count complete groups. Velocity MAE uses matched notes in MIDI units. Rendered drum amplitudes cannot validate real cushion dynamics.

| Set | Lag ms | Precision | Recall | Hit F1 | Zone | Zoned F1 | Vel MAE | Chords |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Full · 64 | 0 | 0.995 | 0.760 | 0.861 | 0.658 | 0.567 | 19.867 | 0/89 |
| Full · 64 | 30 | 0.877 | 0.929 | 0.903 | 0.805 | 0.727 | 21.875 | 67/89 |
| Full · 64 | 50 | 0.861 | 0.926 | 0.892 | 0.825 | 0.736 | 21.932 | 66/89 |
| Full · 64 | 80 | 1.000 | 0.758 | 0.862 | 0.506 | 0.436 | 19.723 | 0/89 |
| Held-out · 64 | 0 | 0.988 | 0.810 | 0.890 | 0.765 | 0.681 | 19.471 | 0/24 |
| Held-out · 64 | 30 | 0.759 | 0.871 | 0.812 | 0.667 | 0.541 | 21.820 | 9/24 |
| Held-out · 64 | 50 | 0.718 | 0.862 | 0.784 | 0.713 | 0.558 | 22.348 | 9/24 |
| Held-out · 64 | 80 | 1.000 | 0.805 | 0.892 | 0.580 | 0.517 | 18.935 | 0/24 |
| Held-out · 32 | 0 | 0.983 | 0.814 | 0.891 | 0.749 | 0.667 | 21.181 | 0/24 |
| Held-out · 32 | 30 | 0.756 | 0.871 | 0.810 | 0.678 | 0.549 | 24.962 | 8/24 |
| Held-out · 32 | 50 | 0.718 | 0.871 | 0.787 | 0.716 | 0.563 | 25.508 | 9/24 |
| Held-out · 32 | 80 | 0.994 | 0.810 | 0.892 | 0.588 | 0.525 | 20.635 | 0/24 |

At zero lag the 64-frame control makes 172 predictions on the holdout, of which 170 match and 130 choose the right zone. R3 made 266 predictions with 182 matches and 133 correct zones, including 14/40 snares and 9/24 complete chords. A better aggregate score here means far fewer extras, with three fewer correct hits. The only held-out crash was missed. The larger 524-strike set has only four crashes. At the actual Mac default of 32 frames, R3 scored .723 zone, .773 F1 and .559 zoned F1 at zero. R4 recovers .749, .891 and .667. Full fixture 32-frame recall is still only .754 at zero.

The zero-lag 64-frame replay took 0.023 ms median and 0.294 ms p95 per video frame, with 0.000125 ms reported p95 per detector buffer. The latter is near timer resolution. These costs exclude decode, capture, hardware and callback scheduling. See [64 frames](r4/fixture.csv), [32 frames](r4/fixture-32.csv) and [camera only](r4/camera.csv).

### Prediction and harder scenes

Each synthetic row averages three scenes equally. Irregular scenes each include 16 simultaneous groups. Counts are summed. All six use known generated contacts, impacts and speaker bleed.

| Scene family | Lag ms | Precision | Recall | Hit F1 | Zone | Zoned F1 | Vel MAE | Chords |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Regular | 0 | 0.995 | 0.990 | 0.992 | 0.995 | 0.987 | 11.835 | — |
| Regular | 30 | 0.990 | 0.990 | 0.990 | 0.795 | 0.786 | 11.773 | — |
| Regular | 50 | 1.000 | 0.990 | 0.995 | 0.842 | 0.838 | 11.762 | — |
| Regular | 80 | 0.974 | 0.990 | 0.982 | 0.511 | 0.501 | 12.116 | — |
| Irregular | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 19.896 | 48/48 |
| Irregular | 30 | 0.994 | 0.891 | 0.939 | 0.708 | 0.665 | 20.508 | 24/48 |
| Irregular | 50 | 0.954 | 0.870 | 0.910 | 0.653 | 0.594 | 20.580 | 23/48 |
| Irregular | 80 | 0.857 | 0.776 | 0.814 | 0.376 | 0.306 | 20.857 | 1/48 |

| Lag | Held-out zone off → on | Held-out zoned F1 off → on | Six-scene zone off → on | Six-scene zoned F1 off → on |
| ---: | ---: | ---: | ---: | ---: |
| 0 | .765 → .765 | .681 → .681 | .997 → .997 | .993 → .993 |
| 30 | .363 → .667 | .324 → .541 | .584 → .751 | .562 → .726 |
| 50 | .241 → .713 | .214 → .558 | .677 → .748 | .646 → .716 |
| 80 | .154 → .580 | .137 → .517 | .432 → .443 | .391 → .404 |

Turning off prediction keeps the same delayed frames but removes projection and routes with the zero-horizon policy. This is a system ablation. It changes both the forecast and the eligible scorer. At 80 ms the camera is nearly five frames behind. Irregular chords collapse to 1/48 complete. The conditional gains on [regular rolls](r4/synthetic.csv) do not carry over to [irregular contacts](r4/irregular.csv).

A paired bootstrap resampled [12 two-second blocks](r4/blocks.csv) including the partial tail, with the same indices across models and lags, 10,000 times with seed 4. Mean lagged zoned F1 rose by .021 versus R3. The central 95% interval was **−.034 to +.072**. Against regional the interval was +.060 to +.185. The sample is small and the test was used for release vetoes. The difference versus R3 is inconclusive. [Recompute the tables and checks](round4_summary.py).

Camera-only at zero on the held-out section scored .720 precision, .733 recall, .726 F1, .734 zone and .533 zoned F1, with 7/24 chords and 27.1 velocity MAE. Full-clip camera-only recall fell from .748 to .733. At 80 ms camera-only held-out F1 fell to .391. Late contacts are counted at arrival, so a visible strike can land outside the timing tolerance.

## Noncausal ceiling experiment

[Offline inference](offline.py) uses per-zone ranks computed over the entire video, plus motion windows extending ten frames into the future and past. Only dev trains the trees. An audio-free export generates one chord per frame **before** scoring. The timing oracle supplies one timestamp per reference group, with no zone or member count. It never reaches the live pipeline.

| Timing source | Set | Precision | Recall | Hit F1 | Zone | Zoned F1 | Chords |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Detected | Full | .953 | .960 | .956 | .948 | .907 | 84/89 |
| Detected | Held-out | .889 | .914 | .901 | .885 | .798 | 19/24 |
| Perfect group times | Full | .924 | .990 | .956 | .927 | .886 | 83/89 |
| Perfect group times | Held-out | .861 | .976 | .915 | .854 | .781 | 18/24 |

The ideal times expose more difficult contacts and select a different video phase. They improve recall while lowering conditional zone accuracy. On held-out data the detector has an onset within 35 ms of 197/210 notes. Even perfect filtering and clairvoyant chord membership would cap hit F1 for **these onset times** at .968. [Raw results](r4/ceiling.txt).

**There is no demonstrated hard 60 fps ceiling below 90% or .95.** This noncausal model uses the recording’s full distribution and local future motion. Its best held-out zone score of 88.5% is an empirical result, not a mathematical limit. Improved contacts and pre-impact evidence from independent guided recordings are more promising than more tuning on this passage.

## Real paper taps

Chiara ASMR, [ASMR 1H of TAPPING NO TALKING](https://commons.wikimedia.org/wiki/File%3AASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm), listed on Wikimedia Commons under [CC BY 3.0 Unported](https://creativecommons.org/licenses/by/3.0/). Commons flags independent review of the external license as pending. [Direct 480p download](https://upload.wikimedia.org/wikipedia/commons/transcoded/c/ce/ASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm/ASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm.480p.vp9.webm) requires no login. We kept only the first 16 MiB locally under ignored `build/eval-media/`, SHA-256 `8eb4e998f28c18a8260c60b6915bc645da8e7c1c592ecd258f6feb491e185e66`. No recording is redistributed.

The excerpt at 70–110 s contains fingernail taps on paper. FFmpeg produced 1,000 frames at 25 fps, 320 × 180 luma, plus 48 kHz mono. One broad lower-frame polygon covers the surface. [Offline labeling](paper_taps.py) used 20 ms Hann windows every 5 ms, positive log spectral change from 300 Hz to 12 kHz, a centered one-second median plus four median absolute deviations, a global floor and 50 ms peak suppression. [329 weak timings](r4/paper-labels.json) were generated independently of the live onset code. Both use the same audio. This is agreement with a second detector, not independently verified human ground truth. No timbre enters routing and no zone or velocity accuracy is claimed.

| Mode | Predicted | Matched | Precision | Recall | Hit F1 | Median absolute error |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mic + camera | 320 | 285 | .891 | .866 | .878 | 2.69 ms |
| Camera only | 38 | 17 | .447 | .052 | .093 | 15.00 ms |

The camera-only tracker missed most of the small, rapid finger motions. This is a strong reason to keep the mic enabled. [Timing log](r4/tapping.txt) and [local reproduction](../README.md#open-surface-tapping-footage).

## The 46 ms built-in audio path

Both AUHAL units use HALOutput. No VoiceProcessingIO unit was created. AVCapture reported standard active and preferred mic modes. HAL voice activity detection reported 0. These queries cannot establish what processing is inside the device firmware. At 48 kHz, both trial devices reported 48 frames of safety each. Those two milliseconds are already represented in callback timestamps.

| Endpoint | Device frames | Stream frames | Safety frames | Device + stream |
| --- | ---: | ---: | ---: | ---: |
| Built-in microphone | 26 | 1,439 | 48 | 30.521 ms |
| Built-in speakers | 60 | 690 | 48 | 15.625 ms |
| Private aggregate input | 33 | 1,439 | 48 | 30.667 ms |
| Private aggregate output | 60 | 690 | 48 | 15.625 ms |

The streams alone contribute 44.354 ms of 46.146 ms. Changing callback size did not move either stream latency. The temporary aggregate put both units on one private device with the output clock as primary. It added seven reported input frames. It did not remove either stream delay.

| Trial | DSP median / p95 ms | Hardware ms | Estimated total median / p95 ms | Acoustic peak median ms |
| --- | ---: | ---: | ---: | ---: |
| Separate 32 A | 3.145 / 3.395 | 46.146 | 49.290 / 49.540 | 47.601 |
| Private aggregate 32 | 3.688 / 3.917 | 46.292 | 49.979 / 50.208 | 47.542 |
| Separate 64 | 5.559 / 5.600 | 46.146 | 51.705 / 51.746 | 47.606 |
| Separate 32 B | 3.630 / 3.775 | 46.146 | 49.775 / 49.921 | 47.599 |

All four trials verified 12/12 mic responses against five calibration clicks and reported zero application queue drops. The 32-frame A/B block intervals were 3.457 and 3.775 ms. Detector-to-scheduler medians moved from .099 to .420 ms and the threshold crossed at different offsets in its input block. Independent input/output callback phase and onset position explain much of the variation. The aggregate wait was .665 ms. These short runs cannot establish a guaranteed maximum.

The app sums onset-to-scheduled-buffer DSP, input hardware and output hardware. It suppresses the estimate for missing properties. The acoustic return includes the room and remains separate. An independent physical impact-to-speaker measurement is still needed. We never set system defaults, sample rates or mic modes. Temporary quantum requests restored both original 512-frame buffers after each run. Private aggregate destruction returned OSStatus 0. [All route readings](r4/audio.txt).

## App and verification

- First run offers pads or permission-aware live setup with optional clap, acoustic click and four-hit velocity steps. Mirrored taps and edits convert back to canonical coordinates. Narrow displays frame the active surfaces and the editor restores the full sensor. Overlays can be hidden.
- Audio, Camera, Playing, Practice and Connect organize persistent routing, buffer requests, levels, triggering, bleed, lag, calibration, metronome, guided takes, CoreMIDI and sensor pairing. Reset keeps the user's zones and kit contents. Local state and portable JSON are separate.
- A denied mic falls back to camera play for that session. A lost camera, stalled feed, interruption or device change can stop capture and return to pads. Recovery requires deliberate restart. Route changes clear pending commands. Count-in uses output sample time and the guided pattern adapts to BPM.
- Swift 6.4.2 ran **51/51 tests in Debug and Release**. Three Python checks passed. The generated guided recorder and CLI replay matched 24/24 labeled hits at 32 and 64 frames. The generated ENST adapter check decoded video and preserved coincident events. No ENST media was used.
- Both Release schemes built with Xcode 27.2. The Mac bundle passed strict ad-hoc signature verification on arm64. The iOS Simulator bundle contains arm64 and x86_64 and reports SDK `iphonesimulator27.2`. Build products are under ignored `build/Release/`.
- Rendered and inspected both live and settings layouts at 2× under `build/screenshots/r4-{mac,ios}-{live,settings}.png`. The same SwiftUI views use camera frame 971 and measured desktop telemetry. The phone image is a Mac-hosted portrait preview. No phone timing was synthesized.
- The host reported CoreSimulator 1051.55.0 versus required 1174.21.0 and a CoreDevice framework mismatch. Simulator launch, physical iPhone capture, physical disconnects, permission dialogs and live player calibration remain unverified. The device tests cover control logic and generated signals. [Build, usage and replication instructions](../README.md).
