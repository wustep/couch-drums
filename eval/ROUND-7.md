# Round 7 · Generalization to new setups

**Release blocked.** On seven sealed views with 236 free-play strikes, guided vision reached **71.3% zoned precision and 78.8% zoned recall** at zero camera lag and 64 frames. The Round 6 visual model reached 50.6% and 55.9% on the same microphone crossings. At 80 ms, guided vision reached 61.7% and 68.2%. Adding calibrated acoustics raised those delayed scores to **67.8% and 75.0%**, but reduced zero-lag performance. Surface audio remains opt-in.

The [gate](r7/gate.txt) failed **176 of 208** cases, including all 112 sealed cases and 64 of 96 synthetic cases. One failed scene vetoes release. Both apps use the new role-independent visual default. The clearest remaining issues are extra room triggers, missed or confused targets in some views, and incomplete chords when the camera is late.

## Sealed real scenes

The [protocol](ROUND-7-PROTOCOL.md), [scene partition and physical labels](scenes.json), production code and release checks were committed as `cf73ed2b6f9ea9c235590bcfdc397040045d10ed` **before the first sealed scoring run**. The [raw results](r7/sealed.csv) come from that run. No model or gate changes followed it. Human annotation required viewing the footage. Sealing withheld scores and predictions during development. These scenes must now be treated as previously evaluated data.

**P / R** always means correctly timed and zoned notes divided by all emissions and by all references, respectively. Macro is the equally weighted mean recall of the 15 scene–target pairs. Each row uses all 236 references, nearest matching without replacement within ±35 ms, and zero camera look-ahead. Both modes get the same six prompted taps per target. Vision uses only the camera for routing. Assisted also uses the first 5 ms of impact audio. The two block sizes describe two replays of the same performances.

| Frames | Lag | Vision P / R | Correct / emitted | Macro | Assisted P / R | Correct / emitted | Macro |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 0 ms | 71.3% / 78.8% | 186 / 261 | 82.4% | 69.7% / 77.1% | 182 / 261 | 78.1% |
| 64 | 30 ms | 68.6% / 75.8% | 179 / 261 | 78.9% | 70.1% / 77.5% | 183 / 261 | 79.1% |
| 64 | 50 ms | 66.7% / 73.7% | 174 / 261 | 76.9% | 69.0% / 76.3% | 180 / 261 | 77.8% |
| 64 | 80 ms | 61.7% / 68.2% | 161 / 261 | 70.2% | 67.8% / 75.0% | 177 / 261 | 77.5% |
| 32 | 0 ms | 70.8% / 77.1% | 182 / 257 | 80.8% | 70.4% / 76.7% | 181 / 257 | 77.9% |
| 32 | 30 ms | 69.6% / 75.8% | 179 / 257 | 79.2% | 70.8% / 77.1% | 182 / 257 | 78.9% |
| 32 | 50 ms | 67.7% / 73.7% | 174 / 257 | 77.0% | 70.4% / 76.7% | 181 / 257 | 78.5% |
| 32 | 80 ms | 61.1% / 66.5% | 157 / 257 | 68.6% | 68.9% / 75.0% | 177 / 257 | 77.5% |

At 64 frames the detector matched 232 of 236 impact times, with 29 extras. At zero lag, vision assigned 46 of the 232 matches to the wrong target. The other four labels had no match. Even perfect zone choice on all matched crossings, with one note per trigger, would give 232/261 or 88.9% precision. At 32 frames the detector matched 227, with 30 extras. All 15 targets completed the six-tap guide at both block sizes and every lag.

### What transferred

This comparison holds microphone crossings fixed and changes the visual decision. Round 6 gets arbitrary instrument assignments by target order. Its historical scores on the old bins recording used a different detector and a different setup. Cold uses only the new tracker’s geometry and history. Scores below use 64 frames.

| Lag | Round 6 vision P / R | Cold P / R | Guided vision P / R | Assisted P / R |
|---:|---:|---:|---:|---:|
| 0 ms | 50.6% / 55.9% | 59.0% / 65.3% | 71.3% / 78.8% | 69.7% / 77.1% |
| 30 ms | 47.1% / 52.1% | 47.9% / 53.0% | 68.6% / 75.8% | 70.1% / 77.5% |
| 50 ms | 52.5% / 58.1% | 43.3% / 47.9% | 66.7% / 73.7% | 69.0% / 76.3% |
| 80 ms | 50.2% / 55.5% | 44.1% / 48.7% | 61.7% / 68.2% | 67.8% / 75.0% |

