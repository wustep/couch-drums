# Couch Drums · Round 10

**Pause offline tuning. Release remains blocked.** A 44,144-parameter contact model recovered seven more correctly routed vision notes than R9 on the nine new indoor takes. The assisted gain was one note. On 11 familiar indoor takes R10 lost one and four notes respectively. The new test contains only 43 strikes, no chords, and six plausible gaps in the reference. Stephen's real-room recordings can answer questions this archive can't.

## What was frozen

| Local commit | Decision made before the next step |
| --- | --- |
| `a68f85c` | [Eligibility, sampling and scoring](ROUND-10-PROTOCOL.md), and the [entire unseen candidate list](r10/candidates.json) from the text index |
| `fa95764` | [R9 visual audit](r10/audit.csv), [38 guide decisions](r10/old-screen.csv), [11 familiar takes](r10/home.json) and the common measurement code |
| `5280681` | Native model, weights, acoustic coefficients, thresholds, training, paired runner and summary, before fresh guide inspection |
| `7c60b4a` | [All 18 guide decisions](r10/guide-screen.csv), [guide hashes](r10/guide.sha256) and [nine sets of rectangles and intervals](r10/indoor.json), before extracting fresh WAVs, reviewing play or running inference |
| `feefdeb` | [Play hashes](r10/play.sha256), all paired scores and an Intel-only SDK compatibility fix. The frozen arm64 path and 87,936 weight bytes are unchanged. |

The 22 fixed and 16 spent R9 takes were already familiar. The 11-take subset is diagnostic. New candidates came from all 977 timing files, excluding earlier training, screening and evaluation stems. Compressed archive ranges were staged in ignored storage. Only the nearest frame at each guide mark was used to screen the fresh videos. All 216 guide opportunities were inspected. All 18 candidates are now spent. There were no substitutions, geometry adjustments, exclusions or refits after opening.

Source and adaptation credit for the marks, review sheets, derived weights and measurements belongs to [Owens et al., Visually Indicated Sounds, Greatest Hits](r9/README.md), CC BY 4.0. All media, local sessions, trace images and screenshots stay outside Git.

## What the camera and microphone showed

The archived R9 engine reproduced all 76 primary old rows field for field. In vision, fixed had 127 timed wrong-zone notes and 103 unmatched mic crossings. The spent R9 set had 95 and 61. A crossing counts once even if it emits several voices. We took the midpoint of each of 12 equal-count bins per stratum in manifest and time order. Each review used five adjacent frames centered on the event, colored target boxes and 300 ms of normalized left-channel waveform with mark and crossing times. See [all judgments with timestamps](r10/audit.csv) and the [filmstrip generator](r10_review.py).

| Wrong zone | Clear routing error | Material spans spots | Box misses or overlaps contact | Unclear |
| --- | ---: | ---: | ---: | ---: |
| Fixed | 8 | 2 | 0 | 2 |
| Spent R9 | 1 | 2 | 6 | 3 |
| **Total** | **9** | **4** | **6** | **5** |

| Extra crossing | Likely unmarked strike | Bounce or retrigger | Noise or handling | Unclear |
| --- | ---: | ---: | ---: | ---: |
| Fixed | 4 | 4 | 3 | 1 |
| Spent R9 | 3 | 3 | 3 | 3 |
| **Total** | **7** | **7** | **6** | **4** |

There is a real tracking problem in 9/24 sampled wrong zones, and a likely detector problem in 13/24 extras. Ten wrong-zone cases point to the label-to-physical-target mapping or box geometry. Seven extras look like real strikes absent from the marks. Those are reviewer judgments, with one primary cause per example. No scores were corrected. Equal sampling across unequal strata makes these descriptive counts unsuitable for extrapolating a corrected accuracy.

* At `chair` 25.9816 s the stick clearly descends onto the red seat and the model selects the back. At `wall` 56.3491 s the metal tag covers a different upright from the guide. At `take10` 16.3805 s the low contact falls underneath overlapping display-rack boxes.
* At `lounge` 27.1813 s the crossing is 61 ms into a decay with no new swing. At `storeroom` 20.5059 s a sharp isolated attack 409 ms from the nearest mark coincides with a separate box contact and withdrawal.
* Outdoor scenes account for 18/24 sampled wrong zones and 17/24 extras. Across [all 38 traced takes](r10/audit-counts.csv) they contain 154/222 wrong zones and 120/164 extras. Of the spent R9 errors alone, 83/95 wrong zones and 53/61 extras are outdoors. Rectangles failing the geometric screen account for 69/222 and 41/164 overall. These are overlapping context flags. A dirt or leaf scene can contain perfectly valid tracking errors.
* No sampled strip showed a visible camera jump or a nonzero whole-pixel phase shift at 320 × 180. The largest measured guide displacement was 1.11% of an axis on familiar views and 0.31% on fresh views. This rules out large visible moves in the inspected windows. Subpixel motion, motion between guides and handheld play remain untested.

