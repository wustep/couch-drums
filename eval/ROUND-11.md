# Couch Drums · Round 11

**Keep the new detector for local playtesting. Release remains blocked.** Across the nine original indoor takes R11 removed 22 of 89 unmatched notes (24.7%) and preserved all 87 target contacts R10 detected. The dense couch callback log and uncompressed kit audio were identical. On six separate confirmation takes, R11 removed 13 unmatched notes at the cost of four more missed target strikes. Loud scrapes remain a major source of false notes.

## What happened in the movies

Of the 14 apparent extras, **eight were real strikes missing from the reference, five were scrapes, and one was a probable handling tick**. I found no extra caused by a rebound, retrigger or clock shift in these two excerpts. R11 rejects the airborne tick. It still plays the five hard scrape attacks. The other eight should sound, although two go to the wrong zone in vision mode.

Below, counts are **correct zone and time / emitted / target references**. Percentages are zoned precision and recall. Each row counts the entire movie, including gaps. The revised reference is identical for both engines.

| Movie and reference | R10 vision | R11 vision | R10 assisted | R11 assisted |
|---|---|---|---|---|
| room01 · original | 7/12/7 · 58.3 / 100 | 7/12/7 · 58.3 / 100 | 7/12/7 | 7/12/7 |
| room01 · reviewed | 11/12/12 · 91.7 / 91.7 | 11/12/12 · 91.7 / 91.7 | 11/12/12 | 11/12/12 |
| room02 · original | 6/16/7 · 37.5 / 85.7 | 6/15/7 · 40.0 / 85.7 | 6/16/7 | 6/15/7 |
| room02 · reviewed | 8/16/10 · 50.0 / 80.0 | 8/15/10 · 53.3 / 80.0 | 9/16/10 | 9/15/10 |

The jump from 58.3% to 91.7% in room01 comes entirely from finding five contacts. The detector removed eight earlier false notes in this **take**, all before the movie starts. Room02 has one separate published metal hit at 21.227 s routed to carpet in both modes. The image is ambiguous near the track. I kept the published material.

### Every disputed emission

Source and clip times are seconds at the R10 input crossing. Frame is the zero-based source picture available to the router. The two levels are RMS dBFS over 0–5 ms and 15–100 ms of the raw left mic channel. I inspected adjacent pictures on both sides of the crossing, the waveform and the original callback logs. The [28-event audit](r11/demo-audit.csv) includes peaks, frame ages, mark numbers, channel alignment and retained routes. `None` in the source index gives a time without a usable hit label.

| room01 source / clip | Frame · dBFS | R10 voice | Classification and evidence |
|---|---|---|---|
| 39.133823 / 1.229 | 1172 · −9 / −24 | paper | **Real contact** · mark 75, None. Tip appears over the sheet in 1173, then springs away. Sharp attack. |
| 39.620490 / 1.716 | 1187 · −5 / −20 | paper | **Real contact, wrong zone** · mark 76, None. Stick and shadow meet on bare desk to the right of the paper, outside the left guide. Scored as desktop (`plastic`) with the other desk strikes. |
| 42.224812 / 4.320 | 1265 · −2 / −21 | plastic | **Real contact** · after the last mark. Tip reaches exposed desk left of the sheet in 1266 and lifts. |
| 42.638260 / 4.734 | 1277 · −13 / −34 | plastic | **Real contact** · shorter independent return to the same spot, then a clean decay. |
| 43.091990 / 5.187 | 1291 · −1 / −20 | plastic | **Real contact** · new downswing, contact on left desk and final withdrawal. |

All five have first-10-ms peaks at or very near full scale. The three unmarked strikes at the end are over 400 ms apart and have visibly separate approaches.

