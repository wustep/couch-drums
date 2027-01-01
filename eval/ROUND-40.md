# Round 40 · Can I slide a finger without losing light taps?

Open **Settings → Practice → Check for scrapes** with two mic pads. Tap the first four prompts softly, play the next four normally, rest for two seconds, then gently slide a finger on the playing surface for three seconds. A complete check takes 12.9 seconds. The app tallies played notes during the rest and slide separately. It also shows mic responses during the slide, before pad selection. No audio, video or session file is saved.

A lower sensitivity can stop a slide from sounding and also silence a light tap. The ordinary threshold and routing are unchanged. The check offers a reversible test on this setup. Even when the comparison passes, the player chooses whether to save it for all pads.

## What qualifies

The check is available with mic and camera input and no camera-only pads. The eight cues, response windows and pad order match Check a pair. This exercise compares sensitivity only.

- If every cue had a played response and at least one extra note played during the slide, the player can try lower sensitivity. Two or more missed cues with no extra notes can suggest higher sensitivity.
- On the repeat, both detectors hear the same input with the same preceding history. Only the trial plays notes. Every prompt that got a mic response at the usual setting must keep one within 5 ms of its first crossing. A later rebound in the same 600 ms window can otherwise hide a missing soft tap.
- Lower sensitivity must reduce both slide crossings on the repeat and slide notes relative to the first performance. Higher sensitivity must recover mic coverage and improve both played coverage and correct pads. Overall extra responses, extras during taps, rest responses and slide responses are guarded separately. Neither pad can have more misses or wrong first replies than before.
- The first pass also checks the mic callback through the end of the slide, using matching thresholds. Missing input, a dropped event or an invalid comparison cannot qualify. Interrupting during the rest or slide discards the unverified result. Saving a sensitivity tested with an earlier camera frame preserves that approved offset for this session.

The check knows the cue and the response time. A response might come from another person, a late tap or background noise. A new response inside a previously missed window has no usual crossing to compare against. The optional trial cannot establish the source of the sound, guarantee future soft taps or test every pad.

## Paired detector replay

The ordinary threshold was 0.018 and the lower sensitivity used 0.036. Both arms heard the ordinary prefix. Raw runs had no learned floor. Guided runs kept the original accepted guide strikes, recalculated the floor at each setting and supplied identical camera approach times. All 58 ordinary guided runs matched the native Swift accepted counts, mic crossing totals and matched target counts. The callback compared each stream against a separate detector. The 88 overlapping raw lower-sensitivity comparisons reproduced [Round 34](ROUND-34.md).

Counts below are mic crossings assigned one-to-one within 35 ms of a marked event. Simultaneous targets share a timing group. Indoor assignments prioritize a tap over another nearby mark. The app's prompt windows are much broader. These recordings have their original timing and labels. They cannot measure how often someone would accept a trial during the new exercise.

### Real recordings

Each entry gives the usual and trial counts. The two buffer sizes reuse each recording. Some sets also share material, including the two paper excerpts.

| Set | Mode | 64f matched taps | 32f matched taps | 64f marked scrapes | 32f marked scrapes |
| --- | --- | --- | --- | --- | --- |
| 29 field excerpts, 15 sessions | Raw | 1,415 → 1,396 / 1,443 | 1,392 → 1,358 / 1,443 | 281 → 259 / 358 | 270 → 245 / 358 |
| 9 indoor development | Guided | 87 → 83 / 90 | 87 → 84 / 90 | 49 → 49 / 72 | 49 → 49 / 72 |
| 6 indoor confirmation | Guided | 147 → 147 / 152 | 147 → 146 / 152 | 34 → 33 / 58 | 34 → 33 / 58 |
| 4 original tabletops | Guided | 106 → 88 / 160 | 100 → 86 / 160 | — | — |
| Rapid pen | Guided | 12 → 8 / 23 | 11 → 8 / 23 | — | — |
| Tile | Guided | 10 → 10 / 10 | 10 → 10 / 10 | — | — |
| Paper lines | Guided | 20 → 19 / 22 | 20 → 20 / 22 | — | — |
| Paper return | Guided | 21 → 21 / 22 | 22 → 22 / 22 | — | — |
| Wood | Guided | 31 → 31 / 40 | 31 → 31 / 40 | — | — |
| Optical rolls | Raw | 3 → 2 / 181 | 6 → 5 / 181 | — | — |

Of 13 field excerpts with fewer marked scrape responses at 64f, five also lost at least one intended tap. At 32f it was 11 of 15. The only guided confirmation excerpt that shed a marked scrape lost a tap at 32f. A dash means the input has no labeled scrapes.

### Generated controls

In five six-pad rooms, guided timing matches fell from 374 to 343 of 395 at 64f and 371 to 342 at 32f. Eleven raw controls retained 300 of 300 at both sizes. The slow and rough synthetic slides elicited no crossings at either sensitivity. They provide no evidence of real scrape rejection.

In the separate silent Swift callback test at both sizes, eight impulses and two weaker slide impulses produced eight responses and two slide crossings. Lower sensitivity retained eight and removed both slide responses. Making the first tap weaker caused a lost response and blocked the trial. The controller test also rejects an apparent recovery 50 ms late.

## Verification

All 228 release Swift tests and 131 Python tests passed. Both 78-condition default grids retained their event fingerprints. The original four private tabletops still scored 68/160 and 63/160 correct pads at 64f and 32f. The five generated six-pad rooms still scored 480/573 and 478/573. The 15 indoor recordings retained 200/242 and the edited couch retained 171/210. These are routed scores. The recorded-pair compatibility checks retained all eight reports at each buffer size and the legacy 24-tap session.

Run the count audit with just the repository. The full replay also needs the ignored local inputs, NumPy, ffmpeg and the Apple toolchain. The CSV contains counts only.

```sh
python3 -B eval/check_scrapes.py
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
swift build -c release --product couch-drums-eval
for q in 64 32; do
  python3 -B eval/check_replay.py --tag astra40 --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
VECLIB_MAXIMUM_THREADS=1 python3 -B eval/scrape_replay.py --replays build/astra40 build/astra40/mic.csv
cmp eval/r40/mic.csv build/astra40/mic.csv
```

These tests used files, generated signals and offscreen controls. No live room, speaker or physical iPhone was tested.
