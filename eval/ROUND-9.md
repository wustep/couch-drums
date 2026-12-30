# Couch Drums · Round 9

**Release remains blocked.** [308 of 352 cases failed](r9/gate.txt), including 248 of 256 fresh cases and 60 of 96 synthetic cases. On the 16 unseen takes, R9 got three fewer notes right than R8 with guided vision and three more with acoustic assistance. R7 still led on assisted accuracy. Both R9 modes improved on the 22 familiar takes. The strongest gain came on the edited couch performance, where R9 completed **7 of 24 chords** and got **147 of 210 notes** right, up from 3 and 132. All headline comparisons use a 64-frame audio buffer, zero injected camera delay and zero look-ahead.

Keep the nine-zone Couch layout, zero added wait and surface audio off by default. Starter is an editable five-zone option. Run **Learn zones** again for setups saved before R9. Their layouts still load, but the previous motion templates cannot supply the new features.

## The paired comparison

P / R is zoned precision and recall in percent. A correct note needs the right zone within ±35 ms, with no reuse. Precision counts every emitted voice in a reviewed window. Recall counts every reference, including missed onsets and unfinished guides. Macro is the unweighted mean recall over scene–target pairs. All percentages except macro and minimum pool raw counts.

### Same recordings, guides and scoring windows

| Set · notes | Engine | Vision P / R | Correct / out | Macro | Assisted P / R | Correct / out | Macro |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Fixed · 704 | R7 | 69.1 / 75.4 | 531 / 769 | 77.7 | 70.9 / 77.4 | 545 / 769 | 77.9 |
| Fixed · 704 | R8 | 68.2 / 77.1 | 543 / 796 | 77.6 | 70.6 / 79.8 | 562 / 796 | 80.7 |
| Fixed · 704 | R9 | 70.9 / 80.1 | 564 / 796 | 82.6 | 72.4 / 81.8 | 576 / 796 | 85.1 |
| Sealed · 281 | R7 | 56.5 / 63.3 | 178 / 315 | 59.4 | 61.9 / 69.4 | 195 / 315 | 67.0 |
| Sealed · 281 | R8 | 54.0 / 64.4 | 181 / 335 | 60.6 | 54.6 / 65.1 | 183 / 335 | 62.2 |
| Sealed · 281 | R9 | 53.1 / 63.3 | 178 / 335 | 62.0 | 55.5 / 66.2 | 186 / 335 | 65.2 |

The fixed-set vision gain of 21 notes over R8 came from 12 more on the old R7 sealed subset and 12 more on the R8 subset, offset by three fewer on R7 development. On the **eight R8 takes alone**, R7, R8 and R9 vision got 133, 131 and 143 of 188 right. Assisted got 138, 136 and 151. R8 lost two correct notes in each mode against R7 on those takes while emitting nine more. Replaying both older engines closes the missing comparison from last round.

On the 16 fresh takes R9 vision beat R8 on six, tied on six and lost on four. The largest loss was on take 10, where the metal and plastic guide boxes overlap. R9 got 3/13 there, including 0/9 plastic, against 9/13 for R8. On take 2 it got only 8/26 despite finding all 26 onsets. R9 assistance added five correct notes on take 1, one on take 11 and two on take 12, with no change in the other 13 takes. The minimum fresh target recall was zero for all six comparisons. On the fixed set, R9 also missed every metal target on the wall take in vision mode.

The four dirt-and-leaf views (1, 2, 6 and 12) were especially difficult. R9 found 73 of 77 onsets. Vision assigned only 29 of the 77 notes correctly. It got 149/204 on the other twelve views. Assistance recovered seven notes in those four views and one elsewhere. This is a post hoc breakdown. All sixteen stay in the headline result. Material tags can join multiple physical spots, and stick motion can be similar between adjacent spots.

[Paired estimates](r9/paired.csv) resample entire takes with replacement 10,000 times as a descriptive uncertainty check. Fresh R9 minus R8 recall was −1.1 percentage points for vision (95% percentile interval −7.5 to +3.9) and +1.1 for assisted (−6.3 to +7.1). These recordings share sessions and environments. The intervals can understate uncertainty. There is no convincing evidence of improvement on new takes.