| room02 source / clip | Frame · dBFS | R10 voice | Classification and evidence |
|---|---|---|---|
| 18.898760 / 0.881 | 566 · −11 / −33 | carpet | **Scrape** · mark 29 explicitly says carpet scratch. The sharp start runs into a lateral floor sweep. |
| 19.683240 / 1.665 | 589 · −19 / −26 | metal | **Scrape** · mark 30, None. Tip traverses the cabinet face toward the right through frames 590–600, with continuing noisy energy. |
| 20.540323 / 2.522 | 615 · −15 / −21 | metal | **Scrape** · mark 31 explicitly says metal scratch. Another long rightward drag with a loud tail. |
| 22.160781 / 4.143 | 664 · −43 / −56 | carpet | **Probable handling noise** · no mark. Tip high through 664–666 with no reversal. Peak −32 dBFS, 110.6 ms before the floor impact. Origin uncertain. **Suppressed by R11.** |
| 22.271396 / 4.253 | 667 · −15 / −36 | carpet | **Real contact** · mark 34, None. Floor stroke low at the cropped edge and recoil by 669. Isolated attack. |
| 22.880615 / 4.863 | 685 · −12 / −30 | metal | **Real contact, wrong zone** · mark 35, None. Carpet beside the strip, followed by lift. Assisted routing recovers carpet. |
| 23.212927 / 5.195 | 695 · −2 / −25 | carpet | **Real contact** · mark 36, None. Another swing on carpet left of the track, well separated from the previous decay. |
| 26.017719 / 8.000 | 779 · −10 / −15 | metal | **Rub** · unmarked leftward pass along the panel. Loud sustained friction follows the initial catch. |
| 26.566000 / 8.548 | 796 · −18 / −23 | metal | **Rub** · reverses along the panel without a new downstroke. The waveform stays noisy. |

### Why an attack can look airborne

The source MP4 audio and the separate 96 kHz WAV agree at all 28 attacks. Cross-correlating the 30 ms around each crossing (−5 to +25 ms) over ±50 ms gave zero lag in every case, with normalized similarity at least 0.991. This checks the two audio tracks. Frame inspection supplied the independent visual check. At 30000/1001 fps a precise contact may fall between exposures. The last delivered picture was 0.15–33.00 ms old. The next picture can show the landing and the 220 ms badge fade often overlaps the lift.

The movie refreshes the console at the audio callback while holding the most recent camera image. The R10 and R11 encoded soundtracks line up with their flashes. No source times were shifted. This rules out a measured renderer delay and gives no evidence of a systematic source offset. It cannot establish subframe timing of a partly hidden tip.

## Continuous comparison

The [protocol](ROUND-11-PROTOCOL.md) and [original review ledger](r11/review.csv) were fixed before paired scoring. Start the detector and tracker at sample zero. Use the guide prefix only for learning. Score one uninterrupted interval from the end of the last prompt to microphone EOF, including every intervening silence, drag, unclassified mark and tail. The earlier guide audio is excluded from play scoring. A separate excerpt row uses each exact movie boundary. The last fraction of a video frame beyond the WAV contains no extra mic samples.

I reviewed the post-guide waveforms and frames, all source marks and a separate 2 ms peak survey for unmarked attacks. I kept all 43 original target marks and added 47 target contacts. Three more impacts were on other objects. A kit note on one of those is unmatched for kit precision but counts toward physical timing. Explicit scratches remain negatives. A second impulse without another swing gets no extra strike. Manual labels have uncertainty, especially off camera and near edges. The inference path never receives the review ledger.

**Split history.** Rooms 01 and 02 were development. The [first level-only test](r11/level-only.csv) on the original nine cut unmatched notes from 89 to 65 but lost six soft cloth hits in rooms 11 and 16. I used those failures to add visual corroboration and extended its lifetime from 60 to 67 ms after a tap landed 63 ms after the upswing. The seven other rooms therefore became regression data. The [separate confirmation split](r11/confirmation.md) uses six familiar R10 home takes with different recording prefixes, selected and [reviewed](r11/confirmation.csv) before running the final detector on them. No further detector changes followed. All 15 prefixes are distinct and excluded from the 68 earlier training takes. These recordings were available in prior rounds. This is a paired regression study with a separate check on this revision.

### Full post-guide results

