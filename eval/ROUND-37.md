# Round 37 · Save one bar of MIDI

**Save MIDI** becomes available when the first four beats have finished. The loop keeps playing. Use **Show MIDI** on Mac or **Share MIDI** on iPhone. Files go to the same Couch Drums folder as [pad recordings](ROUND-17.md), with a `Loop-` prefix. Clearing playback leaves the file there.

A pad you play over a repeating bar is live only. The export contains the first bar, including the first downbeat and the silence after the last strike. If you play more than 128 hits in that bar, the existing overflow message applies to the export too. A failed write leaves the same frozen bar in memory. Choose **Retry MIDI** before quitting, even if you've since cleared the loop.

## What goes into the file

The audio engine already records the output frame at which each pad actually sounded. That clock determines the replayed rhythm. Save copies those frame offsets, the pad indices and velocities from the finished bar. Hits in the same render block remain simultaneous. Arming freezes the kit's instrument-to-MIDI mapping. The file contains the notes and tempo. It carries no recorded audio, custom samples, mic input or camera data.

A format 0 MIDI track uses drum channel 10 and 960 ticks per quarter note. Frame offsets round to the nearest tick at the captured tempo and output rate. The latest possible onset is tick 3,839. Note-offs stay inside the bar or on its end, and the end-of-track event is always at tick 3,840. Very close notes can share one tick. A repeated pitch releases before the next attack. Ordinary free recording still uses host time and ends at the last release.

## Playback and saving

Only the output callback writes the bar. It publishes completion once, after the final recording buffer. The serial control thread can copy up to 128 immutable hits only while that completion belongs to its most recent arm request. A successful clear or replacement arm invalidates the old bar immediately. A denied command leaves it available. The display also checks whether the renderer has consumed the current request before it offers Save.

The audio callback never writes files, allocates a copy or waits for the control thread. Missed UI flashes cannot lose MIDI notes. The existing live MIDI output and beat guide still ignore repeats.

## Silent verification

- [Paired render table](r37/loop.csv) and [driver](loop_export.c) compare the previous engine with the new one while copying the bar on **every output buffer**. At 44.1 and 48 kHz, 32 and 64 frames, and six tempos from 30 to 300 BPM, all 24 stereo sample and event fingerprints matched. Each exercise includes a chord, a late hit, four repeats and a manual hit over playback. This checks deterministic content. It does not time a physical device.
- Apple's MIDI parser loaded a sparse exported bar and reported exactly four beats. A separate byte reader checked tempo, channel, note order, velocities, retriggers, the quiet tail and the end boundary. At 44.1 kHz and 137 BPM, frame 77,255 fits inside the bar and frame 77,256 does not. The final attack lands on tick 3,839.
- The [concurrent test](loop_snapshot_safety.c) ran optimized, with AddressSanitizer and UndefinedBehaviorSanitizer, and with ThreadSanitizer. Each run made 12,000 arm attempts and tested eight full 128-hit replacements. All seven previous playing states seen during those pending replacements were identified as stale. There were no stale copies or sanitizer findings. The number of copies and accepted commands varies with thread scheduling.
- The file tests also exercised failed writes, a frozen retry, the same note mapping after a kit change, and a full flash queue. The offscreen controller rejected an unavailable bar even with a stale playing indicator.

## Reproduction

Run from the repository root. The two C tests generate all their own inputs and open no audio device. The final camera comparisons require the ignored local exercise bank.

```sh
swift test -c release
swift build -c release --product couch-drums-eval
python3 -B -m unittest discover -s eval -p 'test_*.py'
mkdir -p build/r37/base
git archive ea39313 Sources/DrumDSP | tar -xf - -C build/r37/base
src=build/r37/base/Sources/DrumDSP
clang -O2 -DREFERENCE -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/loop_export.c -o build/r37/old
src=Sources/DrumDSP
clang -O2 -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/loop_export.c -o build/r37/new
build/r37/old > build/r37/old.csv
build/r37/new > build/r37/new.csv
cmp build/r37/old.csv build/r37/new.csv
cmp build/r37/new.csv eval/r37/loop.csv
clang -O2 -I"$src/include" "$src/Engine.c" "$src/Detector.c" eval/loop_snapshot_safety.c -o build/r37/safety
build/r37/safety
for check in address,undefined thread; do
  clang -O1 -fsanitize="$check" -fno-omit-frame-pointer -I"$src/include" "$src/Engine.c" "$src/Detector.c" \
    eval/loop_snapshot_safety.c -o build/r37/safety
  build/r37/safety
done
for q in 64 32; do
  VECLIB_MAXIMUM_THREADS=1 python3 -B eval/check_replay.py --tag r37 --quantum "$q" --skip-build \
    --modes default --parts couch all confirm synthetic private holdout tile
done
bash scripts/build.sh
bash scripts/render.sh
```

All 209 Swift tests and 121 Python tests passed. Both final replay grids matched all 78 default conditions, including every original event digest. At native timing the four private tabletops stayed at 68/160 and 63/160 for 64 and 32 frames. The 15 real indoor camera controls stayed at 200/242. The separate generated six-pad scenes stayed at 480/573 and 478/573. The edited couch fixture remained at 171/210. This round changes no trigger or camera decision.

The Mac, iOS simulator and unsigned device archive passed bundle verification. The installed Mac binary matched the release build and the app reopened. The phone controls were rendered offscreen. No physical share sheet, audio device or external DAW was exercised.
