# Round 6 · Couch Drums

**Release blocked.** Zoned precision and zoned recall reached at least 90% at all four camera delays on the 210-strike **validation set**, for both app buffer requests. At 80 ms the Mac has no margin above either floor. All eight runs missed the only Crash 1. The [release gate](r6/gate.txt) blocked 26 of 32 cases. A fresh recording also exposed poor transfer to a new setup.

## Zoned precision and recall

The camera alone chooses zones. Look-ahead is zero. **Zoned precision** is correct notes divided by all emitted notes. **Zoned recall** is correct notes divided by all 210 reference strikes. Each correct note needs both a time match within ±35 ms and the right zone.

| Camera lag | 64f precision | 64f recall | Correct / emitted | 32f precision | 32f recall | Correct / emitted |
|---:|---:|---:|---:|---:|---:|---:|
| 0 ms | 95.24% | 95.24% | 200 / 210 | 94.81% | 95.71% | 201 / 212 |
| 30 ms | 93.30% | 92.86% | 195 / 209 | 92.89% | 93.33% | 196 / 211 |
| 50 ms | 91.83% | 90.95% | 191 / 208 | 90.48% | 90.48% | 190 / 210 |
| 80 ms | 90.91% | 90.48% | 190 / 209 | 90.00% | 90.00% | 189 / 210 |

[64-frame replay](r6/fixture.csv) preserves the Round 5 comparison and the iPhone request. [32-frame replay](r6/fixture-32.csv) uses the Mac request. Both use the same 48 kHz fixture. A device can negotiate a different quantum. Neither table measures actual phone capture.

At 0 ms and 64 frames, [Round 5](r5/fixture.csv) emitted 257 notes with 186 correct, 5 substitutions and 66 unmatched extras. Round 6 emitted 210 with 200 correct, 3 substitutions and 7 unmatched extras. **That removes 59 of 66 extras** while recovering one more snare and two more complete chords. Seven reference notes still had no timing match. At 80 ms the number of complete chords rose from 6 to 19. At 50 ms hi-hat improved from 25 to 37 of 41 and rack tom from 10 to 15 of 16.

| Frames | Lag | Extras | Wrong zone | Snare /40 | Hi-hat /41 | Rack /16 | Complete /24 | Macro recall | Note F1 |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 0 | 7 | 3 | 35 | 40 | 15 | 21 | 82.4% | .967 |
| 64 | 30 | 8 | 6 | 35 | 39 | 15 | 21 | 81.1% | .959 |
| 64 | 50 | 9 | 8 | 36 | 37 | 15 | 20 | 80.1% | .952 |
| 64 | 80 | 11 | 8 | 35 | 36 | 15 | 19 | 78.8% | .945 |
| 32 | 0 | 8 | 3 | 36 | 40 | 15 | 21 | 82.7% | .967 |
| 32 | 30 | 9 | 6 | 36 | 39 | 15 | 21 | 81.4% | .960 |
| 32 | 50 | 10 | 10 | 36 | 37 | 15 | 20 | 77.6% | .952 |
| 32 | 80 | 12 | 9 | 36 | 35 | 15 | 18 | 76.3% | .943 |

There are 160 singles, 22 pairs and 2 triples. Matching is greedy in time without replacement, with equal-time correct voices taking priority over substitutions. All members must match for chord credit. Extras count against precision even on a complete chord. The CSVs include every pad. Crash 1 scored 0/1 throughout, so minimum recall is zero. Crash 2 has no validation support.

## Model and shipped defaults

The suffix has informed multiple rounds, including this round’s history length, cutoffs and onset settings. The [protocol](ROUND-6-PROTOCOL.md) separates this validation work from the fresh test. Only the 314 earlier strikes informed the fitted coefficients. The split at 38.766667 s keeps chords intact and assigns each prediction to exactly one side.