The guide added 32 correct notes over cold at zero lag and 46 at 80 ms. Guided vision beat the previous visual model in six of seven scenes at zero lag. The shelf was the exception, losing ten correct notes. Its perfect timing matches put the problem in attribution. On that view, vision recognized all ten wood hits and missed the target on 19 of 37 paper hits. In the log view it recognized only eight of 18 log strikes. The small storeroom sample fell to one of seven bin hits at 80 ms.

### Individual scenes at 64 frames and zero lag

| Scene | Taps accepted | Triggers matched / emitted | References | Vision P / R | Assisted P / R | Vision recall by target |
|---|---|---:|---:|---:|---:|---|
| planter | 6 + 6 + 6 | 33 / 36 | 35 | 88.9% / 91.4% | 75.0% / 77.1% | rim 9/10, soil 14/16, trunk 9/9 |
| storeroom | 6 + 6 | 15 / 18 | 15 | 61.1% / 73.3% | 50.0% / 60.0% | bin 6/7, box 5/8 |
| branch | 6 + 6 | 46 / 54 | 48 | 75.9% / 85.4% | 72.2% / 81.2% | ground 14/17, branch 27/31 |
| log | 6 + 6 | 31 / 38 | 31 | 55.3% / 67.7% | 57.9% / 71.0% | log 8/18, soil 13/13 |
| shelf | 6 + 6 | 47 / 47 | 47 | 59.6% / 59.6% | 63.8% / 63.8% | wood 10/10, paper 18/37 |
| chair | 6 + 6 | 36 / 43 | 36 | 74.4% / 88.9% | 81.4% / 97.2% | seat 11/12, back 21/24 |
| folding | 6 + 6 | 24 / 25 | 24 | 84.0% / 87.5% | 80.0% / 83.3% | seat 15/16, trim 6/8 |

Acoustics lost four correct notes at zero lag, including five lost on the planter alone. At 80 ms it recovered 16 net, nine of them on the chair. The benefits are concentrated in specific views. A fixed-camera, few-shot workflow helped on this collection. Seven takes from one source leave large uncertainty about other rooms, performers, microphones, hands, pedals and moving cameras.

## Development scenes

[Seven development takes](r7/dev.csv) contain 280 later strikes and 14 scene–target pairs. All guides completed. At 64 frames and zero lag, the historical visual scorer got 125 correct notes, cold geometry got 172, guided vision got 212, and assisted got 225. During development the old detector produced 434 crossings and matched 274 of the 280 reference times. The new detector produced 293, matching 270. At zero lag the tracker also proposed one extra simultaneous voice. These scenes informed the detector, motion representation and acoustic comparison.

| Frames | Lag | Vision P / R | Correct / emitted | Macro | Assisted P / R | Correct / emitted | Macro |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 0 ms | 72.1% / 75.7% | 212 / 294 | 77.7% | 76.5% / 80.4% | 225 / 294 | 81.4% |
| 64 | 30 ms | 69.0% / 72.5% | 203 / 294 | 74.4% | 75.9% / 79.6% | 223 / 294 | 81.1% |
| 64 | 50 ms | 68.3% / 71.4% | 200 / 293 | 73.7% | 75.8% / 79.3% | 222 / 293 | 80.8% |
| 64 | 80 ms | 67.2% / 70.4% | 197 / 293 | 71.4% | 74.1% / 77.5% | 217 / 293 | 78.6% |
| 32 | 0 ms | 69.3% / 72.5% | 203 / 293 | 75.1% | 73.4% / 76.8% | 215 / 293 | 77.8% |
| 32 | 30 ms | 66.9% / 70.0% | 196 / 293 | 72.8% | 73.4% / 76.8% | 215 / 293 | 77.9% |
| 32 | 50 ms | 66.4% / 69.3% | 194 / 292 | 72.5% | 74.0% / 77.1% | 216 / 292 | 78.5% |
| 32 | 80 ms | 65.1% / 67.9% | 190 / 292 | 69.8% | 73.3% / 76.4% | 214 / 292 | 77.5% |

## Synthetic scenes

Each [synthetic family](r7/synthetic.csv) contains 192 reference notes across three views. The independent guide has 30 strikes per view. The regular sequence includes rolls and repeating patterns. The irregular sequences have changing tempo and 48 chords in all. Vision and assisted completed identical chords at each delay because the acoustic classifier can revise singles only.

