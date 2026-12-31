# Round 13 · Four limbs and an opt-in chord tracker

**Release stays blocked.** At native timing the default gets 61 of 160 real tabletop notes on the correct side. The fastest example loses most attacks upstream of the camera classifier. The new mode sometimes recovers quiet chord voices, but its extra notes make it a poor general default.

## Did pressure to simplify limit the instrument?

**Yes, in chord tracking.** The kit already supports editable polygons, per-pad velocity curves, custom samples and separate camera-only zones. Adding pads to the default layout would leave the hard problem untouched. The fast guided path compresses six examples into a single template, ranks a primary stroke and tests other patches independently. A broad arm motion can resemble two pads. A soft second hand can disappear beside a much stronger one. Those compromises save camera work and keep setup short.

In **Settings → Playing → Chord tracking**, turn on **Ensemble** for a Mic + camera setup with at least two learned pads. It fits the leading guide to three 40 × 24 instantaneous motion channels, subtracts the explained motion and repeats on the residual for up to three simultaneous voices. Every new voice still needs its own fresh attack, sufficient signal and a distinct, eligible outline. Prior movement can rank the primary. It cannot make a silent limb fire. There is no extra audio wait. This does add camera work, and real-device throughput remains unmeasured.

The mode, sensitivity and existing guides travel with the setup. **Balanced** is the tested setting. **Strict** asks for stronger independent motion. **Open** admits softer movement and can add stray notes. The panel shows how many guides are ready and which pads can pair with the selected one. Old setups open with Ensemble off. Resetting controls restores that behavior.

## What was compared

The [protocol](ROUND-13-PROTOCOL.md) fixes the guide, roster, matcher and delay sweep. R11 is main at `8b5d78b`. R12 is the original `840e4bf`. The archived packages share only the evaluation front end with this tree. Their core and DSP sources come from Git. Every historical couch and indoor row reproduced the checked-in Round 12 result after removing host timing costs.

For each run we keep the same recorded input, speed, setup, label cut and prompt attempts. We use causal 64-frame blocks with zero extra wait, retrain at the tested fixed camera delay and score the full suffix including gaps. The matcher pairs notes once within ±35 ms at input time. All comparisons below are on the same trials. Replaying one take at four delays does not provide four independent samples.

In the pooled tables, cells show **correct / emitted / complete chords · zoned F1**. Sets with no chords omit that count. F1 is twice the number correct divided by expected plus emitted. A wrong pad counts against both precision and recall. A complete chord requires all reference voices on the correct pads. Extra notes are penalized separately in the precision denominator.

The [full 280-row ledger](r13/scores.csv) includes per-take guide acceptance, matched onsets, matched notes, wrong assignments, unmatched emissions, singles, chords, precision, recall, F1 and trace digests. The [pooled counts](r13/pooled.csv) sum notes before division. Trace digests cover canonicalized emissions including velocity, except on the couch where the historical trace stores reference assignments only. An empty field means the older harness did not expose that counter.

## Real dense couch · 210 notes, 24 chords

The edited couch video has a rendered soundtrack. It is a useful motion regression test and has been used repeatedly for development. Its score cannot establish acoustic performance in a new room.

| Added delay | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| 0 ms | 150/189/7 · 75.2% | 171/195/9 · 84.4% | 171/195/9 · 84.4% | 172/209/8 · 82.1% |
| 30 ms | 104/186/4 · 52.5% | 143/196/6 · 70.4% | 143/196/6 · 70.4% | 144/201/5 · 70.1% |
| 50 ms | 87/181/0 · 44.5% | 134/184/0 · 68.0% | 137/193/1 · 68.0% | 138/191/2 · 68.8% |
| 80 ms | 124/194/0 · 61.4% | 131/190/0 · 65.5% | 133/191/0 · 66.3% | 133/185/0 · 67.3% |

## Continuous real indoor controls · 15 recordings

Nine existing rooms have 90 targets. Six confirmations have 152. These are single-contact tests at their original cadence with no added delay. Assisted routing uses the existing separate 5 ms mic analysis. All four versions emitted identical traces on both paths. Across all 242 targets there are 131 unmatched emissions per path, including handling and scrapes.