### Both buffer sizes and all camera delays

Each cell is P / R in percent at zero look-ahead. Lag is additional camera delivery time in milliseconds. The guide sees the same delay as free play. The [pooled table](r9/pooled.csv) includes raw counts and every nonzero wait for all three versions.

**Fixed validation · 22 takes**

| Frames | Lag | R7 vision | R8 vision | R9 vision | R7 assisted | R8 assisted | R9 assisted |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 | 69.1 / 75.4 | 68.2 / 77.1 | 70.9 / 80.1 | 70.9 / 77.4 | 70.6 / 79.8 | 72.4 / 81.8 |
| 64 | 30 | 66.5 / 72.6 | 64.9 / 73.3 | 67.0 / 75.7 | 71.0 / 77.4 | 68.1 / 76.8 | 71.7 / 81.0 |
| 64 | 50 | 65.6 / 71.4 | 62.9 / 71.2 | 66.6 / 75.1 | 70.3 / 76.6 | 66.2 / 74.9 | 71.5 / 80.7 |
| 64 | 80 | 63.8 / 69.5 | 61.0 / 69.0 | 65.1 / 73.4 | 69.1 / 75.3 | 65.6 / 74.3 | 71.5 / 80.7 |
| 32 | 0 | 67.8 / 73.3 | 67.5 / 76.4 | 69.5 / 78.7 | 69.9 / 75.6 | 70.0 / 79.3 | 72.0 / 81.5 |
| 32 | 30 | 66.4 / 71.7 | 64.2 / 72.6 | 66.3 / 75.0 | 70.4 / 76.0 | 67.6 / 76.4 | 71.6 / 81.0 |
| 32 | 50 | 65.1 / 70.2 | 62.3 / 70.5 | 65.8 / 74.3 | 70.4 / 75.9 | 65.8 / 74.4 | 71.4 / 80.7 |
| 32 | 80 | 62.5 / 67.3 | 59.8 / 67.8 | 64.5 / 72.9 | 69.6 / 75.0 | 64.8 / 73.4 | 70.8 / 80.0 |

**Sealed test · 16 takes**

| Frames | Lag | R7 vision | R8 vision | R9 vision | R7 assisted | R8 assisted | R9 assisted |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 | 56.5 / 63.3 | 54.0 / 64.4 | 53.1 / 63.3 | 61.9 / 69.4 | 54.6 / 65.1 | 55.5 / 66.2 |
| 64 | 30 | 55.9 / 62.6 | 51.0 / 60.9 | 53.1 / 63.3 | 60.6 / 68.0 | 51.6 / 61.6 | 55.5 / 66.2 |
| 64 | 50 | 54.3 / 60.9 | 51.3 / 61.2 | 54.0 / 64.4 | 60.0 / 67.3 | 51.9 / 61.9 | 55.5 / 66.2 |
| 64 | 80 | 54.8 / 61.2 | 51.8 / 61.6 | 51.2 / 60.9 | 60.5 / 67.6 | 52.4 / 62.3 | 52.7 / 62.6 |
| 32 | 0 | 56.1 / 60.5 | 55.7 / 64.8 | 54.4 / 63.3 | 64.0 / 69.0 | 56.3 / 65.5 | 54.7 / 63.7 |
| 32 | 30 | 56.1 / 60.5 | 52.3 / 60.9 | 53.8 / 62.6 | 63.4 / 68.3 | 52.9 / 61.6 | 54.4 / 63.3 |
| 32 | 50 | 54.8 / 59.1 | 53.8 / 62.6 | 55.0 / 64.1 | 63.0 / 68.0 | 54.4 / 63.3 | 56.6 / 65.8 |
| 32 | 80 | 54.6 / 58.7 | 52.1 / 60.5 | 51.8 / 60.1 | 61.9 / 66.5 | 52.8 / 61.2 | 52.8 / 61.2 |