- [Training](forecast.py) uses three 8 × 8 motion fields per zone, each with energy and four directional channels at offsets of 0, 1 and 2 sixtieths of a second. Weighted ridge regression predicts contact over four horizons. The live tracker interpolates between them. The setup’s assigned instrument now selects the model. This is a stronger setup assumption than in Round 5. Crash 1 shares the Crash 2 coefficients because development has no Crash 1 examples and only three Crash 2 examples.
- [Voice selection](../Sources/CouchDrumsCore/LimbTracking.swift) keeps the strongest eligible voice. Additional drums and pedals need a score of .55 and cymbals .40. The limits are two hands, two feet and three total voices. Camera-only pads cannot become mic-triggered secondaries.
- For late frames, the tracker compares recent motion and its preceding context to past motion within three seconds, retaining at most 210 frames. Seven similar earlier passages can contribute their measured contact scores. The contribution grows with lag and similarity, with no feedback from earlier forecasts. A frame gap resets the history. Sparse isolated tips keep their geometric path.
- The [mic detector](../Sources/DrumDSP/Detector.c) uses a 32 ms default retrigger guard, an 8 ms high-frequency decay and a longer causal floor estimate for sub-millisecond blocks. Validation informed the mix of 80% older and 20% nearer floor on these short blocks. Existing explicit guard settings survive. The detector supplies timing and velocity only. It produced 176 and 178 raw onsets against 184 reference times at 64 and 32 frames respectively. Raw onset F1 was .978 at each size. The sweep checks identical onset arrays across every model and lag within each size.
- The fixture uses only the 1534 × 718 camera crop scaled to 320 × 150 luma. Neither the rendered audio nor overlay pixels enter motion features or routing. Training exports decode video only. Regeneration reproduced the checked-in coefficients byte for byte. Isolation tests change waveform, level and labels while holding onset times fixed, and separately load acoustic profiles into replay. Neither changes zones. Median frame work was 0.11–0.12 ms and p95 stayed below 0.39 ms on this Mac.

Each model uses the same current detector. These are unweighted means over four lags. The historical visual control therefore differs from the original Round 5 run.

| Visual model | 64f precision / recall | 64f zoned F1 | 32f precision / recall | 32f zoned F1 |
|---|---:|---:|---:|---:|
| Round 5 | 62.25% / 87.50% | 72.69% | 62.10% / 87.86% | 72.71% |
| Forecast alone | 89.64% / 90.12% | 89.86% | 89.13% / 90.48% | 89.79% |
| **Automatic** | **92.82% / 92.38%** | **92.60%** | **92.04% / 92.38%** | **92.21%** |

Both apps instantiate [LiveAnalyzer](../Sources/CouchDrumsCore/LiveAnalyzer.swift) from the same Studio code. It and replay use `VisionModel.selected == .automatic`. The default wins on mean zoned F1 at both sizes. At 32 frames and 30 ms the forecast alone matches the number correct with one fewer extra. We ship one default across lags. The [tests](../Tests/CouchDrumsCoreTests/TrackingTests.swift) check initialization, setup replacement and frame decisions. The [binary check](r6/bundles.txt) also found the full generated payload in the CLI, Mac arm64 and both Simulator slices.

## Release gate

[Swift](../Sources/CouchDrumsCore/Evaluation.swift) and [Python](release.py) independently require zoned precision and recall ≥90%, macro recall ≥75%, every supported pad ≥40%, complete chords ≥50% when present, note F1 ≥.90 and zoned F1 ≥.75. The script checks protocol, counts, default model, comparable sweeps and agreement between verdicts. It retains the 28 prior cases and adds the four Mac validation rows.

- Eight validation rows fail only the minimum pad floor. One strike cannot establish reliability. Removing that pad from scoring would conceal a missed instrument.
- All six zero-lag synthetic rows pass. All 18 delayed rows fail at least one floor. At 80 ms the three [regular scenes](r6/regular.csv) together recover 137 of 192 notes from 196 emissions. The [irregular scenes](r6/challenge.csv) recover 90 of 192 from 184 emissions and only 11 of 48 chords. Each scene is gated individually. The new 90% floors and expanded matrix make the failure count incomparable with Round 5’s 14/28.

## Independent three-zone test