| Set · mode | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| all · assisted | 78/154 · 63.9% | 78/154 · 63.9% | 78/154 · 63.9% | 78/154 · 63.9% |
| all · vision | 76/154 · 62.3% | 76/154 · 62.3% | 76/154 · 62.3% | 76/154 · 62.3% |
| confirm · assisted | 130/211 · 71.6% | 130/211 · 71.6% | 130/211 · 71.6% | 130/211 · 71.6% |
| confirm · vision | 124/211 · 68.3% | 124/211 · 68.3% | 124/211 · 68.3% | 124/211 · 68.3% |

Each control cell gives **visual correct / assisted correct / emitted on each path**.

| Take · notes | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| room01 · 20 | 16 / 16 / 31 | 16 / 16 / 31 | 16 / 16 / 31 | 16 / 16 / 31 |
| room02 · 11 | 9 / 10 / 16 | 9 / 10 / 16 | 9 / 10 / 16 | 9 / 10 / 16 |
| room05 · 6 | 4 / 4 / 12 | 4 / 4 / 12 | 4 / 4 / 12 | 4 / 4 / 12 |
| room06 · 11 | 11 / 11 / 17 | 11 / 11 / 17 | 11 / 11 / 17 | 11 / 11 / 17 |
| room11 · 16 | 13 / 14 / 18 | 13 / 14 / 18 | 13 / 14 / 18 | 13 / 14 / 18 |
| room13 · 6 | 6 / 6 / 13 | 6 / 6 / 13 | 6 / 6 / 13 | 6 / 6 / 13 |
| room14 · 7 | 7 / 7 / 32 | 7 / 7 / 32 | 7 / 7 / 32 | 7 / 7 / 32 |
| room15 · 4 | 3 / 3 / 4 | 3 / 3 / 4 | 3 / 3 / 4 | 3 / 3 / 4 |
| room16 · 9 | 7 / 7 / 11 | 7 / 7 / 11 | 7 / 7 / 11 | 7 / 7 / 11 |
| tray · 25 | 21 / 21 / 36 | 21 / 21 / 36 | 21 / 21 / 36 | 21 / 21 / 36 |
| posters · 27 | 24 / 23 / 36 | 24 / 23 / 36 | 24 / 23 / 36 | 24 / 23 / 36 |
| chair · 38 | 33 / 36 / 66 | 33 / 36 / 66 | 33 / 36 / 66 | 33 / 36 / 66 |
| folding · 26 | 20 / 22 / 27 | 20 / 22 / 27 | 20 / 22 / 27 | 20 / 22 / 27 |
| alcove · 19 | 17 / 17 / 24 | 17 / 17 / 24 | 17 / 17 / 24 | 17 / 17 / 24 |
| fabric · 17 | 9 / 11 / 22 | 9 / 11 / 22 | 9 / 11 / 22 | 9 / 11 / 22 |

## Synthetic four-limb scenes · 573 notes, 151 chords

Each room has six projected targets, two independently moving hands or sticks and two feet. The generator controls joint paths, contact drift, partial occlusion, exposure blur, lighting, surface texture and room response. The virtual camera changes yaw and elevation. Lounge, sunroom and workbench run at 60 fps. Side-desk and night-sofa run at 30 fps. Each unscored prefix has 36 prompted singles. The suffix has 244 singles, 124 pairs and 27 triples across 395 groups, with irregular bursts down to about 70 ms between groups. The simulator uses the contact clock for both labels and waveforms, so it cannot reproduce every real synchronization or acoustics failure.

| Added delay | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| 0 ms | 468/619/88 · 78.5% | 473/610/90 · 80.0% | 473/610/90 · 80.0% | 471/624/91 · 78.7% |
| 30 ms | 407/580/65 · 70.6% | 412/574/69 · 71.8% | 413/576/70 · 71.9% | 415/594/74 · 71.1% |
| 50 ms | 343/558/50 · 60.7% | 346/559/53 · 61.1% | 349/563/55 · 61.4% | 348/576/52 · 60.6% |
| 80 ms | 259/552/34 · 46.0% | 244/527/25 · 44.4% | 260/542/35 · 46.6% | 246/530/30 · 44.6% |

Each take lists **correct / emitted** at **0, 30, 50, 80 ms**, in that order.

