# Round 9 prospective evaluation

The partition was locked in `a542c0a`. The commit adding this file locks the product, weights, evaluation harness and decision rule. The 22 previously scored takes and couch development prefix were available for model selection. No new couch suffix scores informed this freeze. For the fresh split, only the text index has been read. To stage the large transfer, compressed ZIP byte ranges are cached under ignored build storage. No fresh movie or microphone track has been decompressed, previewed, used for inference or scored.

## Partitions and opening order

* [Partition and credit](r9/README.md) documents ranking and eligibility. Use all 14 R7 and eight R8 records unchanged, including every original guide and play range and rectangle. This is one spent 704-note validation split. Use all 16 reserved takes, 32 material targets and 281 later marks for the only fresh test. No substitutions. A target may span multiple objects. Take independence leaves possible session, performer, stick, location and background overlap.
* Train only on the 112 listed recordings outside the prior screening and test lists. The [point annotations](r9/contacts.txt) give four opportunities per training movie in training-list order. XXYY is the estimated contact position as a percentage from the left and top. A dash group is unlabelled. [Training code](train_impacts.py) gives the exact frame selection, normalization, seed, mirrored augmentation, loss and optimizer. [Attack training](train_timbre.py) uses a separate pairwise ranking objective on those same training stems. No fixture audio training.
* After committing this protocol, extract the fresh movies and view **only** the 16 declared guide frames per take via [the guide sheet](guide_sheet.py). Use one normalized top-left x, y, width, height box per material. Include adjacent contacts, use the dominant visible cluster for disjoint or ambiguous contacts, and the whole frame if unidentifiable. Commit geometry and guide hashes as a separate local commit before extracting WAVs, opening play or running inference on any fresh take. Preserve all scores, including incomplete guides. Make no model, threshold, metric, guide or split changes after opening. Retire all 16 after this pass.

## Paired design

Build R7 `1044d44253c9e4f51f677daff58df4c8a2927180`, R8 `10d4d01ca4565ee6195f77d02430255a12f3e47e` and the R9 freeze. [Runner](round9.py) overlays just the common SceneBench measurement code on both archived source trees. R7 lacks the monitor-bound parameter. Keep the shipped detectors, 55 ms R7 guard and 16 ms R8/R9 renewed-attack guard. Require exact agreement with archived zero-wait guided rows, including R7 synthetic and R8 fresh. All versions get both sets and identical opportunities. Cross-version differences in accepted taps and microphone crossings are outcomes.

Follow the [R7 media and window protocol](ROUND-7-PROTOCOL.md). Native 96 kHz left-channel microphone and 30000/1001 fps gray 320 × 180 video use published times without clock fitting. Score every emission within the same midpoint-bounded reviewed runs, including gaps between marks. This excludes unreviewed idle time. Freeze the first six qualifying guide crossings per zone with a valid 5 ms attack, over 200 ms apart, and require at least three usable visual samples. Never replenish with play. Keep the remaining fallback zones. Guide and play receive only camera frames delivered by the decision deadline. Strip acoustic profiles for vision. Assisted shares the same visual proposals and crossings and adds the opt-in attack classifier. No instrument, material, scene name or zone ID is an input to automatic selection.

R9 adds a fully convolutional point distribution over a 20 × 12 lattice from four time-difference maps, a signed high-rate change channel, independent local filters learned against other zones and a gated 5 ms logistic timbre comparison. The point model and local filters run on the video queue. Audio classification runs outside the render callback. Preserve compact direct contacts and visual chords. No low-frequency or kick-specific rule. Keep the 9-zone default, 0 ms look-ahead and opt-in acoustics regardless of the sweep.

* Run 64 and 32 frame buffers at 0, 30, 50 and 80 ms camera delay. Run both guided modes at zero wait for every version and scene. Also run 10, 20 and 30 ms look-ahead at 64 frames on both real sets for every delay, mode and version. Six synthetic scenes with separate calibration and monitor bleed are zero-wait controls.
* Use the original greedy ±35 ms one-to-one matching and prefer a correct simultaneous voice on ties. Primary event time is the crossing. Separately rematch the same predictions shifted by max(requested wait, 5 ms for assisted). This is a lower bound on intentional delay and excludes device, buffering, dispatch and output costs. Pool correct / emitted and correct / expected, average target recalls equally for macro. Report group matching, missing voices at matched groups, timed wrong targets, extras and complete chords. Treat change with injected lag as a paired net effect that can interact with routing. Never add it again to the count of errors.
* Keep the [R8 couch suffix and visual-only simulated guide](ROUND-8-PROTOCOL.md), all 210 notes, 184 groups and 24 chords. Preserve identical crossings. For the five-zone diagnostic map left foot to right foot, crash 1 to rack tom and crash 2 and ride to floor tom before learning and scoring. Keep duplicated simultaneous labels. Compare cold and prompted replays at both buffer sizes, and sweep waits on the guided 64-frame replay. This tests a coarser vocabulary on an existing performance. The fixture soundtrack must never supply identity. Continuous ringing rolls are outside scope.

## Decision and reproduction

[Gate](round9_gate.py) validates 4,848 scene rows and 56 fixture rows. The 352 default-wait R9 cases across fresh and synthetic, both modes, quanta and all delays each require ≥90% zoned precision and recall, ≥80% macro and ≥50% minimum target recall, ≥90% timing F1, ≥65% complete chords when present and complete visual calibration. One failed row blocks release. The fixed set, couch, latency sweep and historical comparisons are diagnostic.

Run from the repository root with Xcode, SwiftPM, Python 3, NumPy, Pillow, FFmpeg, the local fixture and original archive access. The checked-in small weights suffice for replay. Keep all source media and caches outside Git. The following commands reproduce the stages after the freeze. The gate exits nonzero on failure.

```sh
python3 eval/greatest_hits.py --scenes --fresh
python3 eval/r9_data.py train
shasum -a 256 -c eval/r9/train.sha256
VECLIB_MAXIMUM_THREADS=1 python3 eval/train_impacts.py --out build/r9/retrained.swift
cmp build/r9/retrained.swift Sources/CouchDrumsCore/ImpactWeights.swift
python3 eval/train_timbre.py
python3 eval/r9_data.py guide
# At first opening, commit just the guide rectangles and guide hashes here.
python3 eval/r9_data.py play
shasum -a 256 -c eval/r9/play.sha256
python3 eval/round9.py build/r9/results
python3 eval/round9_gate.py build/r9/results
```
