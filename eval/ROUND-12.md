# Couch Drums · Round 12

**Keep the tracker change for playtesting. Release remains blocked.** At 50 ms of added camera delay the same 172 mic crossings produced **134 correct notes, up from 87**. The weakest of the four fixed-delay scores rose from 87 to 131 out of 210. At zero delay R12 gained 21 correct notes without losing any previously correct assignments. Simultaneous strokes remain unreliable, particularly with a late camera. The indoor detector still plays loud scrapes.

## Paired dense replay

The control is the R11 squash `8b5d78b5c7271b2e5e754ea76daf6441a8de9a79`. The archived engine reproduced the [R11 scores](r11/r11-couch.csv) in every field apart from processing times. The second pass shared only [Sweep.swift](../Sources/DrumsEval/Sweep.swift) for assignment logging and a variable arrival schedule. Neither the scoring algorithm nor the calibration procedure changed.

The local edited clip (SHA-256 `5fec442a24616687e09dd04eb81ab67f0ebba35ce8379ef0f754567d689a322e`) has 210 validation notes at 184 times, including 22 pairs and two triples. Both engines use 320 × 150 luma at 60 Hz, 48 kHz mono onsets, 64-frame input, a 16 ms guard and zero look-ahead. Six isolated single strikes per zone come only from the 314-note development prefix. Seven pads completed six taps. The two remaining pads received zero and three. Both stay in scoring. The guide retains the R11 level floor, with all timbre profiles discarded before vision-only routing. Match once within ±35 ms at the input crossing. Playback correct counts agree.

Each arrow compares [R11](r12/r11-couch.csv) → [R12](r12/r12-couch.csv). Precision divides correct assignments by emissions, recall by 210. Unmatched counts emissions left over after timing assignment. A timed wrong zone is a separate error.

| Added lag | Correct | Emitted | Zoned precision % | Zoned recall % | Zoned F1 % | Unmatched | Timed wrong zone | Complete / 24 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 ms | 150 → 171 | 189 → 195 | 79.4 → 87.7 | 71.4 → 81.4 | 75.2 → 84.4 | 9 → 12 | 30 → 12 | 7 → 9 |
| 30 ms | 104 → 143 | 186 → 196 | 55.9 → 73.0 | 49.5 → 68.1 | 52.5 → 70.4 | 7 → 15 | 75 → 38 | 4 → 6 |
| 50 ms | 87 → 134 | 181 → 184 | 48.1 → 72.8 | 41.4 → 63.8 | 44.5 → 68.0 | 8 → 11 | 86 → 39 | 0 → 0 |
| 80 ms | 124 → 131 | 194 → 190 | 63.9 → 68.9 | 59.0 → 62.4 | 61.4 → 65.5 | 19 → 18 | 51 → 41 | 0 → 0 |

**Tradeoff.** Both matched 172/184 impact groups with no extra mic crossings at every delay. Extra voices increased most at 30 ms. The [paired assignments](r12/changes.csv) show 21 gains and zero losses at 0 ms, 43 and four at 30 ms, 62 and 15 at 50 ms, and 16 and nine at 80 ms. At 80 ms floor tom fell from 4/10 to 1/10. Neither engine got the lone crash 1 right. Timing matches can span nearby reference groups, so changing voice count can change the note-level loss breakdown even at identical onset counts.

**Changing delivery delay.** Each standard row learns its own guide at that same lag. To check a less favorable case, I fixed the guide at 55 ms and varied frame delivery during replay from 30 to 80 ms in a 1.3 s sine cycle, preserving arrival order. The tracker sees only the delivered frames and their ages. [R11](r12/r11-varying.csv) → [R12](r12/r12-varying.csv) went from 83/181 to 117/179 correct/emitted, 45.9% → 65.4% precision and 39.5% → 55.7% recall. Both completed zero chords. The 55 column in the ledgers identifies this run.

## Why the tracker struggled

The [camera path](../Sources/CouchDrumsCore/Vision.swift) first finds compact tips and a regional fallback. In busy scenes it compares guided patches. The C mixer already accepts three simultaneous routes. The missing decisions happen before rendering.

* **The approach was already in memory.** R11 stored current motion and a 52 ms exponential average in each [scene vector](../Sources/CouchDrumsCore/SceneMotion.swift), but the local filter used only the current energy, signed flow and signed brightness change. A late picture can catch the pause between lift and descent. In a diagnostic reconstruction from the R11 camera vectors at 56 matched right-kick times, median local score was 0.72 / 0.62 / 0.10 / 0.58 at the four delays. This is consistent with weak movement near the reversal. Right-kick recall at 50 ms rose from 16/58 to 48/58, and left kick from 25/39 to 37/39.
* **A partially learned kit could skip the entire comparison.** If regional motion favored any untrained pad, R11 returned that guess before evaluating the learned pads. The untrained crash 1 received 12 / 26 / 16 / 8 predictions, all wrong. R12 preserves a distinct untrained tip and weak or ambiguous regional fallbacks. A strong guided patch with scene support can now beat an untrained regional guess. Untrained pads can still play.
* **The 17 incomplete zero-delay chords had several causes.** In the [exact assignment ledger](r12/chords.csv), one pair lacked a crossing at 51.267 s. Thirteen pairs and two triples received just one voice. One more pair received two voices, with a right kick in the snare slot at 49.400 s. All seven completions were hi-hat plus right kick. The simultaneous snare was particularly weak. In the R11 reconstruction all 19 missing or misrouted target voices on the 23 reached chords had local scores below the 0.40 secondary threshold. A global threshold reduction would also promote movements over unrelated pads.