At 32 frames take 6 formed neither visual profile. It stays in every denominator. All 32 fresh and 45 fixed targets completed at 64 frames and zero lag. Smaller buffers changed the crossings. For example, R9 found 268 fresh attacks at 32 frames and 273 at 64.

## Where the errors occur

The following partition uses R9 at 64 frames, zero lag and zero wait. **No onset** counts unmatched reference notes at missed impact groups. **Missing voice** counts remaining unmatched references at groups with a crossing. **Wrong zone** counts time matches assigned elsewhere. These columns plus correct sum to the reference count. Extra outputs are emissions without a time match. A wrong zone also lowers precision. Unmatched mic crossings are a separate count and can generate multiple voices.

| Replay | Groups found | Extra crossings | No onset | Missing voice | Wrong zone | Correct | Extra outputs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Fixed vision | 691/704 | 103 | 13 | 0 | 127 | 564 | 105 |
| Fixed assisted | 691/704 | 103 | 13 | 0 | 115 | 576 | 105 |
| Sealed vision | 273/281 | 61 | 8 | 0 | 95 | 178 | 62 |
| Sealed assisted | 273/281 | 61 | 8 | 0 | 87 | 186 | 62 |
| Couch · 9 | 172/184 | 0 | 13 | 17 | 33 | 147 | 9 |
| Starter · 5 | 172/184 | 0 | 13 | 18 | 51 | 128 | 13 |

* **Onset detection limits precision.** With assignments fixed perfectly and the same emission times and counts, the maximum zoned precision is 691/796 (86.8%) on fixed and 273/335 (81.5%) on fresh. Both miss 90%. R7 found eight fewer fresh groups but emitted 20 fewer notes. Its assisted classifier assigned 195/265 timing matches correctly against 186/273 for R9.
* **Zone choice dominates missed real notes.** Of 103 fresh vision errors, 95 were timed but misassigned. On the couch, missing extra voices accounts for 17 of 63 errors. Thirteen additional notes belong to missed groups. A single-trigger improvement cannot fix most of these cases.
* **Camera delay interacts with attribution.** Holding the crossing list fixed and adding 30, 50 or 80 ms changed vision correct counts by −31, −35 and −47 on fixed, 0, +3 and −7 on fresh, and −44, −60 and −25 on Couch. At 80 ms the couch recovered some single notes but still completed zero chords. These are paired net changes, already reflected in the errors at each delay. The replay cannot determine the original camera-to-mic offset, or distinguish lag from every other cause of a wrong zone.

## Look-ahead versus latency

At 64 frames with no added camera delay, the following P / R scores use the **crossing** timestamp. The last two columns rematch the same emissions after adding the intentional wait, including a minimum 5 ms to capture an assisted attack. They show correctly timed and zoned notes out of 281 and 210 respectively. Real playback also pays for device buffering, queue dispatch and output. No device latency was subtracted.

| Wait ms | Fixed vision | Fixed assisted | Sealed vision | Sealed assisted | Couch vision | Chords / 24 | Sealed shifted V / A | Couch shifted |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 70.9 / 80.1 | 72.4 / 81.8 | 53.1 / 63.3 | 55.5 / 66.2 | 77.8 / 70.0 | 7 | 178 / 186 | 147 |
| 10 | 73.0 / 82.4 | 74.3 / 83.8 | 53.6 / 63.7 | 56.3 / 66.9 | 78.1 / 69.5 | 6 | 179 / 188 | 148 |
| 20 | 73.4 / 82.8 | 75.1 / 84.7 | 56.3 / 66.9 | 58.7 / 69.8 | 78.4 / 69.0 | 4 | 188 / 196 | 144 |
| 30 | 73.8 / 83.2 | 75.2 / 84.8 | 57.8 / 68.7 | 60.5 / 71.9 | 80.5 / 71.0 | 4 | 192 / 201 | 122 |

**Same waits on the earlier engines.** At 64 frames and zero injected lag, the entries are correctly zoned crossing-time notes. Each version learns at the indicated deadline.

