# Couch Drums · Round 8

**Release blocked.** [182 of 224 cases failed](r8/gate.txt), including 122 of 128 fresh cases and 60 of 96 synthetic cases. Both apps recovered much of the missing onset timing on the couch. Routing simultaneous strokes, separating gestures in unfamiliar views and tracking soft rolls under a ringing cymbal remain unresolved.

* **Dense couch, 64 frames, zero lag.** The detector matched 172 of 184 impact groups with no extras, up from 101. Cold vision got 110 of 210 notes right. Six-tap vision got 132 right and completed 3 of 24 chords. No acoustic features chose a couch zone.
* **Eight new takes, 64 frames, zero lag.** Guided vision scored 58.7% precision and 69.7% recall. Opt-in acoustics reached 61.0% and 72.3%. The gain came from one take and a second take regressed.
* **Irregular synthetic chords at 80 ms.** Vision completed 19 of 48 and assisted completed 38, up from 11 in both Round 7 modes. The real two-mallet stress test exposed much worse timing on continuous cymbal rolls.

## What was frozen

Local commit `302eacf` fixed the [candidate and protocol](ROUND-8-PROTOCOL.md) before fetching the fresh movies or audio. The published text index supplied material labels and timing ranges. Commit `56798f9` added only the [guide rectangles](r8/scenes.json) and [24 hashes](r8/media.sha256) before scoring. I placed the rectangles from the 128 declared guide frames. No scene was replaced. These eight takes are now spent, alongside all 14 Round 7 takes. All media and screenshots stay outside Git.

The first run covers 896 scene rows and 16 couch rows. A separate full run of `scripts/release-check.sh` reproduced all 896 rows and the gate output byte for byte. Only processing-time columns varied in the couch tables. The same crossing list feeds controls, vision and assisted routing at each quantum. Vision uses the mic for onset timing and output velocity only. Assisted mode may inspect the first 5 ms of an attack. The score uses onset time, so it excludes capture and control-queue delay. Every table uses zero look-ahead and ±35 ms matching without replacement. **P / R** means correct time and zone divided by emitted / reference notes, respectively. Macro averages recall across supported scene–target pairs. Minimum includes the smallest target. “Out” counts all emitted notes, including extras.

## Dense couch validation

The local edited clip has 210 validation notes, 184 times and 24 chords. It has no separate guided take. The [guide adapter](../Sources/DrumsEval/Sweep.swift) uses only detected, labelled single strokes in the earlier 314-note development prefix as surrogate prompts. This gives cleaner target alignment than a live prompt and uses familiar footage. Six accepted examples more than 200 ms apart were available on seven zones. Crash 1 had zero and Crash 2 had three. Neither was filled from validation. All labels stayed in the denominator. The calibrated replay discarded sound profiles and supplied no samples or velocities to training. The clip’s produced soundtrack rules out a meaningful assisted comparison.

[Cold 64](r8/fixture.csv) · [Guided 64](r8/guided.csv) · [Cold 32](r8/fixture-32.csv) · [Guided 32](r8/guided-32.csv)

| Frames | Lag | Cold P / R | Correct / out | Cold chords | Guided vision P / R | Correct / out | Guided chords |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 62.9% / 52.4% | 110 / 175 | 0 / 24 | 62.3% / 62.9% | 132 / 212 | 3 / 24 |
| 64 | 30 ms | 30.1% / 25.2% | 53 / 176 | 0 / 24 | 46.6% / 45.2% | 95 / 204 | 5 / 24 |
| 64 | 50 ms | 23.2% / 19.5% | 41 / 177 | 0 / 24 | 55.2% / 51.0% | 107 / 194 | 3 / 24 |
| 64 | 80 ms | 23.3% / 19.0% | 40 / 172 | 0 / 24 | 49.3% / 47.1% | 99 / 201 | 1 / 24 |
| 32 | 0 ms | 63.6% / 53.3% | 112 / 176 | 0 / 24 | 62.3% / 62.9% | 132 / 212 | 3 / 24 |
| 32 | 30 ms | 30.7% / 25.7% | 54 / 176 | 0 / 24 | 46.6% / 45.7% | 96 / 206 | 5 / 24 |
| 32 | 50 ms | 23.0% / 19.5% | 41 / 178 | 0 / 24 | 55.4% / 51.4% | 108 / 195 | 3 / 24 |
| 32 | 80 ms | 22.5% / 18.6% | 39 / 173 | 0 / 24 | 48.8% / 46.7% | 98 / 201 | 1 / 24 |