## A narrower indoor benchmark

The [screen](ROUND-10-PROTOCOL.md) requires a fixed indoor view, manufactured household objects or fittings, stable background within 3% of either dimension, and at least two thirds of each target's guide images consistent with one contiguous strike region. Exclude visibly distinct objects sharing a tag. Centers must be at least 0.20 apart in normalized coordinates, neither inside the other box, and overlap at most 10% of the smaller area. Keep original geometry on familiar takes. These thresholds are reproducible. Physical interpretation of guide frames still requires judgment.

**Familiar.** Eleven of 38 passed, all from the fixed set, with 22 targets and 264 strikes. Primary exclusions were 23 outdoor scenes, one planter, two overlapping layouts and one shared metal tag. None of the spent R9 blind takes passed. The selected set includes desks, chairs, shelving, boxes and room fittings.

**Fresh.** No remaining eligible pair supplied eight guide marks and later play on both targets. The predeclared six-guide rule yielded 18 candidates with 121 later notes. Seven failed physical identity and two failed separation, including a high-support glass partition and post. Nine survived with 18 targets and 43 strikes. Five targets have a single test note. R7 completed 17 profiles, missing one in room05. R8–10 completed all 18. Every fallback is scored.

The 68 R10 training takes come from 60 long recordings after excluding **every** 19-character recording prefix in the 38 old and 18 prospective takes. R9's original training shares a longer recording with four fresh clips (01, 02, 11, 13), though the exact clips were unseen. Two (01, 02) also share prefixes with old evaluation clips. The nine fresh prefixes are distinct. Independence by room and performer is unknown. On the five without R9 training prefix overlap, a post hoc check gives 14/19 vision notes for each older engine and 17/19 for R10. All four get 17/19 assisted. The prespecified comparison below keeps all nine.

## Paired results

All four versions ran the same scene harness with their native detector and identical guide opportunities. The operating point is 64 frames, zero added camera lag and zero look-ahead. Native audio is left-channel 96 kHz with 30000/1001 fps grayscale video. Score all emissions in the same midpoint-bounded windows against published marks, one-to-one within ±35 ms at crossing time. R7 uses a 55 ms guard, later engines use 16 ms. Assisted uses the first 5 ms of audio and adds that wait to playback. Playback-time correct counts agree at this point. Only frames already delivered enter the decision.

P/R is correctly timed and correctly zoned notes divided by all emissions / all reference strikes, in percent. Counts are correct / emitted. Macro is mean target recall including misses. [All pooled fields](r10/pooled.csv) and [paired differences](r10/paired.csv) include timing, calibration and playback counts or uncertainty.

| Set · references | Engine | Vision P/R | Count | Macro | Assisted P/R | Count | Macro |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Familiar · 264 | [R7](r10/r7-home.csv) | 68.9 / 74.6 | 197/286 | 78.5 | 72.4 / 78.4 | 207/286 | 79.4 |
| | [R8](r10/r8-home.csv) | 67.1 / 73.5 | 194/289 | 75.9 | 72.7 / 79.5 | 210/289 | 81.1 |
| | [R9](r10/r9-home.csv) | 74.0 / 81.1 | 214/289 | 84.5 | 77.5 / 84.8 | 224/289 | 87.1 |
| | [R10](r10/r10-home.csv) | 73.7 / 80.7 | 213/289 | 82.4 | 76.1 / 83.3 | 220/289 | 84.3 |
| Fresh · 43 | [R7](r10/r7-indoor.csv) | 66.0 / 81.4 | 35/53 | 82.4 | 71.7 / 88.4 | 38/53 | 88.0 |
| | [R8](r10/r8-indoor.csv) | 61.8 / 79.1 | 34/55 | 79.6 | 67.3 / 86.0 | 37/55 | 85.2 |
| | [R9](r10/r9-indoor.csv) | 58.2 / 74.4 | 32/55 | 77.4 | 70.9 / 90.7 | 39/55 | 87.0 |
| | [R10](r10/r10-indoor.csv) | **70.9 / 90.7** | **39/55** | **88.7** | **72.7 / 93.0** | **40/55** | **89.8** |