The control is an archive of `8c1feae54538c1ce1853a5f1c6970ee482655124` with only the common evaluation harness overlaid. Both versions use the same sources, prompts, tracker settings, 64-frame input, no added camera delay, zero look-ahead and a 16 ms guard. Each mode uses identical crossings within a version. Vision uses mic timing and velocity, camera routing and no acoustic profiles during play. Assisted adds a 5 ms signature and uses only the camera proposal at crossing. Scoring uses native one-to-one matching within ±35 ms. Adding 5 ms for assisted playback leaves the correct counts unchanged. All 30 indoor targets completed six prompts in both versions. Neither indoor collection contains chords.

| Full set | Engine | Timed / targets | Unmatched notes | Vision correct / emitted · P/R % | Assisted correct / emitted · P/R % |
|---|---|---|---|---|---|
| 2 demo takes | R10 | 31/31 | 25 | 25/56 · 44.6 / 80.6 | 26/56 · 46.4 / 83.9 |
|  | R11 | 31/31 | 16 | 25/47 · 53.2 / 80.6 | 26/47 · 55.3 / 83.9 |
| 7 regression takes | R10 | 56/59 | 64 | 51/120 · 42.5 / 86.4 | 52/120 · 43.3 / 88.1 |
|  | R11 | 56/59 | 51 | 51/107 · 47.7 / 86.4 | 52/107 · 48.6 / 88.1 |
| **All 9 original** | R10 | 87/90 | 89 | 76/176 · 43.2 / 84.4 | 78/176 · 44.3 / 86.7 |
|  | **R11** | **87/90** | **67** | **76/154 · 49.4 / 84.4** | **78/154 · 50.6 / 86.7** |
| **6 confirmation** | R10 | 151/152 | 77 | 128/228 · 56.1 / 84.2 | 133/228 · 58.3 / 87.5 |
|  | **R11** | **147/152** | **64** | **124/211 · 58.8 / 81.6** | **130/211 · 61.6 / 85.5** |
| All 15, descriptive | R10 | 238/242 | 166 | 204/404 · 50.5 / 84.3 | 211/404 · 52.2 / 87.2 |
|  | R11 | 234/242 | 131 | 200/365 · 54.8 / 82.6 | 208/365 · 57.0 / 86.0 |

On the original nine, the 67 remaining unmatched notes include three other-object impacts. **86 → 64** crossings lacked any reviewed physical impact. Vision still has 11 timed wrong routes and assisted has nine. Both versions match all 43 published targets, correctly routing 39 by vision or 40 assisted. R10's old 55-note total covered selected windows. Counting the whole 135.37 s yields 176 notes before applying any label changes.

The six confirmation recordings add 155.68 s with 132 original and 20 additional target strikes. Eleven other or offscreen events receive no kit credit. The four newly missed targets were two paper hits in `posters` (46.284 and 49.481 s) and two shelf strikes in `alcove` (53.860 and 54.561 s). The net assisted loss is three correct notes. Across all 15 takes, unmatched notes fell by 35, including one fewer other-object event. Crossings without a reviewed physical impact fell from 154 to 120. Pooled zoned F1 rose from 63.2% to 65.9% for vision and 65.3% to 68.5% assisted.

The six-take check alone is inconclusive. Paired resampling of whole takes (10,000 draws, seed 912) gives a 95% descriptive interval of −0.8 to +5.2 percentage points for the vision precision change and −6.3 to 0 for recall. Assisted intervals are −0.2 to +5.8 and −5.2 to 0. Four of six takes kept the same correct counts. Results are sensitive to a few noisy takes. See [pooled counts](r11/pooled.csv) and [paired changes](r11/paired.csv).

### Per take

Each arrow goes from R10 to R11. The two modes emitted the same number of voices. Every unmatched crossing here made a note.