| Set | Wait ms | R7 vision | R8 vision | R9 vision | R7 assisted | R8 assisted | R9 assisted |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Fixed · 704 | 0 | 531 | 543 | 564 | 545 | 562 | 576 |
| Fixed · 704 | 10 | 539 | 557 | 580 | 547 | 572 | 590 |
| Fixed · 704 | 20 | 542 | 546 | 583 | 544 | 565 | 596 |
| Fixed · 704 | 30 | 537 | 546 | 586 | 543 | 564 | 597 |
| Sealed · 281 | 0 | 178 | 181 | 178 | 195 | 183 | 186 |
| Sealed · 281 | 10 | 176 | 177 | 179 | 191 | 179 | 188 |
| Sealed · 281 | 20 | 177 | 185 | 188 | 192 | 187 | 196 |
| Sealed · 281 | 30 | 175 | 184 | 193 | 190 | 186 | 202 |

**At nonzero camera delay**, each cell is correct at crossing / correct after shifting playback. The denominator stays 281 for sealed and 210 for Couch. The 30 fps corpus and the 60 fps fixture offer different opportunities for an additional frame.

| Replay | Lag ms | 0 ms | 10 ms | 20 ms | 30 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sealed vision | 30 | 178 / 178 | 175 / 175 | 178 / 178 | 178 / 176 |
| Sealed vision | 50 | 181 / 181 | 183 / 183 | 178 / 178 | 175 / 174 |
| Sealed vision | 80 | 171 / 171 | 171 / 171 | 177 / 177 | 181 / 179 |
| Sealed assisted | 30 | 186 / 186 | 183 / 183 | 185 / 185 | 186 / 185 |
| Sealed assisted | 50 | 186 / 186 | 188 / 188 | 186 / 186 | 183 / 183 |
| Sealed assisted | 80 | 176 / 176 | 177 / 177 | 180 / 180 | 186 / 185 |
| Couch vision | 30 | 103 / 103 | 126 / 128 | 141 / 141 | 147 / 120 |
| Couch vision | 50 | 87 / 87 | 78 / 79 | 103 / 102 | 126 / 104 |
| Couch vision | 80 | 122 / 122 | 118 / 119 | 101 / 99 | 87 / 72 |

**Keep 0 ms as the default.** At zero lag, 30 ms added 15 correct vision notes on the fresh set but dropped shifted couch matches from 147 to 122 and chord completion from seven to four. With a known 30 ms camera delay, 20 ms helped the couch substantially, from 103 to 141 shifted notes and four to eight chords. At 80 ms the same wait cost 23 shifted notes. A universal wait does not fit these conditions. Shifting can also bring an early crossing inside tolerance, which explains a few increases.

## Chords and layout

The fixture is the same edited clip, with 184 impact groups and 24 chords across the full 210-note suffix. Simulated prompts use only detected single strikes from the earlier 314-note prefix. Couch routing uses no PCM, timbre or velocity. Seven of nine guides finished. Crash 1 had zero examples and crash 2 had three. Both stay in scoring. The five Starter guides all finished. Raw [Couch](r9/couch.csv), [Couch cold](r9/couch-cold.csv), [Starter](r9/starter.csv) and [Starter cold](r9/starter-cold.csv) rows include individual zone support.

Each cell below gives **correct notes / complete chords** out of 210 and 24, at zero look-ahead. R7 had only a cold couch benchmark. R8 and R9 guided results use the same visual prompt protocol.

| Frames | Lag | R7 cold | R8 cold | R9 cold | R8 guided | R9 guided | Starter cold | Starter guided |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 | 64 / 0 | 110 / 0 | 110 / 0 | 132 / 3 | 147 / 7 | 98 / 0 | 128 / 6 |
| 64 | 30 | 36 / 0 | 53 / 0 | 53 / 0 | 95 / 5 | 103 / 4 | 66 / 3 | 116 / 5 |
| 64 | 50 | 30 / 0 | 41 / 0 | 41 / 0 | 107 / 3 | 87 / 0 | 76 / 5 | 96 / 5 |
| 64 | 80 | 24 / 0 | 40 / 0 | 40 / 0 | 99 / 1 | 122 / 0 | 79 / 2 | 92 / 2 |
| 32 | 0 | 63 / 0 | 112 / 0 | 112 / 0 | 132 / 3 | 148 / 7 | 100 / 0 | 130 / 6 |
| 32 | 30 | 36 / 0 | 54 / 0 | 54 / 0 | 96 / 5 | 104 / 4 | 67 / 3 | 116 / 5 |
| 32 | 50 | 29 / 0 | 41 / 0 | 41 / 0 | 108 / 3 | 86 / 0 | 76 / 5 | 98 / 5 |
| 32 | 80 | 24 / 0 | 39 / 0 | 39 / 0 | 98 / 1 | 123 / 0 | 79 / 2 | 94 / 2 |