| Frames | Lag | Regular vision P / R | Regular assisted P / R | Irregular vision P / R | Irregular assisted P / R | Complete chords, both modes |
|---:|---:|---:|---:|---:|---:|---:|
| 64 | 0 ms | 99.5% / 99.5% | 99.5% / 99.5% | 100.0% / 100.0% | 100.0% / 100.0% | 48 / 48 |
| 64 | 30 ms | 85.4% / 85.4% | 89.6% / 89.6% | 80.8% / 74.5% | 97.2% / 89.6% | 33 / 48 |
| 64 | 50 ms | 83.8% / 83.3% | 89.0% / 88.5% | 64.9% / 58.9% | 87.9% / 79.7% | 23 / 48 |
| 64 | 80 ms | 75.5% / 77.1% | 81.1% / 82.8% | 53.3% / 51.0% | 69.6% / 66.7% | 11 / 48 |
| 32 | 0 ms | 99.5% / 99.0% | 99.5% / 99.0% | 100.0% / 100.0% | 100.0% / 100.0% | 48 / 48 |
| 32 | 30 ms | 85.9% / 85.4% | 90.1% / 89.6% | 80.8% / 74.5% | 98.3% / 90.6% | 33 / 48 |
| 32 | 50 ms | 84.2% / 83.3% | 90.5% / 89.6% | 64.9% / 58.9% | 89.7% / 81.2% | 23 / 48 |
| 32 | 80 ms | 75.9% / 77.1% | 81.5% / 82.8% | 53.3% / 51.0% | 70.7% / 67.7% | 11 / 48 |

At 64 frames and 80 ms, the old visual scorer achieved 69.9% / 71.4% on regular sequences and 48.9% / 46.9% on irregular ones. Guided vision improved both. Regular vision at 50 ms was unchanged. Irregular vision at 30 and 50 ms fell from 81.9% / 75.5% and 66.7% / 60.4%, respectively. The clean synthetic foreground favors direct geometry. Cold and guided vision made the same number of correct decisions on these sparse views. The six-tap guide mattered most in crowded real views.

All 36 delayed synthetic vision cases still failed. Assisted passed eight delayed cases, six at 30 ms and two at 50 ms. No delayed mode improved the number of complete chords over the historical visual scorer. In the fast portion, new gestures first appear just 37 ms before contact. At 50–80 ms delay the next non-repeating stroke can be entirely absent from the available video. A confident single-surface sound cannot supply an unseen second voice.

## Couch validation

The [64-frame](r7/fixture.csv) and [32-frame](r7/fixture-32.csv) sanity checks use the original 210-strike validation suffix. The soundtrack supplies onset and velocity only. No motion guide, acoustic classification, future frame or audio-derived zone feature was used. No tuning or model selection followed this result.

| Frames | Lag | Vision P / R | Correct / emitted | Macro | Complete chords |
|---:|---:|---:|---:|---:|---:|
| 64 | 0 ms | 62.1% / 30.5% | 64 / 103 | 20.4% | 0 / 24 |
| 64 | 30 ms | 35.0% / 17.1% | 36 / 103 | 10.9% | 0 / 24 |
| 64 | 50 ms | 29.1% / 14.3% | 30 / 103 | 9.2% | 0 / 24 |
| 64 | 80 ms | 23.8% / 11.4% | 24 / 101 | 7.3% | 0 / 24 |
| 32 | 0 ms | 60.0% / 30.0% | 63 / 105 | 20.4% | 0 / 24 |
| 32 | 30 ms | 34.6% / 17.1% | 36 / 104 | 11.0% | 0 / 24 |
| 32 | 50 ms | 27.6% / 13.8% | 29 / 105 | 8.9% | 0 / 24 |
| 32 | 80 ms | 23.3% / 11.4% | 24 / 103 | 7.3% | 0 / 24 |

This is a substantial regression from [Round 6](ROUND-6.md). The stricter room detector fired just 101 and 103 times at 64 and 32 frames respectively for 184 reference impact groups. The uncalibrated geometric tracker missed all 40 snares at 64 frames and zero lag, and failed to complete any of 24 dense chords. Both missed onsets and wrong visual decisions matter. This check rules out claiming a reliable drop-in replacement for the old couch preset.

## What changed in both apps

The Mac and iPhone still start with the same `automatic` tracker. Its inputs are the user’s polygons, camera frames, timing and optional motion examples from the current setup. It never looks up an instrument, kit name or learned couch coefficient to choose a zone. The Couch preset still supplies editable polygons for that particular layout. The package retains earlier fitted models for explicit offline comparisons. [The role-invariance tests](../Tests/CouchDrumsCoreTests/SceneTests.swift) relabel and reorder zones, including swapping pedals and cymbals, and compare the physical positions of chosen voices and camera-only strikes across 180 frames with and without profiles. [The parity test](../Tests/CouchDrumsCoreTests/TrackingTests.swift) checks live and replay selection on launch and setup change.