At 64 frames and zero lag, [Round 7](ROUND-7.md#couch-validation) emitted 103 notes from 101 mic crossings and got 64 right. Round 8 cold recovered 46 correct notes. Calibration added another 22 correct notes but also emitted 37 more voices. It found only 6 of 40 snares, up from zero cold. No three-note chord was complete at any lag. Cold recall still collapses at 80 ms.

### When the second hit disappears

The [post-run timing audit](diagnose_dense.py) compiles both committed C detectors against the same mono downmix. It groups the later impact by elapsed time since the preceding distinct reference time. The 60 fps labels are quantized and the matching tolerance can exceed a short gap. Treat this as a difficulty breakdown, with no claim of sample-accurate flam labels. [Raw counts](r8/dense.csv)

| Preceding gap | Groups | R7 64 matched | R8 64 matched | R7 32 matched | R8 32 matched |
| --- | ---: | ---: | ---: | ---: | ---: |
| Under 55 ms | 10 | 0 | 2 | 0 | 1 |
| 55 to <90 ms | 43 | 11 | 39 | 14 | 41 |
| 90 to <150 ms | 116 | 75 | 116 | 75 | 116 |
| 150 ms or more | 15 | 15 | 15 | 14 | 15 |
| All | 184 | 101 | 172 | 103 | 173 |

The new default minimum interval is 16 ms from the threshold sample. Inside 60 ms a renewed energy step or steep high-frequency rise must also clear the decaying peak. A separate strong-attack path admits hits above ringing tails while weak signals keep the stricter noise test. The main recovery is at 55–150 ms. Only two of the ten closest follow-ups matched at 64 frames. The isolated 20, 26 and 34 ms impulse test is easier than the recording.

On [bins](r8/bins.txt) both revisions found 79 of 82 contacts and emitted six extras at 64 frames, or 92.9% onset precision. The [event audit](r8/bins.csv) preserves individual offsets. General false-trigger resistance is still limited. On the seven old test takes at 64 frames, crossings rose from 261 to 267. On the eight new ones, 36 of 222 crossings were unmatched.

## Fresh Greatest Hits takes

The [eight-take replay](r8/fresh.csv) uses Andrew Owens and colleagues’ [Visually Indicated Sounds](https://andrewowens.com/vis/) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Original 96 kHz WAVs supplied the left channel. The published hits define two material targets per view, so the same material can appear in different positions. All 16 guides completed at both buffer sizes. All 188 later strikes count. Scenes may share a performer, location or recording day. Timing precision covers the selected windows only.

The detector matched 186 groups at each quantum, with 222 crossings at 64 frames and 223 at 32. At 64 frames and zero lag cold geometry got 111 notes right, guided vision got 131, and assisted got 136.

| Frames | Lag | Vision P / R | Correct / out | Macro / min | Assisted P / R | Correct / out | Macro / min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 58.7% / 69.7% | 131 / 223 | 72.7% / 0.0% | 61.0% / 72.3% | 136 / 223 | 76.8% / 18.2% |
| 64 | 30 ms | 59.5% / 70.2% | 132 / 222 | 67.4% / 0.0% | 62.2% / 73.4% | 138 / 222 | 77.7% / 18.2% |
| 64 | 50 ms | 57.2% / 67.6% | 127 / 222 | 59.4% / 0.0% | 60.4% / 71.3% | 134 / 222 | 75.2% / 18.2% |
| 64 | 80 ms | 58.6% / 69.1% | 130 / 222 | 63.5% / 0.0% | 61.3% / 72.3% | 136 / 222 | 76.2% / 18.2% |
| 32 | 0 ms | 59.4% / 70.7% | 133 / 224 | 74.5% / 0.0% | 62.1% / 73.9% | 139 / 224 | 79.7% / 18.2% |
| 32 | 30 ms | 59.2% / 70.2% | 132 / 223 | 67.4% / 0.0% | 62.8% / 74.5% | 140 / 223 | 79.7% / 18.2% |
| 32 | 50 ms | 56.5% / 67.0% | 126 / 223 | 58.9% / 0.0% | 60.5% / 71.8% | 135 / 223 | 76.5% / 18.2% |
| 32 | 80 ms | 57.4% / 68.1% | 128 / 223 | 62.1% / 0.0% | 61.4% / 72.9% | 137 / 223 | 77.5% / 18.2% |

### Where acoustics helped

At 64 frames and zero lag the difference was concentrated in two takes. In `alcove` vision missed all eight wood notes. Acoustic assistance recovered seven net notes. In `wall` it lost two net notes despite the separation check. A guide can measure repeatability while still missing changes in later play. The single drywall note in `alcove` and two metal notes in `fabric` make the macro and minimum sensitive to individual errors.

| Take | Reference | Mic matches / triggers | Cold correct | Vision correct | Assisted correct | Vision by target |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| timber | 64 | 64 / 69 | 35 | 47 | 47 | wood 23/27, dirt 24/37 |
| wall | 21 | 21 / 26 | 10 | 10 | 8 | metal 0/11, drywall 10/10 |
| leaves | 38 | 36 / 50 | 27 | 26 | 26 | wood 7/9, leaf 19/29 |
| trail | 14 | 14 / 18 | 12 | 12 | 12 | wood 4/6, dirt 8/8 |
| boulder | 16 | 16 / 21 | 9 | 11 | 11 | rock 2/7, dirt 9/9 |
| panel | 12 | 12 / 14 | 12 | 11 | 11 | drywall 5/6, metal 6/6 |
| alcove | 9 | 9 / 9 | 1 | 1 | 8 | wood 0/8, drywall 1/1 |
| fabric | 14 | 14 / 15 | 5 | 13 | 13 | cloth 11/12, metal 2/2 |

## Motion resolution and prior views

[SceneMotion](../Sources/CouchDrumsCore/SceneMotion.swift) uses 40 × 24 movement cells, signed normal flow at higher frame rates, short and long history, and a local patch check before adding a second or third independent template. [Sparse tracking](../Sources/CouchDrumsCore/LimbTracking.swift) separates connected components in two dimensions, preserving vertically aligned tips. Names, assigned instruments and zone order do not decide automatic vision routes. There is no per-recording model.

**The richer map did not improve fresh transfer.** After archiving the frozen run I built an [isolated comparison](compare_grid.py) from `302eacf`, substituting only the old `SceneMotion` implementation from `1044d44`. This compares the entire map and template decision, including the additional voice logic. Detector, prompts, accepted counts, connectivity and control rows stayed the same. The [old map](r8/grid20.csv) won all eight fresh comparisons. On the dense couch clip the new map recovered 64 more correct notes at zero lag and added 37 emitted voices. See the old-map couch runs at [64 frames](r8/grid20-guided.csv) and [32 frames](r8/grid20-guided-32.csv). This is a post-run diagnostic on spent data. The committed candidate and first scores are unchanged.

| Frames | Lag | Fresh 20 × 12 correct | Fresh 40 × 24 correct | Couch 20 × 12 correct / out | Couch 40 × 24 correct / out | Couch chords old → new |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 135 | 131 | 68 / 175 | 132 / 212 | 0 → 3 |
| 64 | 30 ms | 133 | 132 | 57 / 176 | 95 / 204 | 0 → 5 |
| 64 | 50 ms | 133 | 127 | 58 / 177 | 107 / 194 | 0 → 3 |
| 64 | 80 ms | 133 | 130 | 51 / 172 | 99 / 201 | 0 → 1 |
| 32 | 0 ms | 135 | 133 | 66 / 176 | 132 / 212 | 0 → 3 |
| 32 | 30 ms | 134 | 132 | 56 / 176 | 96 / 206 | 0 → 5 |
| 32 | 50 ms | 129 | 126 | 57 / 178 | 108 / 195 | 0 → 3 |
| 32 | 80 ms | 130 | 128 | 50 / 173 | 98 / 201 | 0 → 1 |

### Round 7 scenes, previously evaluated

The [old test split](r8/sealed.csv) contains 236 strikes. At 64 frames and zero lag guided vision went from 186/261 to 188/267 correct/emitted. The higher output count lowered precision. On `shelf`, correct notes increased from 28 to 32 of 47. On `log`, they stayed at 21 of 31. At 80 ms, both rounds got 161 notes correct overall. These views informed development.

| Frames | Lag | Vision P / R | Correct / out | Macro / min | Assisted P / R | Correct / out | Macro / min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 70.4% / 79.7% | 188 / 267 | 80.9% / 44.4% | 71.2% / 80.5% | 190 / 267 | 81.5% / 25.0% |
| 64 | 30 ms | 66.3% / 75.0% | 177 / 267 | 76.6% / 44.4% | 69.3% / 78.4% | 185 / 267 | 79.7% / 25.0% |
| 64 | 50 ms | 64.3% / 73.3% | 173 / 269 | 73.7% / 44.4% | 66.5% / 75.8% | 179 / 269 | 76.3% / 25.0% |
| 64 | 80 ms | 59.6% / 68.2% | 161 / 270 | 68.8% / 14.3% | 66.3% / 75.8% | 179 / 270 | 76.9% / 37.5% |
| 32 | 0 ms | 69.5% / 77.1% | 182 / 262 | 78.5% / 44.4% | 70.2% / 78.0% | 184 / 262 | 79.1% / 25.0% |
| 32 | 30 ms | 66.4% / 73.7% | 174 / 262 | 75.4% / 44.4% | 69.5% / 77.1% | 182 / 262 | 78.5% / 25.0% |
| 32 | 50 ms | 65.0% / 72.5% | 171 / 263 | 73.4% / 44.4% | 67.3% / 75.0% | 177 / 263 | 76.0% / 25.0% |
| 32 | 80 ms | 59.2% / 66.5% | 157 / 265 | 67.2% / 14.3% | 66.0% / 74.2% | 175 / 265 | 75.5% / 37.5% |

The [seven earlier development takes](r8/dev.csv) contain 280 notes. On this set, guided vision and assisted routing at 64 frames got 224 and 236 notes right at zero lag, versus 212 and 225 in Round 7.

| Frames | Lag | Vision P / R | Correct / out | Macro / min | Assisted P / R | Correct / out | Macro / min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 73.2% / 80.0% | 224 / 306 | 79.8% / 50.0% | 77.1% / 84.3% | 236 / 306 | 84.1% / 50.0% |
| 64 | 30 ms | 67.6% / 73.9% | 207 / 306 | 75.5% / 18.5% | 71.2% / 77.9% | 218 / 306 | 79.2% / 18.5% |
| 64 | 50 ms | 65.9% / 71.8% | 201 / 305 | 73.0% / 11.1% | 70.2% / 76.4% | 214 / 305 | 77.8% / 11.1% |
| 64 | 80 ms | 63.9% / 69.6% | 195 / 305 | 70.2% / 14.8% | 68.2% / 74.3% | 208 / 305 | 75.2% / 14.8% |
| 32 | 0 ms | 71.7% / 79.6% | 223 / 311 | 79.8% / 43.8% | 75.6% / 83.9% | 235 / 311 | 84.1% / 43.8% |
| 32 | 30 ms | 65.9% / 73.2% | 205 / 311 | 75.3% / 18.5% | 69.5% / 77.1% | 216 / 311 | 79.0% / 18.5% |
| 32 | 50 ms | 64.2% / 71.1% | 199 / 310 | 72.7% / 11.1% | 68.4% / 75.7% | 212 / 310 | 77.5% / 11.1% |
| 32 | 80 ms | 61.9% / 68.6% | 192 / 310 | 69.5% / 14.8% | 66.1% / 73.2% | 205 / 310 | 74.5% / 14.8% |

## Synthetic rolls and chords

[Three regular and three irregular performances](r8/synthetic.csv) each have a separate six-tap guide per zone. Each family contains 192 notes. The irregular family has 48 two-voice chords. The repeatable generated attack shapes and delayed speaker return make acoustic matching much easier than in a real room. Some short gestures begin after the last camera frame available at 80 ms.

| Frames | Lag | Regular vision P / R | Regular assisted P / R | Irregular vision P / R | Irregular assisted P / R | Vision chords | Assisted chords |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 64 | 0 ms | 99.5% / 99.5% | 99.5% / 99.5% | 100.0% / 100.0% | 100.0% / 100.0% | 48 / 48 | 48 / 48 |
| 64 | 30 ms | 87.0% / 87.0% | 91.7% / 91.7% | 80.8% / 74.5% | 96.8% / 93.8% | 33 / 48 | 42 / 48 |
| 64 | 50 ms | 83.8% / 83.3% | 85.9% / 85.4% | 65.1% / 59.4% | 90.6% / 90.1% | 24 / 48 | 40 / 48 |
| 64 | 80 ms | 75.5% / 77.1% | 76.0% / 77.6% | 60.6% / 59.4% | 77.3% / 83.3% | 19 / 48 | 38 / 48 |
| 32 | 0 ms | 99.5% / 99.0% | 99.5% / 99.0% | 100.0% / 100.0% | 100.0% / 100.0% | 48 / 48 | 48 / 48 |
| 32 | 30 ms | 87.4% / 87.0% | 92.7% / 92.2% | 80.8% / 74.5% | 97.3% / 94.3% | 33 / 48 | 42 / 48 |
| 32 | 50 ms | 84.2% / 83.3% | 85.8% / 84.9% | 65.1% / 59.4% | 91.7% / 91.7% | 24 / 48 | 41 / 48 |
| 32 | 80 ms | 75.9% / 77.1% | 75.9% / 77.1% | 60.6% / 59.4% | 77.9% / 84.4% | 19 / 48 | 39 / 48 |

At 64 frames and 80 ms, assisted irregular play produced 207 notes for 192 labels. The higher chord count carries extra voices. Both modes recovered all 48 irregular chords at zero lag.

## Real two-mallet rolls

The University of Oslo fourMs Lab [cymbal recordings](https://zenodo.org/records/21360429) and [200 Hz motion capture](https://zenodo.org/records/21710617) are by Alexander Refsum Jensenius, Rolf Inge Godøy, Arve Voldsund and Bjørn Arne Løken under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The videos show a percussionist playing a suspended cymbal with two mallets. The [diagnostic](oslo_rolls.py) uses original 44.1 kHz mono recordings and alternating optical low points as approximate contacts. These are four exercises on one ringing instrument, with no multi-zone truth. The video established the type of play. The camera tracker did not supply reference times.

[Source hashes](r8/oslo.sha256) · [Timing and alignment sensitivity](r8/oslo.csv)

| Exercise | Optical contacts | 64 matched / fired | 32 matched / fired |
| --- | ---: | ---: | ---: |
| center, strong | 54 | 1 / 1 | 2 / 2 |
| edge, strong | 42 | 1 / 2 | 3 / 4 |
| center, soft | 48 | 0 / 0 | 0 / 0 |
| edge, soft | 37 | 1 / 1 | 1 / 1 |
| Total | 181 | 3 / 4 | 6 / 7 |

Continuous ringing masks individual attacks. The detector fired only four or seven times across 16.4 seconds of rolls. Moving the +170 ms alignment by ±20 ms yields 2–4 matches at 64 frames and 4–6 at 32. Offsets on eight independent single strokes ranged from 142 to 214 ms. The low onset count alone rules out good roll recall on this material. A high match fraction among so few events would be misleading.

## Setup and speaker return

**Learn zones** is available above the live camera and after the first-run clap and speaker checks. Both apps highlight one target, count six taps, then offer retry or progression. Setup advice flags overlapping centers, weak or inconsistent movement, similar motion templates and similar-sounding surfaces. The contrast advice is a remedy for weak motion evidence, without an independent light measurement. Relearn pre-Round 8 profiles. Imported setups clear profiles and consent.

[Surface audio](../Sources/CouchDrumsCore/Surfaces.swift) remains opt-in. Each feature family must separate guide means relative to measured within-zone variance. A two-voice fit also requires complete, stable contour guides and a margin over competing matches. Direct contacts and existing chords remain intact. When the delayed speaker bound reaches 40% of the five-millisecond peak, the classifier keeps the visual route.

The [callback loopback test](../Tests/CouchDrumsCoreTests/SurfaceTests.swift) feeds the app’s actual stereo kit output back at 7% per channel after 640 samples, including subsequent voices. The return exceeded threshold. At both quanta the app produced one manual voice, correctly routed the overlapping independent impact from the wrong camera focus to the learned target, and added no mic retriggers or drops. This models one delay and gain. It does not establish robustness to moving speakers, reverberation or a physical iPhone.

## AUHAL and verification

[All probe attempts](r8/audio.txt) used built-in Mac devices at 48 kHz. Only one of four Round 8 32-frame trials passed the 12-of-12 timing check. It measured **3.544 ms median scheduling**, 3.545 ms p95, 49.690 ms estimated total and zero queue drops. The return peak was 47.597 ms. The median enqueue-to-scheduling interval was 0.191 ms. The other three 32-frame trials, both 64-frame trials and both same-session Round 7 controls had missing or off-time responses. All restored 512-frame buffers. Round 7 previously measured 3.79–3.93 ms versus roughly 3.38 ms in earlier builds. The callback wait varied across runs. I left AUHAL unchanged and cannot attribute the smaller valid median to a code optimization.

* Both Debug and Release passed 78 Swift tests, including role invariance, stacked tips, independent triple motion, fast flams, custom guards and kit loopback. Eleven Python tests passed.
* Both Release app builds succeeded. [Bundle checks](r8/bundles.txt) verified the Mac signature, simulator architectures and shared tracker symbols. Xcode reported CoreDevice and CoreSimulator compatibility warnings. No iOS device or simulator launch was verified.
* `bash scripts/render.sh` rendered 11 SwiftUI previews to ignored `build/screenshots/r8-*.png`, including `r8-mac-guide.png` and `r8-ios-guide.png`. These are offscreen renders of shared SwiftUI views on macOS. The desktop settings preview retains the renderer’s [Round 6 timing example](r6/audio.txt).

See the [protocol](ROUND-8-PROTOCOL.md) for reproduction. The additional diagnostic commands are `python3 eval/diagnose_dense.py` and `python3 eval/compare_grid.py`. Run `python3 eval/release.py --round8` to verify the archive. The nonzero gate result is expected.

## Next checkpoint

Keep the recovered medium-gap timing as a control. Test very close unequal-strength attacks and sustained ringing with independent contact labels. Compare the coarse and fine motion maps on new views before treating higher resolution as a gain. Prioritize a genuinely prompted two-stick multi-surface recording with isolated room audio, independent contact truth and a measured speaker return. The current real benchmarks each miss at least one of those conditions.
