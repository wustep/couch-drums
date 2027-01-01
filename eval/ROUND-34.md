# Round 34 · Did the mic setting help on the same taps?

A stronger second performance used to qualify for **Save sensitivity** even if the usual setting would have heard every tap. A quieter second rest could do the same for lower sensitivity. The app now checks both mic settings on the same repeat and explains why a change did or did not qualify. The default stays at 0.018.

## What qualifies

The [first check](ROUND-25.md) still decides whether a repeat is worth offering. The trial plays the notes. The usual setting listens silently. No additional prompts or recordings are needed.

1. **Compare mic responses on the repeat.** For each prompt, ask whether the mic detected an attack within the same window used by the played-note score. Count any further attacks as extras. Include the rest and the gaps between prompts. Higher sensitivity must recover at least one additional prompt. Lower sensitivity must eliminate at least one extra response. Every previously detected prompt must remain covered, and neither total extras nor responses during rest may rise.
2. **Compare played notes with the first check.** Retain all the previous per-pad conditions. No pad may have more misses or wrong notes. Total extras and rest hits cannot rise. Higher sensitivity must recover responses and correct notes. Lower sensitivity must reduce extras.

One mic crossing can play a chord, one note or nothing. The mic counts are independent of the pad labels, so both checks matter. The silent detector hears the room as it was during the audible trial, including any speaker feedback. It cannot say which sound a different route would have made or whether a particular extra was a scrape.

Only an explicit **Save sensitivity** changes the setup. It affects every pad. Stopping, losing events, editing the setup, restarting a device, incomplete coverage or an unfinished audio queue prevents saving. The results card shows usual and trial response counts on the repeat and a specific reason when a completed trial falls short. A setup edit hides stale advice.

## What happens in the audio engine

The controller schedules the comparison 100 ms ahead of the first check sample on the input host clock. This gives the callback time to arm, and does not delay individual notes. The first overlapping native slice copies the warmed detector. Each detector keeps its own threshold, learned strike floor, trigger history and retrigger guard. Both receive the same audio samples, approach signal and speaker peak and slope bounds. The input callback allocates no buffers and never waits for the controller.

Only the audible path feeds the camera, surface capture, playback and MIDI. It keeps its last crossing and retrigger guard when the ordinary settings return. Restoring the silent detector's last crossing instead allowed a second attack only 3.48 ms after a trial-only tap in a boundary test. That could overwrite a pending 5 ms surface capture.

Both detectors process the whole native slice overlapping either boundary, at most 64 samples. Only crossings at or after the start and strictly before the end enter the mic counts. The callback publishes a request identifier, start and completion markers and crossing times through a bounded queue. A timestamp gap or rewind over half a sample during the window, an overflow or a stale request invalidates the comparison. A final pending surface capture delays the completion marker until the signature is available. The controller waits for outstanding impacts, delayed assignments and output commands before draining the played notes. After half a second without completion it closes the result without Save. Crossing times stay in memory only during the check.

## Paired offline measurements

The [aggregate table](r34/comparison.csv) compares the callback's two streams with independent detectors on identical inputs. All 176 comparisons completed, with exact agreement on 16,190 ordinary and 16,107 trial crossing times. The ordinary stream is counted once per trial direction. The 44 inputs are the aligned [Round 24](ROUND-24.md) controls, repeated at 64 and 32 frames and at both trial levels. Existing prefix audio warms both detectors at 0.018. Inputs without a prefix start cold. Each ordinary pass reproduced the corresponding phase-zero reference counts.

The tables measure **raw mic timing**. One marked time group counts once, including simultaneous targets. The denominator includes missed groups. These runs force the settings on each input with no learned floor, camera or speaker reference. They cannot predict eligibility for a live trial, how many players would save, or how many sounds were assigned to the right pad.

### Real recordings