R9 guided Couch raised zero-lag precision from 62.3% to 77.8% and recall from 62.9% to 70.0%. It emitted 189 notes against 212 for R8. Both matched 180 voices in time. More of those matches went to the correct zone and 23 extra emissions disappeared. Snare rose from 6/40 to 13/40. All seven completed chords were pairs. The method regressed at 50 ms, losing 20 notes and all three previously complete chords.

Starter combines both feet into one sound, pools crash 1 with rack tom, and pools crash 2 and ride with floor tom. All voices count, including any duplicated target within a chord. This changes the task and the guide examples. It tests a relabelled nine-zone performance, without a new five-zone recording. Zero-lag guided Starter got 66.7% precision and 61.0% recall. The merged foot target got 63/97 versus 83/97 across two separate foot zones. Starter helped at 30 and 50 ms but provides no reliable first-run advantage here.

The six synthetic controls contain 48 irregular chords. At 0 / 30 / 50 / 80 ms and 64 frames, R9 vision completed **48 / 33 / 24 / 19** and assisted completed **48 / 42 / 40 / 38**, identical to R8. R7 completed 48 / 33 / 23 / 11 in both modes. The real Greatest Hits runs have no simultaneous references. They include many outdoor targets, so transfer to newly arranged indoor furniture remains open. Neither synthetic mixtures nor a produced soundtrack establish acoustic chord recovery on live furniture.

## What changed in the apps

* **Locate the contact.** The [new model](../Sources/CouchDrumsCore/ImpactLocator.swift) uses four normalized brightness-difference planes sampled over the last 200 ms. A shared 7 × 7 convolution with 16 hidden units, ReLU, a 1 × 1 projection and spatial softmax predict a 20 × 12 contact distribution. Accelerate runs 3,168 float parameters on the CPU. The estimate contributes to guide similarity and to support around each polygon. The existing sparse tip tracker still handles clear direct contacts.
* **Separate simultaneous sources.** Each [local filter](../Sources/CouchDrumsCore/SceneMotion.swift) compares one zone’s signed change and flow with motion at the same location during other zones’ prompts. The tracker can retain up to three spatially separated responses when their templates differ. It uses coordinates, cadence and measured motion. Renaming a zone, reordering the kit or changing a sound to a kick gives it no special status. The cold nine-zone results were unchanged. This improvement depends on calibration.
* **Compare the first 5 ms.** The [optional ranker](../Sources/CouchDrumsCore/Surfaces.swift) uses eight learned coefficients over autocorrelation, decay and band distances with and without normalization by within-guide variance. It combines visual and acoustic evidence only for separated guides. The earlier contour and fallback classifiers remain. Direct contacts, visual chords and speaker-contaminated attacks keep their protections. The audio callback does no model fitting or inference.
* **Keep the R8 detector.** An exploratory logistic filter trained on 64 training takes could suppress some spurious crossings in familiar views. At a candidate cutoff that rejected 13 off-time fixed-set events, it would also suppress 14 of 229 early couch crossings. That screen used nearest labels and a prefix-only check, outside the formal one-to-one score. The filter was discarded before freezing. Dense strikes and flams remain in scope. Continuous cymbal rolls were excluded.