I selected a fixed-camera [Greatest Hits](https://andrewowens.com/vis/) take with two plastic bins and a wooden panel. I reviewed the stick contacts and transitions against the authors’ timestamps and labeled physical objects independently of the tracker. The model, polygons, lag sweep, timing tolerance and scoring intervals were fixed before running it. No model or threshold changes followed this test.

| Lag | Zoned precision | Zoned recall | Correct / emitted | Black /27 | Panel /41 | Blue /14 |
|---:|---:|---:|---:|---:|---:|---:|
| 0 ms | 15.09% | 29.27% | 24 / 159 | 1 | 11 | 12 |
| 30 ms | 25.79% | 50.00% | 41 / 159 | 7 | 21 | 13 |
| 50 ms | 20.75% | 40.24% | 33 / 159 | 9 | 11 | 13 |
| 80 ms | 16.35% | 31.71% | 26 / 159 | 13 | 1 | 12 |

All 82 taps matched an onset. There were **77 unmatched triggers** even though each trigger emitted just one note. Pruning secondary voices cannot solve this failure. At zero lag another 58 notes went to the wrong surface. This is a single player hitting one object at a time in runs. The camera angle, frame rate, materials and mic differ from the couch clip. It tests transfer to a new setup and provides no evidence about simultaneous strikes.

### Real surface calibration

The [separate benchmark](../Sources/DrumsEval/GreatestHits.swift) reads the original stereo microphone WAVs, selecting channel 0 at native 96 kHz and converting PCM to Float32. There is no resampling, gain change, denoising or use of the movie soundtrack. The recordings may include the original recorder’s processing. The same onset detector runs in 64-frame blocks. For each matched crossing the shipped classifier gets the next 480 samples, including the crossing. The first six detected examples per surface train a setup-local profile. Thresholds and ambiguity checks are unchanged. This path is opt-in in the apps and unavailable to the fixture command.

Of 202 annotated impacts across eight setup-specific surfaces, 48 trained profiles. Of the 154 remaining impacts, **109 were correct (70.8%), 5 were wrong and 40 abstained**. No annotated impact was missed. The [raw results](r6/greatest-hits.txt) include each confusion matrix. This classification test alone does not count unannotated triggers.

| Setup | Correct / evaluated by target | Wrong | Abstained |
|---|---|---:|---:|
| Bins and panel | Black 15/21, panel 25/35, blue 8/8 | 0 | 16 |
| Metal, wood and cloth | Metal 8/28, wood 10/10, cloth 11/13 | 5 | 17 |
| Wood and paper | Wood 17/17, paper 15/22 | 0 | 7 |

The five wrong decisions were metal classified as wood. The synthetic [modal benchmark](r6/surfaces.txt) scored 280/400 with 100 abstentions. Neither experiment establishes performance after a mic or surface change.

**Supplemental check including false triggers.** After seeing the transfer failure, I compared both modes on exactly the same 64 post-training bin and panel targets. Both modes emitted 122 notes, including 58 extras. The shared live selection rule leaves chords and abstentions alone and allows a confident acoustic label to replace a single visual route.

| Lag | Vision precision / recall | Calibrated precision / recall | Correct before → after |
|---:|---:|---:|---:|
| 0 ms | 14.75% / 28.13% | 40.98% / 78.13% | 18 → 50 |
| 30 ms | 24.59% / 46.88% | 43.44% / 82.81% | 30 → 53 |
| 50 ms | 20.49% / 39.06% | 43.44% / 82.81% | 25 → 53 |
| 80 ms | 14.75% / 28.13% | 41.80% / 79.69% | 18 → 51 |

Each scoring interval starts halfway between that target’s sixth and seventh taps. The black interval ends halfway to the first panel tap. The next two end at 44 and 56.8 s. This offline comparison builds all profiles first, so the training taps for later surfaces occur after some earlier test taps. Both modes use the camera decision and timestamp at the detected crossing. This isolates routing and excludes the live 5 ms capture window and control queue wait. It is a supervised same-setup experiment.

### Sources and reproduction

Andrew Owens, Phillip Isola, Josh McDermott, Antonio Torralba, Edward H. Adelson and William T. Freeman, *Visually Indicated Sounds*, CVPR 2016. The [authors’ dataset page](https://andrewowens.com/vis/) links the [full-resolution archive](https://web.eecs.umich.edu/~ahowens/vis/vis-data.zip) and [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/legalcode). The license permits local evaluation and adaptation with attribution when sharing. Direct HTTP range requests required no account, fee or separate agreement. All downloaded footage, audio and source annotations stay under ignored `build/eval-media/`. No media is distributed in this commit.

[The downloader](greatest_hits.py) reads the ZIP64 directory and verifies each selected member’s size and CRC. [Hashes](r6/media.sha256) identify all nine files. Each stem below has the exact archive prefix `vis-data/` and suffixes `_mic.mp4`, `_mic.wav` and `_times.txt`.

| Stem | Annotation and local transformations |
|---|---|
| `2015-09-18-04-24-32-123` | One-based rows 1–27 black, 28–68 panel, 71–84 blue. Physical identity comes from video, including untagged rows and panel hits 34 and 44 tagged plastic. Rows 69–70 and the trailing scratches are outside the reviewed spans. Count all predictions in [0, 44) and [47.4, 56.8) s. |
| `2015-10-02-11-26-31-178` | Retain published hit labels matching metal before 31 s, wood from 31 to 48 s, cloth from 48 to 71 s. Audio only. |
| `2015-03-25-00-54-04` | Retain published hit labels matching wood before 40.4 s and paper from 40.4 to 68.7 s. Audio only. |

The bins recording uses 320 × 180 luma at 30000/1001 fps, no time shift. Normalized rectangles in x, y, width, height order are black/snare (0.02, 0.41, 0.60, 0.40), panel/rack tom (0.05, 0.03, 0.62, 0.37) and blue/floor tom (0.72, 0.35, 0.28, 0.39). See the [reproduction commands](../README.md#round-6-development-and-release-checks).

## Authenticated sensor link

On Mac choose **Settings → Connect → Pair an iPhone**. In the same panel on iPhone, scan the QR or paste the private 32-character pairing key. The Mac generates 128 random bits per invitation. Stopping the receiver revokes it. Pairing data is held in memory. Copying the key explicitly places it on the system clipboard. Keep the screen and clipboard private.

- Bonjour discovers candidates. [SensorSession](../Sources/CouchDrumsCore/SensorSession.swift) authenticates both handshake directions with CryptoKit HMAC-SHA256. HKDF-SHA256 separates discovery from session keys and phone-to-Mac from Mac-to-phone. Both fresh peer UUIDs enter the session key derivation. The invitation itself is never transmitted.
- Confirmation, acknowledgement, heartbeat and hit datagrams authenticate the complete header and payload before decoding. Each direction shares one increasing counter across control and hit messages. The [transport](../Sources/CouchDrumsCore/Connections.swift) pins the authenticated peer, retains counters across reconnects and restores local phone playback on heartbeat loss. Legacy plaintext messages fail closed.
- [Unit and UDP tests](../Tests/CouchDrumsCoreTests/SensorIntegrationTests.swift) cover wrong secrets, malformed data, reflection, stale sessions, byte-by-byte hit tampering, replay, out-of-order hits and a second socket. Only the two fresh authenticated hits played in the injection test. The protocol authenticates visible metadata. It offers no payload confidentiality, delivery guarantee or protection against traffic flooding.

### Native timing

The built-in MacBook Pro mic and speakers negotiated 32 frames at 48 kHz. The three trials each matched 12 of 12 probes with zero application drops. Original devices and 512-frame buffers were restored. Device and stream latencies add 30.521 ms input and 15.625 ms output. Scheduling already includes the safety margins.

| Trial | Scheduling median / p95 | Estimated round trip median / p95 | Acoustic peak median |
|---|---:|---:|---:|
| [1](r6/audio.txt) | 3.586 / 3.648 ms | 49.732 / 49.794 ms | 47.398 ms |
| [2](r6/audio-2.txt) | 3.635 / 3.822 ms | 49.781 / 49.968 ms | 47.390 ms |
| [3](r6/audio-3.txt) | 3.582 / 3.603 ms | 49.728 / 49.749 ms | 47.605 ms |

Scheduling was 0.65–0.70 ms slower than the [Round 5 trial](r5/audio.txt). The callback timestamps and within-block crossing offsets varied. These runs do not establish a cause. The physical speaker-to-mic peak is measured separately and never added to the estimate.

[Authenticated Bonjour and UDP](r6/sensor.txt) paired in 942–958 ms. Transmit-to-scheduled AUHAL output medians were 2.320, 2.433 and 2.149 ms, with p95 of 2.566, 2.591 and 2.493 ms. All 96 zones and velocities matched, with zero drops. The Mac control queue received messages in 0.273–0.297 ms median. This uses the discovered port on loopback. It excludes phone capture, polling, Wi-Fi transit and speaker hardware.

## Verification and remaining work

- `swift test` and `swift test -c release` each passed 68/68 XCTest cases. Six Python tests passed. `scripts/release-check.sh` completed the sweeps and exited 1. Checking the archived CSVs produced the identical blocked verdict.
- `scripts/build.sh` built `build/Release/CouchDrums.app` and `build/Release/CouchDrumsIOS.app`. Strict, deep signature verification passed for the ad-hoc arm64 Mac bundle. The iOS Simulator 27.2 bundle contains arm64 and x86_64. Xcode reported mismatched CoreDevice and CoreSimulator components. Simulator launch and physical iPhone scanning, Wi-Fi and timing remain unverified.
- `scripts/render.sh` produced nine previews in `build/screenshots/`, including `r6-mac-connect.png`, `r6-ios-connect.png` and both paired states. These use the shared SwiftUI views on macOS. The phone preview substitutes empty placeholder text for the native secure field. Apple Vision decoded exactly the sample invitation from the Mac render.

The clearest remaining work is reducing repeated mic triggers on raw impacts, collecting independent overlapping strikes and crash examples, and testing physical iPhone performance. Keep the gate closed.