Against R9, fresh vision gained three notes on paper and desktop (room01), three on the chair arm (06) and one on upholstery (11). Six takes tied. Assistance gained one on room01 and tied eight. Paired take resampling (10,000 draws, seed 912) gives a 95% descriptive recall difference of **+16.3 points [0, +30.9]** in vision and **+2.3 [0, +6.3]** assisted. Against R7 the vision difference is +9.3 [−5.1, +25.0]. Familiar R10 versus R9 is −0.4 [−6.0, +4.7] and −1.5 [−7.1, +3.1]. These few takes do not establish a general gain.

**Precision still blocks release.** On the fresh set R10 matched all 43 attacks, emitted 55 notes and missed four assignments in vision or three assisted. With the frozen references and crossing count, even perfect routing caps precision at 43/55 = 78.2%. Timing F1 is 87.8%. Every engine misses the single cloth reference in room15. The [per-case checks](r10/checks.csv) veto 14/18 fresh cases, with only room06 and room13 passing both modes. Familiar has 19/22 diagnostic failures. Apply the prior floors per case (90% zoned P and R, 80% macro, 50% minimum, 90% timing F1, complete visual calibration, 65% chord completion where present). This round tests a single indoor operating point. It cannot clear the full R9 gate.

**After locking results**, a [diagnostic replay](r10_postmortem.py) reproduced the fresh CSV byte for byte. We inspected [all 16 vision errors](r10/postmortem.csv). Six extra crossings look like separate unmarked strikes, three on bare desktop, two on the wooden rail and one on upholstery. Three look like rubbing or scraping, two like retriggers and one is uncertain. Of four wrong zones, room11 is an unmistakable cushion hit assigned to wood. The cabinet edge, stapler beside the bottle, and cloth/wood seam are hard to judge. A larger detector cooldown would suppress some real hits. The published marks cannot tell us the right tradeoff.

## What changed and what it cost

The [training pipeline](train_contact.py) learns a spatial contact distribution from 268 usable hand-marked points and four frame offsets per point, 1,072 training examples. A positive offset augments training only. Inference is causal. The [native locator](../Sources/CouchDrumsCore/ImpactLocator.swift) uses present and roughly 33, 100 and 200 ms old luma, splits four differences by polarity before pooling and normalizes paired signs together. A 40 × 24 grid preserves four times as many spatial sites as R9. Six 3 × 3 layers (32, 32, 32, 32, 32, 16 channels with dilation 1, 1, 2, 3, 4, 1) see 25 × 25 cells. A shared projection and spatial softmax produce the heatmap. No role, material, zone ID or scene coordinates enter the network.

Training used PyTorch 2.16.0 on CPU, seed 1037, 1,300 AdamW updates, joint geometric augmentation, polarity flips and gain jitter. Folding batch normalization leaves 43,968 binary16 values from 44,144 learned parameters versus 3,168 in R9. Swift uses Accelerate on the video path. The low-frame-rate contact weight rises from 0.22 to 0.56 and decays with age. The [acoustic refit](train_timbre.py) used 597 queries on 44 usable takes from the same 68. These comparisons measure the combined candidate. They cannot isolate the effect of capacity, training exclusions or the geometry weight.

On an Apple M5 Max, [guided dense Couch validation](r10/couch.csv) at 60 fps, 320 × 150, 64 frames and zero lag took **0.883 ms median / 1.151 ms p95 per video frame** (R9 p95 0.61 ms). Worst p95 over four delays was 1.156 ms. This is offline processing cost. Physical latency, display, capture, concurrent recording and phone throughput need live measurement.

| Added delay | Correct / 210 | Complete chords / 24 |
| ---: | ---: | ---: |
| 0 ms | 150 | 7 |
| 30 ms | 104 | 4 |
| 50 ms | 87 | 0 |
| 80 ms | 124 | 0 |

At zero delay R9 got 147 notes and seven chords. R10 gets three more notes with the same 189 emissions. At 50 ms every chord fails. The edited couch soundtrack is unsuitable for validating acoustic separation.

## Stephen's playtest