[Training](train_impacts.py) used 429 manually marked contact points from 448 opportunities on 112 separate recordings. Nineteen unclear points were omitted. Four temporal offsets yielded 1,716 examples before horizontal flips. The acoustic fit used 1,118 later queries in 75 eligible training takes. The [weight file](../Sources/CouchDrumsCore/ImpactWeights.swift) is about 41 KiB of Swift source. Retraining reproduced it byte for byte and [the timbre script](train_timbre.py) reproduced the eight coefficients. The experiments compare complete engines. They do not isolate the contribution of the network from the accompanying guide and ranking changes.

## Freeze, checks and evidence

1. `a542c0a` reserved all stems, guide opportunities and play intervals from the published text index. The [partition notes and source credit](r9/README.md) describe the deterministic selection. Training and test stems exclude the earlier screening and media lists. All 150 distinct training, fixed and fresh stems were checked. Compressed ZIP ranges were staged under ignored build storage before the freeze. No fresh audio or video had been decompressed or viewed.
2. `17657fc` froze the [candidate, weights, paired replay, metrics and gate](ROUND-9-PROTOCOL.md). R7 `1044d44` and R8 `10d4d01` used their original core and detector sources with the same measurement harness. Every archived field in 320 R7 and 448 R8 guided rows matched, including the original synthetic controls.
3. `0e95122` froze the [32 rectangles](r9/blind.json) and [guide hashes](r9/guide.sha256). Only the 256 declared guide frames were viewed to place the boxes. The WAVs and play evaluation followed this commit. All 16 recordings are now spent. No replacements, fitted timing offsets, post-opening threshold changes or dropped failures. [Play hashes](r9/play.sha256) and [training hashes](r9/train.sha256) complement the older manifests. All 485 file checks passed, including repeated guide entries.
4. The gate checked **4,848 scene rows and 56 fixture rows**. A second full replay reproduced all nine scene CSVs, pooled statistics, paired intervals and gate output byte for byte. In all four couch and Starter files, only processing-time columns varied. Vision failed 124 fresh and 36 synthetic cases. Assistance failed 124 fresh and 24 synthetic cases. One failure suffices to block release. The additional [paired bootstrap and pooled tables](round9_summary.py) summarize the frozen counts and have no effect on selection or gating.

| Native engine | Fixed validation | Fresh test | Synthetic controls |
| --- | --- | --- | --- |
| R7 | [880 rows](r9/r7-fixed.csv) | [640 rows](r9/r7-blind.csv) | [96 rows](r9/r7-control.csv) |
| R8 | [880 rows](r9/r8-fixed.csv) | [640 rows](r9/r8-blind.csv) | [96 rows](r9/r8-control.csv) |
| R9 | [880 rows](r9/r9-fixed.csv) | [640 rows](r9/r9-blind.csv) | [96 rows](r9/r9-control.csv) |

**Verification.** SwiftPM passed 81 tests in Debug and Release, including role and order invariance, convolution parity against NumPy, motion history resets, and assisted routing protections. All 16 Python tests passed. Both Release bundles were rebuilt in `build/Release/`. [Bundle checks](r9/bundles.txt) verified the ad hoc arm64 Mac app, both simulator slices and shared tracker symbols. The 13 offscreen SwiftUI renders under `build/screenshots/r9-*.png` include both Starter layouts. No media or raw recordings are tracked.

On the 60 fps couch replay at 320 × 150, guided nine-zone frame processing took 0.31 ms median and 0.61 ms p95 at 64 frames and zero lag. The worst p95 over the guided Couch sweep was 0.69 ms against a 16.67 ms frame budget. These are Release processing times on the arm64 Mac. Capture, display, actual phone throughput and physical strike-to-sound latency remain unverified in this round. The iOS build targets Simulator.

## Next experiment

Record calibrated, synchronized multi-limb strikes in several separate rooms with original microphone audio and visible contact points. Include repeated fast singles, deliberate close double hits, overlapping hand and foot impacts, and quiet handling or rebound noise. Hold out entire rooms. Separate material labels from physical targets and score both point error and final zone error. The present tests show why this matters. Even at zero camera lag nearly all missed fresh notes are mistargeted, while spurious crossings independently cap precision. The edited couch and single-stick corpus cannot validate acoustic separation of simultaneous live impacts.