| Take | Targets | Emitted | Timed | Vision correct | Assisted correct |
|---|---:|---:|---:|---:|---:|
| room01 | 20 | 39 → 31 | 20 → 20 | 16 → 16 | 16 → 16 |
| room02 | 11 | 17 → 16 | 11 → 11 | 9 → 9 | 10 → 10 |
| room05 | 6 | 12 → 12 | 5 → 5 | 4 → 4 | 4 → 4 |
| room06 | 11 | 25 → 17 | 11 → 11 | 11 → 11 | 11 → 11 |
| room11 | 16 | 21 → 18 | 16 → 16 | 13 → 13 | 14 → 14 |
| room13 | 6 | 13 → 13 | 6 → 6 | 6 → 6 | 6 → 6 |
| room14 | 7 | 34 → 32 | 7 → 7 | 7 → 7 | 7 → 7 |
| room15 | 4 | 4 → 4 | 4 → 4 | 3 → 3 | 3 → 3 |
| room16 | 9 | 11 → 11 | 7 → 7 | 7 → 7 | 7 → 7 |
| tray | 25 | 37 → 36 | 25 → 25 | 21 → 21 | 21 → 21 |
| posters | 27 | 39 → 36 | 26 → 24 | 26 → 24 | 24 → 23 |
| chair | 38 | 76 → 66 | 38 → 38 | 33 → 33 | 36 → 36 |
| folding | 26 | 28 → 27 | 26 → 26 | 20 → 20 | 22 → 22 |
| alcove | 19 | 26 → 24 | 19 → 17 | 19 → 17 | 19 → 17 |
| fabric | 17 | 22 → 22 | 17 → 17 | 9 → 9 | 11 → 11 |

[Original R10](r11/r10-all.csv) · [Original R11](r11/r11-all.csv) · [Confirmation R10](r11/r10-confirm.csv) · [Confirmation R11](r11/r11-confirm.csv)

## What changed in the app

1. A completed six-tap guide stores one additional scalar per mic pad, the median of the first 5 ms RMS levels. No example waveform is saved. At default sensitivity the global floor is two thirds of the quietest learned pad's median. Raising sensitivity lowers this floor. A partly learned kit caps it at twice the user's mic threshold. No learned level means the original detector. Calibration and the speaker probe bypass the new floor. Old layouts decode normally. Relearn them to enable it. Forget, reset and setup import clear the local level.
2. An exposure-corrected increase in movement inside any mic polygon can corroborate a weak strike. Mean absolute luma change above the existing nine-level dead band must exceed 10 and 1.5 times that polygon's previous energy. Ignore frame gaps over 100 ms. For 67 ms after delivery, cap the floor at twice the mic threshold. The timestamp expires even if the camera stops. This is permission to accept a softer sound. It never schedules or routes a voice.
3. The shared C detector keeps R10's fast and slow noise envelopes, speaker rejection, rebound tests and **16 ms** guard. In the current block it additionally requires the peak to clear the floor and peak × maximum absolute first difference to clear floor² × 12000/sample rate. This makes a slowly rising brush harder to accept. The gate needs no post-trigger buffer. A rejected partial attack leaves the guard open. A stronger following block can qualify at its own crossing. Retained crossings moved by at most 0.865 ms in the nine originals and 5.802 ms on confirmation takes.
4. Replay uses separate camera cursors. Only frames delivered by input block start can support detection. The router can use frames up to crossing plus configured look-ahead. The live camera sends a timestamp to the callback through an atomic value. Neither pad role, box order, instrument name, scene ID nor a predicted target sets the floor.

Development included exploratory checks of noise contrast, attack strength and frame differences on the 68 separate R10 training clips and the demo takes. An aggressive local contrast test dropped real strokes on dense development audio. No new weights or room-specific rules shipped. A hard catch at the start of a drag can still look and sound like a strike in the first input block. Room14 alone accounts for 25 of the 67 unmatched notes on the original set. The next check should include deliberate quiet taps and repeated scrapes in a live room.

## Dense couch control

Identical fixture, chronological split, 210 validation notes, 184 impact groups and 24 chords. Use only isolated development strikes for the six-tap guide. Seven zones reached six taps, one had zero and one had three. Both engines discard timbre profiles before routing. R11 retains the level statistic, with the partial-kit floor active at 0.036. No 55 ms guard or extra look-ahead was used.

