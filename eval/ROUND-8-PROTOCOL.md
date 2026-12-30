# Round 8 prospective evaluation protocol

The commit adding this file freezes the candidate, membership, guide and play ranges, scoring code and decision rule. No audio or video from the eight fresh takes has been opened or downloaded for this round. The published text index from Round 7 was used to select material pairs, count support and assign line numbers. All 14 previous scenes, the bins diagnostic, synthetic performances, the couch development prefix and the Oslo study are available for development. The couch suffix has historical results and stays diagnostic. No Round 8 suffix score informed this freeze.

## Fresh takes

Use the original [Greatest Hits archive](https://andrewowens.com/vis/) from Andrew Owens, Phillip Isola, Josh McDermott, Antonio Torralba, Edward H. Adelson and William T. Freeman, *Visually Indicated Sounds*, CVPR 2016, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The [adapted manifest](r8/scenes.json) assigns each take two material targets. Each stem is absent from both Round 7 SHA lists, including the separate screening list. This is a take split. Sessions, surroundings, sticks and performers can recur. Material labels can combine several objects or contact points. This differs from the manual object screening in Round 7.

* For each target take the first eight published rows marked **hit** on that material as guide opportunities. After the later eighth opportunity, score every further hit on either target. Ignore all other rows. The 16 targets support 188 test notes. Small targets, changed locations, ambiguous views and unfinished guides stay in the benchmark. No replacement takes.
* Only after committing this protocol, retrieve the selected originals. Use `eval/guide_sheet.py` to view the nearest movie frames at the 16 declared guide marks per take. Place one fixed normalized rectangle around the visible striking area per target. Enclose the group if the material has multiple adjacent contacts. For disjoint or ambiguous locations use the dominant visible cluster. If none is identifiable, use the full frame. Commit only these rectangles and source hashes separately **before** any predictions on fresh takes. Do not view test frames to edit geometry. Do not change membership, timing, labels, code, or thresholds after opening. Publish the first full scores and retire the split.
* Decode native 96 kHz left-channel microphone WAV without denoising, gain change or resampling. Use the corresponding mic movie at 30000/1001 fps, area-averaged to 320 × 180 gray. Use annotation time as published, one-based inclusive ranges and midpoint boundaries as in the [Round 7 protocol](ROUND-7-PROTOCOL.md). Count every emission within selected windows, including between labels. This does not test all idle time.

## Candidate and controls

Both applications use automatic routing. The mic threshold is 0.018 with a 16 ms minimum interval measured from the threshold crossing. A second attack inside 60 ms must also clear stricter renewed-energy and edge tests. Explicit user settings remain adjustable. No model, calibration, or contact rule takes a sound role, name, or recording identifier as input to automatic vision. The motion grid is 40 × 24 with short and long history, direction weighted by frame cadence, local checks for additional voices, and connected foreground regions for sparse shots.

Run the full take causally at 64 and 32 frames and simulated camera delays of 0, 30, 50 and 80 ms with zero look-ahead. Keep the same detector outputs across modes at each buffer size. Use the first six accepted onsets per target within guide windows, separated by more than 200 ms, with 5 ms of valid attack available. At least three nonzero visual examples are needed. A false onset can consume a slot. Never fill from play. Route with frames delivered by onset time only.

Compare historical Round 6 visual weights on current onsets, cold automatic vision, six-tap automatic vision and the same guide with opt-in calibrated acoustics. Strip acoustic profiles from the vision run. Only assisted routing can inspect attack shape or timbre. Keep direct contacts and camera chords. Compare guide spread with between-target distance, allow two-voice contour fits only for repeatable separated setups, and abstain when the monitor bound reaches 40% of the attack peak. Assisted event scoring uses the crossing timestamp. Actual playback incurs 5 ms capture plus control dispatch.

## Secondary diagnostics

* Repeat the 14 spent real views and the same three regular and three irregular synthetic cases, with separate synthetic guides and monitor bleed. Record app-generated speaker loopback tests at 32 and 64 frames. They use a simulated return path and an independent physical impact model.
* Keep the entire 210-note couch validation suffix including 184 impact groups and 24 chords. Compare cold and guided automatic vision. The clip lacks a prompted take. Use only labelled single-note opportunities from the earlier 314-note prefix to simulate prompts. Associate a real crossing with the closest prefix group within 35 ms once, skip multi-note groups and apply the same six-tap debounce and motion acceptance. Supply **no signature, PCM, timbre, velocity or sample identity** to guide or zone selection. No completed profile means cold fallback. Report guide support. Labels never reach the replay tracker. Use the same continuous pre-roll, threshold, buffer, lag and crossing list in both paths. The rendered clip is unsuitable for acoustic routing evaluation.
* Audit bins with the same 82 labels and windows as Round 7. Compare the production C detector at 64 frames with revision `1044d44`.
* For real two-mallet playing use the University of Oslo fourMs [percussion recordings](https://zenodo.org/records/21360429) and [optical trajectories](https://zenodo.org/records/21710617), Alexander Refsum Jensenius, Rolf Inge Godøy, Arve Voldsund and Bjørn Arne Løken, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Run the production detector on original mono 44.1 kHz WAVs of four isolated suspended cymbal rolls. Use the first take of each center/edge and soft/strong combination. Identify the two mallet trajectories by position and alternating excursions. Use 200 Hz vertical minima in [1.40, 5.50) seconds with a 2 mm prominence test. These are contact proxies, with no spatial or velocity scoring. Use one +170 ms alignment from eight other isolated strikes and show ±20 ms sensitivity. The [driver](oslo_rolls.py) locks marker indices, checks continuity and alternation and records every count. This stress test was examined during development.

## Gate

Match greedily at ±35 ms without replacement, preferring a correct voice in simultaneous ties. Require time and target for zoned precision and recall. Pool correct, emitted and reference counts, with equal weight per scene–target for macro recall. Complete chords require all reference voices. The [gate](release.py) checks the full 896-row scene matrix and four couch tables. The 224 guided cases on the eight fresh and six synthetic scenes each require both zoned precision and recall ≥90%, macro recall ≥80%, minimum recall ≥50%, note timing F1 ≥90%, ≥65% complete chords where present and a complete visual guide. One failed case blocks release. Historical comparisons, uncalibrated controls, Oslo and couch are diagnostic. Preserve failed cases.

## Reproduce

Keep all media under ignored `build/` and the existing local fixture path. The scene runner requires Swift, Python 3, FFmpeg and the original fixture. Oslo needs NumPy and the optional guide sheet needs Pillow. The release script returns nonzero on a failed gate.

```sh
python3 eval/greatest_hits.py --scenes --fresh
python3 eval/oslo.py
shasum -a 256 -c eval/r8/oslo.sha256
python3 eval/oslo_rolls.py
python3 eval/diagnose_impacts.py --r8
bash scripts/release-check.sh
python3 eval/release.py eval/r8 --round8
```