| Take · notes | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| lounge · 113 | 103/122 99/109 82/116 68/124 | 105/121 95/105 81/113 65/114 | 105/121 95/105 81/113 68/118 | 105/124 99/110 82/116 70/122 |
| night-sofa · 107 | 81/113 66/102 51/109 22/96 | 87/120 72/112 58/120 29/109 | 87/120 72/112 58/120 29/109 | 92/136 83/138 67/136 21/98 |
| side-desk · 117 | 81/130 57/124 36/108 27/95 | 81/130 57/124 36/108 27/95 | 81/130 57/124 36/108 27/95 | 76/123 51/116 36/108 27/95 |
| sunroom · 122 | 97/128 91/124 86/120 68/126 | 97/126 95/121 86/115 59/111 | 97/126 96/122 88/118 67/119 | 99/129 96/124 84/116 62/117 |
| workbench · 114 | 106/126 94/121 88/105 74/111 | 103/113 93/112 85/103 64/98 | 103/113 93/113 86/104 69/101 | 99/112 86/106 79/100 66/98 |

## Private real tabletop clips · 160 notes, no confirmed chords

Four non-overlapping excerpts come from two performances. Labels are estimates made without engine predictions. There is no redistribution of clips, frames, PCM, private labels or per-event traces. The first three views share a performer and recording. They are related tests. No suitably labeled 50 or 60 fps performance was available.

* **board-center** has two hands tapping near the center of a board with lateral travel. It is 25 fps, with 44 scored contacts.
* **board-edges** has wider hand spacing and a dim, partly cropped right side. It is 25 fps, with 39 scored contacts. At native timing the default gets 17/18 left and 0/21 right.
* **desk-paper** has fast rolls on paper over a desk. It is 25 fps, with 35 scored contacts. The labels of quiet or closely spaced contacts are less certain.
* **pen-table** has a second performer alternating two pens on a desk at 30 fps. It has 42 scored contacts with intervals down to 75 ms. Sound trails visible contact by about 64 ms in the guide. Three masked attacks use the visible contact plus that guide estimate. No stream was shifted to suit the detector. Only three left and two right prompts were accepted. Neither guide completed, and only 12 of 42 attacks were matched in the suffix. This is evidence about cold-start behavior.

At native timing, the default matched 106 of the 160 onset windows. Of those, 45 went to the wrong side and 61 were correct. Two additional emissions went unmatched. The board and paper guides completed on both sides. Those labels use frame review, attack transients and stereo cues. They test rapid alternation and competing visible hands. There are no verified simultaneous private contacts or foot strikes, so they cannot validate real chord recall. The small difference between versions is well inside annotation uncertainty.

| Added delay | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| 0 ms | 61/108 · 45.5% | 61/108 · 45.5% | 61/108 · 45.5% | 62/112 · 45.6% |
| 30 ms | 59/108 · 44.0% | 60/109 · 44.6% | 60/109 · 44.6% | 60/110 · 44.4% |
| 50 ms | 62/108 · 46.3% | 62/108 · 46.3% | 62/108 · 46.3% | 62/108 · 46.3% |
| 80 ms | 59/108 · 44.0% | 59/108 · 44.0% | 59/108 · 44.0% | 59/108 · 44.0% |

Each take lists **correct / emitted** at **0, 30, 50, 80 ms**.

| Take · notes | R11 | R12 | Default | Ensemble |
|---|---:|---:|---:|---:|
| board-center · 44 | 21/40 20/40 22/40 23/40 | 21/40 21/41 22/40 23/40 | 21/40 21/41 22/40 23/40 | 22/44 21/42 22/40 23/40 |
| board-edges · 39 | 17/29 18/29 18/29 16/29 | 17/29 18/29 18/29 16/29 | 17/29 18/29 18/29 16/29 | 17/29 18/29 18/29 16/29 |
| desk-paper · 35 | 13/27 12/27 11/27 13/27 | 13/27 12/27 11/27 13/27 | 13/27 12/27 11/27 13/27 | 13/27 12/27 11/27 13/27 |
| pen-table · 42 | 10/12 9/12 11/12 7/12 | 10/12 9/12 11/12 7/12 | 10/12 9/12 11/12 7/12 | 10/12 9/12 11/12 7/12 |

