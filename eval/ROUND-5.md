# Round 5 · Resolving simultaneous strikes

**Release blocked.** At zero added lag, the uncalibrated tracker recovered 34/40 held-out snares and 19/24 complete chords. Round 4 recovered 1/40 and 0/24. The new tracker also emitted **66 unmatched notes**, missed the only Crash 1 and completed neither triple. At 80 ms, only 6/24 chords survived. This local build is for evaluation.

The conditional zone score of 97.4% at zero lag describes the 186 correct assignments among 191 timing matches. Counting **all 257 emitted notes**, only 72.4% had a correct time and zone. Note F1 fell from 0.890 to 0.818 while zoned F1 rose from 0.681 to 0.797. The [frozen criteria](ROUND-5-PROTOCOL.md) reject this trade. Fourteen of 28 required rows failed, including every held-out lag. [Gate output](r5/gate.txt)

## Diagnosis before fitting

I inspected six-frame sequences around seven missed strikes, the corresponding hit map and the anchored polygons on the original camera pixels. The generated files are local in `build/r5/`. [Reproduction instructions](../README.md#round-5-development-and-release-checks) use the [audit](../Sources/DrumsEval/Forensics.swift), [contact sheets](../scripts/contacts.sh) and [polygon overlay](polygons.py). The overlays are never classifier inputs.

- At frames 2456 and 2500 the snare was routed to the hi-hat. The pale lower stick crosses the white center cushion while the other stick and arm move across the upper pillow. The previous compact-tip grouping could merge nearby bounding boxes, discard a crowded scene, then choose one regional winner. At 2367 it chose floor tom. A single max-motion region loses evidence of a second limb.
- At 2478 the label was snare plus hi-hat. The last available frame was 2477 and Round 4 kept only the hat. At 3048 it kept just the right kick from kick plus hat. At 3239 the camera was at 3238 and the pedal won over both sticks. Some contacts are easier to see one or two frames after the map flash. No future frames were added to the live path.
- At 2346 there was no corresponding onset. The preceding ride at 2344 was 33.3 ms earlier, inside the ordinary 42 ms retrigger guard. Changing routing cannot recover this missing trigger.
- On the overlay at 2478 the snare map sample near (636, 300) lies inside the existing snare region centered near (663, 310). The hi-hat sample sits near an edge. The ride and left kick sampling points fall just outside their polygons. Flash sampling points locate overlay changes, not exact stick-tip ground truth. There is local registration uncertainty. I kept all polygons unchanged.
- All 3,748 frame timestamps followed the 60 Hz grid from zero. Both streams start at zero. The top-left 1534 × 718 crop ends before the map and the instrument lanes. Re-extraction reproduced all 524 labels at 419 times byte for byte. This verifies consistency with the overlays, not the physical instant of contact. For matched held-out groups the median signed threshold offset was +0.042 ms, absolute median 4.65 ms and absolute p95 8.67 ms. There was no evidence for shifting the whole timeline.

### Why F1 changed with injected lag

The [pre-change trace](r5/audit.txt) found exactly the same 169 microphone events at the same sample timestamps at all four delays. All matched one of 184 distinct reference times, for **onset F1 0.958**. The old hit F1 was computed after expanding microphone events into individual drum notes.

At 0, 30, 50 and 80 ms, Round 4 emitted 172, 241, 252 and 169 notes. The 30 and 50 ms switch selected the older temporal model. It expanded 63 and 72 onsets into multiple voices respectively. At the two ends the conservative path expanded just three and zero. The middle delays therefore lost precision. The apparent recovery at 80 ms coincided with zero completed chords.

The sweep now checks the complete raw onset arrays for equality, fails on any change and publishes group F1 separately. The new contact scorer interpolates between forecast horizons and has one extra-voice threshold. It removes the abrupt model switch. It does **not** make note F1 independent of the camera. There are still 66, 103, 112 and 112 unmatched notes in the four new held-out runs.

One separate scoring bug let an alphabetically earlier wrong simultaneous voice consume a reference before a correct voice. Equal-time predictions now get same-zone priority at the nearest available reference time. The time tolerance and number of matches stayed fixed in the control. This changes its correct assignments at 30 and 50 ms from 122 and 129 to 144 and 150. All comparison rows below use the corrected matcher.

## What was frozen

Commit `4e191d4` fixed the model, thresholds, labels, synthetic runs and [protocol](ROUND-5-PROTOCOL.md) before final scoring. The suffix was already known from prior rounds and the requested failure inspection. It is a repeated regression check on one player. It cannot estimate accuracy for a new room.

- **Independent motion fields.** Each pad retains an 8 × 8 grid across a region three times its polygon bounds. Each cell records change and four directional normal-flow energies. The causal history samples offsets 0, 1, 2, 4 and 7 at 60 Hz. Two shared regressors distinguish pedal and upper-limb evidence. There is no persistent anatomical left/right hand identity. The two pedal locations and separate upper-limb peaks compete independently, with at most two feet, two sticks and three voices total. Sparse scenes use compact foreground tips and projected downward trajectories before entering a polygon.
- **Model selection.** [Training](limbs.py) accepts only the dev export, 314 labels in 235 groups before 38.766667 s. Neither training export decodes PCM. Five contiguous validation blocks, a one-second purge on both sides and four subframe phases keep related observations together. The selected detector averages ridge and regularized logistic scores with an extra-voice cutoff of 0.38. It met the 5% excess-note cap on each dev CV delay. The cap did not generalize. Dev has 1.34 reference notes per group and the suffix has 1.14. At zero lag the detector emitted 1.52 notes per detected group on the suffix. This is consistent with a change in chord prevalence and movement, though one clip cannot establish the cause.
- **Few-shot calibration.** Within each fold, take the first six positive groups per pad from training only, normalize the motion vectors, then average and normalize again. Final guided replay uses the first six dev examples per pad, three for Crash 2 and none for Crash 1. No replacement examples come from test. Each example uses one causal capture at that forecast horizon. Some dev contacts are chords, unlike the isolated taps requested in the app. Templates alone underperformed in CV. Adding cosine agreement helped macro recall and some delayed chords, while also adding extra notes. The guided path is optional.
- **Pretrained alternative.** On 235 dev strike frames, Apple Vision located both wrists in 7 and both ankles in 0 at the confidence threshold. Finger tips appeared in 147 frames. A wrist, ankle or finger tip fell inside only 16 of 314 reference pads. Body and hand requests took 6.02 and 11.18 ms p95 respectively, measured separately. Wrist position alone is a poor proxy for a long stick. These [coverage and cost measurements](r5/landmarks.txt) rule out using this detector alone at capture resolution. No claim about larger vision models follows.
- **Execution.** The automatic path took 0.106 ms median and 0.378 ms p95 per frame on the zero-lag fixture replay. Costs include tracking on downscaled luma and exclude capture, decode and rendering. The uncalibrated automatic and limb-only variants made identical decisions on the held-out segment. All microphone blocks used 64 frames, with zero added look-ahead. The fixture supplies onset times and velocity only. Changing spectrum at fixed crossings is covered by tests.

## Scoring and release rule

P, R and F1 use ±35 ms nearest-time note matches without replacement. Zone is the percentage of timing matches with the right pad. Zoned F1 equals twice the correct assignments divided by reference plus emitted notes. Each pad shows **correct/reference**, including misses. Macro and Min are percentages over supported pads. A dash means zero support, so no evidence for that instrument. Chords count groups with every reference voice recovered, even if there was an extra note. Vel MAE uses timing matches. The impact peak is shared across voices, so speculative chords can hurt velocity estimates too.

CV is conditioned on known strike groups and varied capture phases. Its per-pad and chord columns are percentages. All remaining tables use actual detector times. The full clip includes training. Synthetic tables pool counts across three scenes of 64 notes each. Release checks apply separately to each scene and lag, never just to pooled rows. Every applicable row must clear macro 75%, minimum 40%, chords 50%, note F1 0.90 and zoned F1 0.75. A single missed one-shot crash blocks approval. It is also a poor statistical estimate, so more cymbal trials are needed.

[Dev folds](r5/cv.csv) · [Fixture and control](r5/fixture.csv) · [Regular scenes](r5/regular.csv) · [Irregular pairs](r5/challenge.csv) · [Table generator](round5_summary.py)

### Development cross-validation

|Run|Lag ms|F1|Zone|Zoned F1|Macro|Min|Chords %|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|selected|0|0.938|97.3|0.913|93.0|67.9|72.3|100.0|96.4|93.9|100.0|100.0|67.9|85.4|—|100.0|
|selected|30|0.927|95.9|0.888|92.0|71.4|72.7|100.0|97.0|91.7|97.9|98.2|71.4|79.6|—|100.0|
|selected|50|0.915|92.7|0.848|87.4|68.5|65.4|100.0|94.6|90.2|83.3|92.9|69.6|68.5|—|100.0|
|selected|80|0.895|88.6|0.793|70.8|0.0|52.7|100.0|94.6|78.0|81.2|92.9|52.7|66.9|—|0.0|
|templates|0|0.828|83.4|0.691|84.5|50.0|46.9|100.0|98.2|50.0|100.0|71.4|100.0|56.2|—|100.0|
|templates|30|0.854|78.1|0.667|75.2|38.8|38.5|100.0|92.0|46.2|83.3|41.1|100.0|38.8|—|100.0|
|templates|50|0.824|77.6|0.640|74.7|30.0|35.4|100.0|96.4|47.0|83.3|42.9|98.2|30.0|—|100.0|
|templates|80|0.825|72.4|0.598|72.9|28.8|36.5|100.0|99.1|28.8|83.3|42.9|96.4|32.7|—|100.0|
|guided|0|0.943|97.5|0.919|95.3|85.7|80.0|100.0|96.4|93.2|100.0|100.0|85.7|86.9|—|100.0|
|guided|30|0.932|95.7|0.892|93.4|79.6|78.1|100.0|97.3|90.2|97.9|98.2|83.9|79.6|—|100.0|
|guided|50|0.921|92.6|0.853|89.5|63.1|69.2|100.0|95.8|90.9|87.5|96.4|82.1|63.1|—|100.0|
|guided|80|0.902|88.1|0.794|75.9|25.0|56.9|100.0|95.5|75.4|89.6|92.9|70.5|58.5|—|25.0|

### Held-out 210 strikes

|Run|Lag ms|Notes|P|R|F1|Zone|Zoned F1|Macro|Min|Chords|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2|Vel MAE|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|R4|0|172|0.988|0.810|0.890|76.5|0.681|48.5|0.0|0/24|33/39|50/58|1/40|13/16|7/10|26/41|0/5|0/1|—|19.5|
|R4|30|241|0.759|0.871|0.812|78.7|0.639|54.6|0.0|9/24|26/39|54/58|17/40|9/16|2/10|32/41|4/5|0/1|—|21.8|
|R4|50|252|0.718|0.862|0.784|82.9|0.649|54.6|0.0|9/24|35/39|51/58|17/40|11/16|1/10|32/41|3/5|0/1|—|22.3|
|R4|80|169|1.000|0.805|0.892|58.0|0.517|30.6|0.0|0/24|32/39|35/58|2/40|3/16|2/10|24/41|0/5|0/1|—|18.9|
|R5|0|257|0.743|0.910|0.818|97.4|0.797|75.5|0.0|19/24|37/39|57/58|34/40|14/16|8/10|32/41|4/5|0/1|—|24.7|
|R5|30|291|0.646|0.895|0.750|96.8|0.727|74.2|0.0|13/24|37/39|57/58|33/40|14/16|8/10|29/41|4/5|0/1|—|25.6|
|R5|50|297|0.623|0.881|0.730|93.5|0.682|69.6|0.0|9/24|37/39|57/58|32/40|10/16|8/10|25/41|4/5|0/1|—|25.1|
|R5|80|294|0.619|0.867|0.722|90.1|0.651|66.1|0.0|6/24|37/39|54/58|28/40|10/16|7/10|24/41|4/5|0/1|—|25.2|
|Guided|0|264|0.727|0.914|0.810|98.4|0.797|76.4|0.0|19/24|37/39|57/58|34/40|14/16|8/10|35/41|4/5|0/1|—|25.3|
|Guided|30|293|0.645|0.900|0.751|98.4|0.740|75.5|0.0|15/24|37/39|57/58|34/40|14/16|8/10|32/41|4/5|0/1|—|25.5|
|Guided|50|305|0.607|0.881|0.718|94.6|0.680|70.2|0.0|10/24|37/39|57/58|32/40|10/16|8/10|27/41|4/5|0/1|—|25.4|
|Guided|80|306|0.595|0.867|0.705|91.8|0.647|67.5|0.0|7/24|37/39|54/58|29/40|11/16|7/10|25/41|4/5|0/1|—|25.9|

### Full 524 strikes, including training

|Run|Lag ms|Notes|P|R|F1|Zone|Zoned F1|Macro|Min|Chords|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2|Vel MAE|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|R5|0|568|0.882|0.956|0.918|98.6|0.905|83.9|0.0|84/89|79/81|138/142|100/106|26/28|22/24|60/69|66/70|0/1|3/3|23.0|
|R5|30|602|0.824|0.947|0.881|98.2|0.865|82.6|0.0|78/89|79/81|137/142|99/106|25/28|22/24|57/69|65/70|0/1|3/3|23.4|
|R5|50|611|0.810|0.945|0.872|97.2|0.848|80.9|0.0|74/89|79/81|138/142|98/106|22/28|22/24|53/69|66/70|0/1|3/3|23.1|
|R5|80|607|0.809|0.937|0.868|95.5|0.829|75.5|0.0|71/89|79/81|134/142|94/106|21/28|21/24|52/69|66/70|0/1|2/3|23.1|

### Synthetic, pooled over three angles per family

|Run|Lag ms|Notes|P|R|F1|Zone|Zoned F1|Macro|Min|Chords|Left kick|Right kick|Snare|Rack tom|Floor tom|Hi-hat|Ride|Crash 1|Crash 2|Vel MAE|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|Regular R4|0|191|0.995|0.990|0.992|100.0|0.992|98.9|95.7|—|—|35/35|94/95|15/15|—|24/24|22/23|—|—|11.8|
|Regular R4|30|192|0.990|0.990|0.990|80.5|0.797|82.1|69.6|—|—|26/35|75/95|15/15|—|21/24|16/23|—|—|11.8|
|Regular R4|50|190|1.000|0.990|0.995|84.2|0.838|83.5|69.6|—|—|26/35|82/95|15/15|—|21/24|16/23|—|—|11.8|
|Regular R4|80|195|0.974|0.990|0.982|51.1|0.501|32.6|0.0|—|—|18/35|70/95|0/15|—|7/24|2/23|—|—|12.1|
|Regular R5|0|191|0.995|0.990|0.992|100.0|0.992|98.9|95.7|—|—|35/35|94/95|15/15|—|24/24|22/23|—|—|11.8|
|Regular R5|30|191|0.995|0.990|0.992|82.1|0.815|83.8|69.6|—|—|29/35|75/95|15/15|—|21/24|16/23|—|—|11.8|
|Regular R5|50|190|1.000|0.990|0.995|84.2|0.838|83.5|69.6|—|—|26/35|82/95|15/15|—|21/24|16/23|—|—|11.8|
|Regular R5|80|195|0.974|0.990|0.982|72.1|0.708|74.8|48.6|—|—|17/35|69/95|15/15|—|20/24|16/23|—|—|12.1|
|Pairs R4|0|192|1.000|1.000|1.000|100.0|1.000|100.0|100.0|48/48|—|66/66|32/32|34/34|—|22/22|38/38|—|—|19.9|
|Pairs R4|30|172|0.994|0.891|0.940|72.5|0.681|62.5|46.9|24/48|—|48/66|15/32|25/34|—|13/22|23/38|—|—|20.5|
|Pairs R4|50|175|0.954|0.870|0.910|65.9|0.599|56.7|43.8|23/48|—|40/66|14/32|23/34|—|13/22|20/38|—|—|20.6|
|Pairs R4|80|174|0.856|0.776|0.814|39.6|0.322|25.1|9.4|1/48|—|38/66|3/32|6/34|—|5/22|7/38|—|—|20.8|
|Pairs R5|0|192|1.000|1.000|1.000|100.0|1.000|100.0|100.0|48/48|—|66/66|32/32|34/34|—|22/22|38/38|—|—|19.9|
|Pairs R5|30|177|1.000|0.922|0.959|81.9|0.786|74.9|53.1|33/48|—|54/66|17/32|27/34|—|19/22|28/38|—|—|19.8|
|Pairs R5|50|174|0.960|0.870|0.913|69.5|0.634|58.6|40.6|23/48|—|47/66|13/32|22/34|—|14/22|20/38|—|—|21.0|
|Pairs R5|80|184|0.864|0.828|0.846|56.6|0.479|42.9|21.9|11/48|—|42/66|7/32|13/34|—|9/22|19/38|—|—|20.5|

The sparse tracker improved 80 ms zoned F1 for regular scenes and irregular pairs. It still completed only 11 of 48 late synthetic pairs. In the fast section, the synthetic approach can begin just 37 ms before contact. At 50–80 ms the newest available frame can predate the entire approach. The previous movement is then a weak guide to the next irregular stroke.

## Live acoustic calibration, evaluated separately

The [MIT object response archive](https://mcdermottlab.mit.edu/impact_paper/impulse_responses/) asks users to contact the authors about reuse. The downloadable examples I found in the [Greatest Hits gallery](https://andrewowens.com/vis/hits.html) were marked denoised. I did not establish a directly usable, openly licensed set of unprocessed multi-surface attacks. I used the requested physical simulation alternative. No inspiration soundtrack or external media entered this experiment.

**Playing → Learn a surface** captures six taps, aligned to the most recent available visual history. The microphone side collects 5 ms after the native onset and bleed checks into a fixed-size queue. A control-thread classifier compares normalized autocorrelation and early energy decay with learned profiles. It leaves polyphonic proposals intact and falls back to vision on ambiguity. Enabling it requires two learned surfaces and explicit opt-in. This adds the acoustic window and control-queue wait to a single strike. The default path incurs neither wait. Imported setups discard microphone calibration. Guided session recording and replay never invoke acoustic matching.

The [synthetic experiment](r5/surfaces.txt) excites damped modes with contact noise, randomized level, pitch, damping and an early reflection. Train on six seeds per material and evaluate 100 disjoint seeds each. Correct decisions were wood 45/100, book 62/100, foam 100/100 and metal 73/100. Macro recall was **70%**, with 280 correct, 20 wrong and 100 abstentions. Accuracy on accepted classifications was 93.3%. All were single impacts. The experiment uses known attack windows and does not establish a benefit on real furniture or simultaneous mixed impacts.

## Sensor transport and audio

- The integration test drives a muted sender with a mic transient and a two-note visual proposal, pairs two real Network.framework endpoints on localhost, transmits both velocities and renders nonzero Mac samples. It checks matching by zone ID and fallback instrument, including a different setup ID. The phone continues playing locally until acknowledged. The Mac stops local detection when hosting. The live link transports hit events, with no video, landmarks or mic stream.
- Initial same-host Bonjour attempts discovered the service but could stall after resolving to the scoped Wi-Fi address. Each process now advertises a unique instance. A self-discovered service uses its resolved port on loopback. Other devices use the discovered network endpoint. Three consecutive [Bonjour and AUHAL trials](r5/sensor.txt) paired in 920–963 ms, matched all 96 packets, and logged zero queue drops. Per-trial median transmit-to-control times were 0.098–0.113 ms. Median transmit-to-scheduled-output times were 2.045–2.217 ms, p95 up to 2.434 ms, with 32-frame Mac output. These figures omit phone capture, sender polling, Wi-Fi, and acoustic output. A real iPhone-to-Mac session was unavailable.
- The [unassisted native 32-frame probe](r5/audio.txt) verified 12/12 responses and zero drops. Threshold-to-scheduled-output was 2.93 ms median and 2.95 ms p95. Input hardware contributed 30.52 ms and output 15.63 ms, for **49.08 ms estimated total**. Speaker-to-mic return peaked at 47.61 ms median. Safety margins are already reflected in scheduling. Both 512-frame device buffers were restored.

## UI and verification

All polygon labels retain their names during flashes. Velocity stays in the history strip. The portrait layout fits the entire feed and uses the remaining room for playable pads when the feed is wide. Landscape places the camera alongside the kit and transport. Preview and analysis follow the same rotation. Changing frame dimensions finalizes a take. I rendered and inspected `build/screenshots/r5-mac-live.png`, `r5-ios-live.png` and `r5-ios-landscape.png` with frame 971 and a simulated hit history. These are Mac-hosted renders of shared SwiftUI views. The desktop badge uses this round’s timing. No phone timing was fabricated.

All 63 Swift tests passed in Debug and Release, and all four Python validation tests passed. The generated 24-impact guided take retained all 24 prompt labels and replayed with eight correct snare, hi-hat and right kick events each. Both Release builds succeeded. The arm64 Mac bundle passed strict ad-hoc verification. The arm64 and x86_64 Simulator bundle reports SDK 27.2 and all three orientations. Products are under `build/Release/`. Xcode still logged CoreDevice and CoreSimulator service mismatches, so simulator launch and real-device rotation, pairing and acoustic response remain unverified.

To reproduce, see [README](../README.md#round-5-development-and-release-checks). Run `python3 eval/release.py` against the archived CSVs or `./scripts/release-check.sh` against a new candidate. The current failure is intentional enforcement. The main remaining problem is excess secondary voices. A separate, newly labeled performance with single hits, mixed chords, triples and both crashes is needed to measure a change to that decision without continuing to select on this suffix.