| Targets or marks | Frames | Usual 0.018 | Higher sensitivity 0.009 | Lower sensitivity 0.036 |
|---|---:|---:|---:|---:|
| Four private tabletops, 160 | 64 | 106 | 135 | 88 |
| Four private tabletops, 160 | 32 | 100 | 130 | 86 |
| Rapid pen, 23 | 64 | 12 | 13 | 8 |
| Rapid pen, 23 | 32 | 11 | 13 | 8 |
| Tile, 10 | Both | 10 | 10 | 10 |
| 29 field excerpts, 1,443 directed taps | 64 | 1,415 | 1,421 | 1,396 |
| 29 field excerpts, 1,443 directed taps | 32 | 1,392 | 1,408 | 1,358 |
| Same field excerpts, 358 scrapes | 64 | 281 | 296 | 259 |
| Same field excerpts, 358 scrapes | 32 | 270 | 280 | 245 |

Higher sensitivity recovered 29 and 30 tabletop targets without losing a match, with five and seven extra detections outside the marked groups or on already matched groups. In the field set it gained seven and seventeen directed matches while losing one at each size. It added fifteen and eleven scrape matches and removed zero and one. Lower sensitivity removed 22 and 25 scrape matches while losing 19 and 34 directed taps. Only the field set here has annotated scrapes. The separate optical roll controls remained weak at 3/181 and 6/181 with ordinary or higher sensitivity.

### Generated exercises

| Five generated rooms | Usual | Higher | Lower |
|---|---:|---:|---:|
| 64 frames, 395 target groups | 376 | 381 | 344 |
| 32 frames, 395 target groups | 374 | 384 | 342 |

No unmatched detections occurred in these generated rooms. These inputs do not demonstrate scrape rejection.

### Safety and cost

The Swift checks exercise a louder repeat, a quieter rest, a displaced response, an extra in the same window, learned floors, an unvoiced crossing, a chord, delayed routing, the final rest sample, interruption and stale settings. The [in-memory C check](mic_comparison_safety.c) exercises direct and assisted paths, speaker bounds, mixed sample rates, approach, boundary slices, overflow and rearming in optimized and sanitizer builds.

The [CPU check](mic_callback_cost.c) times only the input callback on generated signals. Across three local runs of 50,000 calls each, the trial's 99th percentile was 125–167 ns at 32 frames and 291–292 ns at 64. The previous build measured 84–125 and 167 ns. The new ordinary path measured 84–167 and 167–208 ns. These short durations are sensitive to clock granularity and machine load. This excludes device scheduling, camera analysis, playback and acoustic latency.

## Reproduction

```sh
mkdir -p build/r34
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B -m unittest discover -s eval -p 'test_*.py'
python3 -B eval/mic_comparison.py build/r34/comparison.csv
cmp build/r34/comparison.csv eval/r34/comparison.csv
src=Sources/DrumDSP
clang -O2 -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/mic_comparison_safety.c -o build/r34/check
build/r34/check
clang -O1 -fsanitize=address,undefined -fno-omit-frame-pointer -I"$src/include" \
  "$src/Engine.c" "$src/Detector.c" eval/mic_comparison_safety.c -o build/r34/sanitized
build/r34/sanitized
clang -O3 -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/mic_callback_cost.c -o build/r34/cost
build/r34/cost
for q in 64 32; do
  VECLIB_MAXIMUM_THREADS=1 python3 -B eval/check_replay.py --tag astra34 --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
bash scripts/build.sh
bash scripts/render.sh
```

To time the reference, extract `Sources/DrumDSP` from `1edf26f`, set `src` to that extracted directory and add `-DREFERENCE` to the cost build. The replay comparisons require the original ignored recordings. Neither the safety tests nor the cost checks open an audio device.

All 195 release Swift tests and 108 Python tests passed. The ordinary path retained every default event digest in 78 conditions at each block size. At native timing this includes 68/160 and 63/160 correct on the four private tabletops, 200/242 in the indoor camera controls and 480/573 and 478/573 on the separate generated six-pad scenes. The Mac and simulator builds and unsigned device archive passed the bundle checks. Offscreen tests covered both kinds of tie, an interrupted comparison and a successful save. The Mac was reinstalled and reopened. A live player and physical iPhone remain untested.