## Decision on R12

**Keep the causal approach with a refinement.** Comparing the two archived binaries revealed one changed private trace in 16 paired take/delay conditions. At 30 ms on board-center R12 gained one correct assignment by adding a voice, with one more unmatched note. The other 15 traces and all 30 indoor traces were identical. The new private clips run too slowly to exercise the high-rate trajectory blend. They show limited non-regression and a low absolute score. They do not establish a gain on independent high-rate footage.

On simulation R12 improved pooled F1 at 0, 30 and 50 ms but dropped from 46.0% to 44.4% at 80 ms. It lost 15 correct voices and nine complete chords there. At 80 ms lounge, sunroom and workbench lost 3, 9 and 10 correct voices respectively. The seven gained on night-sofa partially obscured these losses.

We investigated three variants on the spent couch and generated sets. These are development comparisons, and the final selection also uses the real couch. None of the variants changes the low-cadence path.

* Fading old motion after its existing 52 ms time constant alone gave 133/190 correct/emitted on the couch at 80 ms and 245/525 in simulation. It helped the primary assignment but barely moved chord recall.
* Removing the delay penalty on every secondary attack with that same fade yielded 139/199 on the couch at 50 ms and 135/202 at 80 ms. It admitted too many extra voices.
* The selected rule still requires a fresh attack at the local camera cadence. For late frames a consistent trajectory can corroborate a softer attack. History alone can never add a voice. At 80 ms the default reaches 133/191 on the real couch, up from R12's 131/190. Simulation recovers to 260/542 and 35 complete chords, just above R11. Workbench remains five correct notes below R11. At 50 ms the couch trades eight more unmatched notes for three more correct ones and one complete chord. F1 moves from 68.02% to 67.99%. At 0 and 30 ms the couch results are unchanged. All of the default's 16 private traces match R12.

**Keep Ensemble opt-in.** At 50 ms on the couch it completes two chords and emits fewer notes than the revised default. At native timing it adds 14 emissions for one more correct assignment and loses a complete chord. On private material its one additional correct note at native timing comes with four more unmatched notes. This is a sensitivity control for players who need it. It has not earned default status.

**Next evidence needed.** Capture a genuinely independent, clearly labeled high-rate performance containing two hands and visible feet, including soft simultaneous contacts. The indoor controls still expose severe scrape triggering. The tabletop data also shows how many attacks can disappear before visual routing. No live speaker, microphone or latency tests were run for this comparison.

## Reproduction

Use a checkout of this round, Python 3.11 or later, NumPy and Pillow. The standalone synthetic replay needs no private media. The complete run requires the existing local couch and indoor materials plus the ignored private directories. Missing material fails explicitly.

```sh
python3 eval/r13_synthetic.py
python3 eval/round13.py --parts synthetic
python3 eval/r13_blind.py
# With all local inputs available
python3 eval/round13.py
python3 eval/r13_summary.py
python3 -m unittest discover -s eval -p 'test_*.py'
swift test -c release
```

Two negative controls on the 60 fps lounge take check independence from labels and future frames. Rotating every scored pad ID must leave the full trace unchanged. Physically truncating both streams halfway through the suffix must leave all emissions through one block before the cut unchanged, including velocity. Both checks run at all four delays in both current modes.

The default driver rebuilds each archived package in a fresh temporary directory and copies only the evaluator binary out. Use `--skip-build` only for local iteration with known binaries. A single take can be inspected with `.build/release/couch-drums-eval multi-limb build/r13/synthetic/lounge --ensemble`.

A new replay directory contains `scene.json`, contiguous row-major 8-bit `frames.gray` and mono little-endian Float32 `mic.f32`, starting at a shared time zero. The JSON supplies a non-identifying name, width, height, frame rate (`fps`), sample rate (`rate`), guide boundary in seconds (`cut`), and `zones` with string IDs and normalized polygon points. Each `guide` or `labels` entry has a time in seconds and a zone ID. Equal times are simultaneous. Only detected isolated guide opportunities can train profiles. Place any private input, provenance and raw trace under `eval/private_clips/`. Publish only anonymous aggregate counts and digests.