Open `~/Applications/CouchDrums.app`. Use **Mic + camera → Go live → Learn zones** with a fixed view. **Relearn pre-R10 zones.** Saved setups load, but old visual templates lack the new heatmap. Both apps use physical zone positions for prompts. Sound assignments can repeat. The expected zone never enters inference. Both modes honor opt-in surface assistance.

* **Quick check** gives two cues per zone without saving. Tap once on “Tap”. Hits is answered / closed prompts. Right zone is correct first responses / answered prompts. Extras include duplicates and out-of-window notes. A wrong first answer followed by the right note still misses. The ±340 ms response window allows human reaction time. Skipping a cue counts as a miss. This is a player-plus-system check, separate from the ±35 ms benchmark.
* **Record** saves six prompts per zone then 30 seconds of free play. Use **Finish** to stop early. Include a quiet pause, quick doubles, hand and foot pairs and normal playing. **Show in Finder** reveals the take under Documents/Couch Drums. On iPhone use Files → On My iPhone → Couch Drums or the share control. No upload is automatic.
* Keep each `Playtest-*.drumsession` folder intact. It contains `Review.mov` (grayscale H.264 and mic PCM), timestamped raw luma, raw microphone PCM, speaker envelopes, setup and polygons, frame arrivals, prompts, suggested labels, live zone events with input and output times, scores, queue drops and free-play boundary. Raw streams are saved before movie export. Suggestions use an independent 4 ms mic peak-rise search near each cue. Silence can leave a cue unlabeled. A click or unrelated sound can produce a bad label. Review the movie before treating any cue as truth. CLI replay excludes unlabeled free play from scoring and keeps the raw take intact.

## Reproduction

From the repository root, `python3 eval/round10_summary.py eval/r10` validates the paired rows and regenerates the pooled, paired and veto tables without media. The [Python guards](test_round10.py) also check the weight hash, disjoint prefixes, geometry, support, hash inventory and audit sampling. For a replay, use the original ignored R7–9 archive members and the local timing index, FFmpeg, SwiftPM, NumPy and Pillow. The R10 guide and play retrieval steps use the cached ranges from `python3 eval/r10_data.py stage`. Preserve the checked-in guide decisions.

```sh
swift build -c release --product couch-drums-eval
python3 eval/r10_data.py guide
python3 eval/r10_data.py play
shasum -a 256 -c eval/r10/guide.sha256 eval/r10/play.sha256
python3 eval/round10.py build
python3 eval/round10.py audit
python3 eval/r10_review.py audit
python3 eval/round10.py home
python3 eval/round10.py indoor
python3 eval/round10_summary.py build/r10/results
python3 eval/r10_postmortem.py
.build/release/couch-drums-eval fixture fixtures/couch-drums.mp4 --sweep --r7 --r9 --split validation --quantum 64 --lookahead 0 --visual-guide
```

The runner archives R7 `1044d44`, R8 `10d4d01` and R9 `0822572` and overlays just SceneBench. To inspect the fit separately, use the R9 training cache, `python3 eval/train_contact.py --out build/r10/retrained.swift` and `python3 eval/train_timbre.py --r10`. No fit is needed for replay or the apps.

## Verification

All 86 Swift tests passed in both Debug and Release. The movie test reads back variable-rate presentation times, including the first camera offset, and checks audio duration. The legacy generated take still replays 24/24. Python passed 22 tests and all 63 guide and play hash entries verified. [Bundle checks](r10/bundles.txt) cover the signed arm64 Mac app, both iOS Simulator slices and the evaluator. The installed ad hoc Mac app passed strict signature verification and its executable compared byte for byte with Release. The 25 `build/screenshots/r10-*.png` images are offscreen SwiftUI previews with illustrative results. No physical iPhone, live mic/camera performance or real-room accuracy was verified.

## Recommendation

**Stop offline Greatest Hits rounds. Keep release blocked and switch to Stephen's live recordings now.** The larger model fits the frame budget, but its assisted advantage was one fresh note, it lost four familiar notes, and it still missed 17 of 24 zero-lag chords. Half the fresh extra crossings plausibly lack labels. Another fit on this archive would optimize against uncertain targets and an exhausted test set. Collect independent rooms, keep one whole room untouched, manually mark physical contact and timing including free play, and distinguish quiet handling, rebounds, deliberate doubles and simultaneous limbs. Resume tuning only when those recordings show a repeatable failure and provide an independent way to measure a fix.