**Playing → Learn a surface** uses six separated taps on the selected target. Repeat for each target with the camera fixed. The shared [guide](../Sources/CouchDrumsCore/SceneMotion.swift) averages normalized, exposure-compensated motion in a 20 × 12 grid at three time scales. This learns the approach in the user’s view. Isolated foreground tips keep geometric projection and a visual repetition estimate. A new stroke after a pause can override a stale repeated pattern. Two separated entering tips survive a conflicting single-surface template. Relearn after moving the camera or importing a setup. The new tracker ignores earlier 1,600-value motion profiles and the settings panel prompts for new taps.

**Use surface audio** stays off by default. The [optional classifier](../Sources/CouchDrumsCore/Surfaces.swift) compares the first 5 ms of the local room impact to each calibrated surface. When autocorrelation and decay are inconclusive, it can compare gain-normalized log energy across 14 bands at supported sample rates. This runs off the audio callback. It preserves clear visual contacts and chords. The live control queue uses the latest camera decision available by the crossing, preventing the 5 ms collection from admitting newer frames. Assisted scores use the onset time. Audible playback also waits for the attack window and control queue. The ordinary AUHAL latency probe does not measure that optional delay.

Calibration uses the same acceptance code as the apps, with known target intervals standing in for the user’s prompts. Free play includes all predictions within the reviewed blocks. These are runs of taps on real objects by a stick user, with little evidence about simultaneous hand and foot strikes, other players, or sustained changes in lighting. The replay keeps continuous camera pre-roll. An actual app can reset its tracker when a setup edit is saved. No score here measures how reliably people position polygons or complete the prompts in the UI.

## Why the bins recording had 77 extras

I inspected the original microphone waveform and surrounding frames on `2015-09-18-04-24-32-123`, including two frames either side of representative triggers. The [event table](r7/bins.csv) and [reproduction script](diagnose_impacts.py) use the exact Round 6 intervals, left-channel 96 kHz PCM, 64-frame blocks, ±35 ms matching and the original detector compiled from commit `99762fe`. A five-millisecond peak and largest adjacent-sample change describe each event after detection. These measurements are diagnostic only.

| Round 6 unmatched crossings | Count | Evidence |
|---|---:|---|
| Weak edge below 0.01 full scale | 52 | Small rises and room or handling noise. Near 0.826 s the stick is raised. Some events could be light contacts. |
| Within 1 ms of a published strike, after excluding weak edges | 2 | The strong hits at 40.532 and 51.300 s were real. Weak crossings about 32–33 ms earlier had already consumed their matches. |
| Stronger trailing transients within 100 ms of the nearest strike | 8 | At 13.005 s there is a second impulse. Near 24.667, 27.893 and 30.337 s the tip stays close to the panel. Ringing and physical rebounds are both plausible. |
| Remaining stronger events | 15 | The stick is withdrawing or airborne in examples near 5.961, 8.780 and 9.486 s. Handling noise, scrapes and unmarked impacts cannot all be distinguished at 29.97 fps. |

The unmatched median peak was 0.02774 and the median edge was 0.00241. For matched crossings they were 0.95102 and 0.46219. Five matched crossings themselves had weak edges. An unmatched event is not proof of a faulty detector, and the audit does not relabel any reference.

The [new detector](../Sources/DrumDSP/Detector.c) checks edge sharpness against the sample rate, compares the attack with fast and slow noise floors, and tracks a decaying peak for resonant tails. A sharp follow-up or an edge clearing the calibrated speaker bound can still pass. The default retrigger guard is 55 ms, adjustable in Playing. These checks use the current audio block and history. They add no post-trigger wait. The longer guard can suppress fast soft flams.

| Detector | Matched / emitted | Extra | Missed / 82 | Onset precision | Onset recall |
|---|---:|---:|---:|---:|---:|
| Round 6 | 82 / 159 | 77 | 0 | 51.6% | 100.0% |
| Round 7 | 79 / 85 | 6 | 3 | 92.9% | 96.3% |

This removed 71 unmatched crossings at the cost of three missed references. This is a [development timing diagnostic](r7/bins.txt), separate from zoned performance on new scenes.

## QR screenshot confirmation