## What changed

The tracker now learns two contrasting filters from the same six-tap profiles. Both compare a patch with movement at the same position during other pads' prompts. The instantaneous filter uses change magnitude and directional flow. It ignores the polarity of the brightness change. A second filter includes signed brightness change and preceding motion. It subtracts the current frame's nominal 60 Hz contribution from the exponential average on both sides of the comparison and doubles the residual to compensate for smoothing. This approximation fades toward 30 Hz, where the contact heatmap and global template still dominate.

The primary rank blends toward the longer filter over the first 33 ms of camera age. An additional voice requires fresh local evidence, scaled against the guide's motion level, with a higher bar as frames age. History alone cannot supply that voice. A gap between polygon projections along the line joining their centers now establishes separation. This admits adjacent desk pads whose enclosing circles overlap. It remains conservative for irregular outlines. Distinct guide templates are still required. R12 recovered the pair at 42.783 s and the previously missing snare at 53.050 s. Neither triple completed.

All work stays on the camera side. There is no added wait, new profile format, model download or callback work. R11 guides still work. The changes depend on measured motion, timing and geometry. They do not special-case any zone, limb, sound, scene or label. The comparisons measure the combined change. The clip and its development and validation traces informed design, so these are regression results on familiar material. Four delays of one performance do not establish generalization. CPU timings in the CSVs include concurrent builds and tests and should not be used to estimate a speedup or device latency.

## Continuous indoor controls

The [Round 11 protocol](ROUND-11-PROTOCOL.md) is unchanged. The same [runner](round11.py) verifies all 45 source digests. Warm up from sample zero, learn only from the guide prefix and score every note from the end of the last prompt to mic EOF. Include silence, scratches, unclassified events and tails. Use the same reviewed references, 96 kHz left channel, 30000/1001 fps, 64 frames, zero added lag and zero look-ahead. Assisted uses a 5 ms signature. All 30 targets completed the guide.

| Full post-guide set | Engine | Timed / targets | Unmatched | Vision correct / emitted · P/R % | Assisted correct / emitted · P/R % |
|---|---|---:|---:|---:|---:|
| 9 original | [R11](r12/r11-all.csv) | 87/90 | 67 | 76/154 · 49.4 / 84.4 | 78/154 · 50.6 / 86.7 |
| | [R12](r12/r12-all.csv) | 87/90 | 67 | 76/154 · 49.4 / 84.4 | 78/154 · 50.6 / 86.7 |
| 6 confirmation | [R11](r12/r11-confirm.csv) | 147/152 | 64 | 124/211 · 58.8 / 81.6 | 130/211 · 61.6 / 85.5 |
| | [R12](r12/r12-confirm.csv) | 147/152 | 64 | 124/211 · 58.8 / 81.6 | 130/211 · 61.6 / 85.5 |

All 730 full-span note records across the two modes matched by time, zone and velocity. Both pairs of CSVs were byte-identical, including the separate demo excerpts. These takes have no chords. They check the low-frame-rate path and cannot validate simultaneous play. Indoor footage and adapted annotations credit Owens et al., [Visually Indicated Sounds, Greatest Hits](r9/README.md), CC BY 4.0.

## Architectural review and next check

* Both apps use Studio → LiveAnalyzer → MotionTracker. Replay calls the same tracker and applies a delivery deadline at each crossing. Live publication goes through the main queue before the mixer sees the new scene. Simulated delivery omits that queue's wait. Instrument actual frame availability in a future recorded session before drawing latency conclusions.
* DrumDSP separates onset detection, route publication and rendering. Changing the guard cannot recover the other hand on a shared onset. The first catch of a scrape can resemble a strike until its noisy tail arrives. I left the detector, speaker rejection, kits and UI unchanged.
* ContactForest and MotionWeights still serve the boosted model. ForecastWeights and LimbWeights still serve selectable historical models and evaluator controls. Removing them would break those paths. A later cleanup could isolate historical controls in an evaluation target.
* The next useful check is a new room with a fixed guide, alternating singles and pairs, deliberate scrapes, and hand-labelled contacts. Check extra voices on fast singles as carefully as completed pairs. No live capture, speaker test, audible latency probe or physical device test was performed.

## Verification and reproduction

All 92 Swift tests passed in Debug and Release, including the existing role, order and live/replay checks. The new [scene tests](../Tests/CouchDrumsCoreTests/SceneTests.swift) cover motion at a pause, a camera gap, partial calibration, adjacent and overlapping polygons, weak secondaries and a contrast reversal. The two Release evaluators produced byte-identical output across all 96 rows of `scenes control`. All 28 Python tests passed, including [the paired evidence checks](test_round12.py). Both Release apps built. The [bundle check](r12/bundles.txt) verified the ad hoc Mac signature and inspected arm64 macOS, both iOS Simulator slices and the evaluator. The UI did not change.

From the repository root with the local fixture, original Greatest Hits files and the R11 prerequisites, run the [paired driver](round12.py). It archives the R11 sources under ignored storage and overlays the shared sweep diagnostics. The chord ledger uses native assignments in reference order, with a dash for a missing voice. All media and working traces remain outside Git.

```sh
python3 eval/round12.py
build/r12/r11/.build/release/couch-drums-eval scenes control > build/r12/r11-control.csv
.build/release/couch-drums-eval scenes control > build/r12/r12-control.csv
cmp build/r12/r11-control.csv build/r12/r12-control.csv
swift test --parallel --num-workers 5
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
python3 eval/check_bundles.py
```