| Engine, zero added lag | Timed groups | Timed notes | Correct / emitted / required | Zoned P/R | Complete chords |
|---|---|---|---|---|---|
| [R10](r11/r10-couch.csv) | 172/184 | 180/210 | 150/189/210 | 79.4% / 71.4% | 7/24 |
| [R11](r11/r11-couch.csv) | 172/184 | 180/210 | 150/189/210 | 79.4% / 71.4% | 7/24 |

Every score and guide count also matched at 30, 50 and 80 ms added lag. At those delays both got 104, 87 and 124 correct and completed 4, 0 and 0 chords respectively. At zero lag both still missed 13 notes for lack of an onset, omitted 17 voices and misrouted 30. The movie check compared all 189 callback records including time, output sample, velocity, zone and frame, plus every byte of the uncompressed stereo render.

## Artifacts and checks

The ignored `build/demo2/` folder contains the three films, a viewing guide, the renderer, event logs and verification records. Each film ran through the app's tracker, Swift audio configuration and Release DrumDSP object. The independent evaluator agreed on every crossing and emitted note. All source frame ranges, visual anchors and guide counts match `build/demo/`. The indoor movies contain just the final passages of the full takes.

| Movie | Source frames [first, end) | Duration | Encoded size | Output frames | Kit attacks |
|---|---|---|---|---|---|
| couch.mp4 | [2326, 3737) | 23.517 s | 1500 × 1200 | 1578 | 172 |
| room01.mp4 | [1136, 1320) | 6.139 s | 1688 × 780 | 196 | 12 |
| room02.mp4 | [540, 841) | 10.043 s | 1500 × 1200 | 316 | 15 |

ffprobe and MP4 atom inspection confirmed H.264 High, yuv420p, 48 kHz stereo AAC-LC and `moov` before `mdat`. AVFoundation reported each playable and decoded all 2,090 output timestamps and continuous stereo PCM. I inspected rendered frames from each movie. Pixel checks found zero mismatches in 15,226 badge states and verified 216 strike outlines. Cross-correlating 12 ms kit attacks in a ±25 ms window around their flashes measured a maximum offset of zero samples across 199 distinct attacks. This measures movie sync. Live device latency was not measured.

All 89 Swift tests passed in both Debug and Release, including role invariance, rapid hits with the guide active, calibration bypass and camera arrival timing. All 26 Python tests passed.

Both Xcode Release builds succeeded. The [bundle checks](r11/bundles.txt) cover arm64 macOS, arm64 and x86_64 iOS Simulator and the native evaluator. The reinstalled Mac bundle passed deep strict ad hoc signature verification, recursive comparison and executable byte comparison. No physical iPhone was tested.

## Reproduction

Use the repository root, the local fixture and the original Greatest Hits files in `build/eval-media/vis-data`. The runner verifies the [27 original](r10/play.sha256) and [18 confirmation](r11/confirmation.sha256) source digests. Use Python 3.11 or later, NumPy, FFmpeg and the Swift build environment from the project README. The paired runner archives R10 into ignored storage and shares only the four CLI and scoring files. Run the first command again after source edits.

```sh
python3 eval/round11.py all
python3 eval/round11.py confirm --skip-build
python3 eval/round11.py couch --skip-build
python3 eval/round11_summary.py build/r11/results
python3 eval/r11_audit.py  # additionally needs both local movie log directories
swift test --parallel --num-workers 5
swift test -c release
python3 -m compileall -q eval
python3 -m unittest discover -s eval -p 'test_*.py'
bash scripts/build.sh
python3 eval/check_bundles.py
```

To check the archived counts without any recordings, run `python3 eval/round11_summary.py eval/r11` and the Python unit tests. Session files, media, contact sheets, local tools and builds stay outside Git.

Indoor recordings and adapted annotations credit Andrew Owens, Phillip Isola, Josh McDermott, Antonio Torralba, Edward H. Adelson and William T. Freeman, [Visually Indicated Sounds, Greatest Hits](r9/README.md), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The local excerpts overlay the console and replace the recorded soundtrack with the kit.