**The QR in `build/screenshots/r6-mac-connect.png` is a throwaway demo key generated solely by [Render.swift](../scripts/Render.swift#L62). It was never persisted as a pairing credential or used by any live session.** Apple Vision decoded one QR with the expected invitation prefix and the exact fixed demo value. The [preview initializer](../Apps/Studio.swift#L158) returns before loading the saved library. The renderer sets display state directly and never starts a host or client. The [live Mac path](../Apps/Studio.swift#L869) requests a fresh random 128-bit invitation from [SensorLink](../Sources/CouchDrumsCore/Connections.swift). No live key needed rotation. The unchanged screenshot’s SHA-256 is `dc2cfaf52dfe8ad8768c1cfc49952332170401cfe04b8b204eb238ae4a7f9cdc`.

## Native timing

I rebuilt the Round 5 and 6 executables from local git archives and ran the same AUHAL check in the order below. Each run used separate built-in MacBook Pro devices at 48 kHz, 32-frame input and output, five calibration clicks and 12 timed responses. All 48 responses were within 10 ms of the measured return, with zero queue drops. Each run restored the default routes and 512-frame buffers. No microphone recording was saved.

| Executable and raw log | DSP median | DSP p95 | Input block to output block | Enqueue to scheduling | Estimated total median |
|---|---:|---:|---:|---:|---:|
| [Round 7 A](r7/audio.txt) | 3.927 ms | 3.928 ms | 3.927 ms | 0.578 ms | 50.073 ms |
| [Round 5, ea7def6](r7/audio-r5-recheck.txt) | 3.383 ms | 3.383 ms | 3.446 ms | 0.092 ms | 49.529 ms |
| [Round 6, 99762fe](r7/audio-r6-recheck.txt) | 3.378 ms | 3.399 ms | 3.399 ms | 0.041 ms | 49.524 ms |
| [Round 7 B](r7/audio-2.txt) | 3.785 ms | 3.785 ms | 3.785 ms | 0.431 ms | 49.931 ms |

The historical rise from [2.933 ms in Round 5](r5/audio.txt) to [3.586 ms in Round 6](r6/audio.txt) was about one 32-frame period, 0.667 ms. The block timestamp separation grew by 0.403 ms. The accepted sample moved from about frame 24 to frame 12, adding about 0.250 ms to the remaining time in the buffer. The current back-to-back Round 5 and 6 medians differ by only 0.005 ms. This supports callback phase and the location of the threshold crossing as explanations for that earlier change. It does not establish a fixed version penalty.

Both Round 7 checks were slower than the rebuilt controls. Most of the difference was the wait between enqueue and scheduling. The stricter detector also often accepted a block at sample zero, with the probe-to-threshold median 0.14–0.28 ms later than the Round 6 recheck. These runs cannot separate onset selection from callback alignment completely. The app estimate adds 30.521 ms of input hardware and 15.625 ms of output hardware to scheduling. Safety margins are already reflected in the timestamps. The measured speaker-to-mic return peaks of 47.40–47.59 ms are separate. An independent physical strike-to-sound measurement and actual phone timing remain outstanding.

## Verification and evidence

- **73/73 Swift tests** passed in Debug and Release. All nine Python checks passed, including missing rows, duplicated rows, unauthorized acoustic features, altered scores and dead pads. [Run summary](r7/verification.txt)
- [Bundle verification](r7/bundles.txt) confirmed an ad-hoc signed arm64 `build/Release/CouchDrums.app` and an arm64/x86_64 `build/Release/CouchDrumsIOS.app` built with the iOS Simulator 27.2 SDK. All executable slices contain the new motion and guide types. Xcode reported CoreSimulator 1051.55.0 against 1174.21.0 and a CoreDevice plug-in mismatch. Simulator launch and physical iPhone capture were not verified.
- `scripts/release-check.sh` verified all 45 source hashes, ran the tests and archived 640 comparison rows plus eight couch sanity rows. It exited 1 because of the performance vetoes. Running `python3 eval/release.py` on the archived CSVs reproduced [the gate output](r7/gate.txt) byte for byte. The old thresholds in the fixture CSV are historical diagnostics only.
- The [frozen protocol](ROUND-7-PROTOCOL.md) records selection, calibration, exact archive paths, checksums, licensing and reproduction. Source media are from Andrew Owens and colleagues, [Visually Indicated Sounds](https://andrewowens.com/vis/), CVPR 2016, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/legalcode). The [ZIP](https://web.eecs.umich.edu/~ahowens/vis/vis-data.zip) was read using HTTP ranges. Only new labels, numerical evidence and hashes are committed.

## Next experiment

A perfect assignment of the current room triggers would still miss the precision target. Prioritize distinguishing handling and rebound noise from real light follow-ups without the losses seen in dense playing. Test physical multi-limb chords and randomized target order in several newly recorded rooms. Keep the scorer frozen for that comparison and reserve fresh scenes. An automatic acoustic override needs evidence that a given setup’s sound profiles are reliably separable before it can be trusted on clear visual hits.
