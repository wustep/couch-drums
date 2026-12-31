# Round 18 · Faster instrument setup

The Mac and iPhone apps now prepare the sounds assigned to the active mix. A five-pad layout with two pads mapped to the same drum needs only four sounds. An imported sample can replace a built-in entirely. Each prepared drum keeps all three velocity layers and three strike variations. Switching away and back preserves the current variation and the sound of notes still ringing.

## Paired measurements

These are **DSP preparation times** on this arm64 Mac. Each of nine pairs per layout used two fresh processes in alternating order. The timer starts after process launch and stops as soon as the factory Metal sounds are ready. The earlier constructor prepares all 36 sounds before the layout is known. The benchmark uses `dabd0fd`, which has the same DSP sources as Round 17. Both use Apple Clang with `-O2` on the same machine. The [measurement table](r18/startup.csv) includes ranges, incremental physical footprint and medians of paired differences.

| Layout | Earlier median | Current median | Earlier footprint | Current footprint | First Acoustic switch |
|---|---:|---:|---:|---:|---:|
| Couch | 196.37 ms | 9.22 ms | 39.63 MiB | 12.78 MiB | 9.54 ms |
| Starter | 205.26 ms | 2.28 ms | 39.66 MiB | 3.67 MiB | 2.14 ms |
| Tabletop | 208.63 ms | 3.54 ms | 39.63 MiB | 4.92 MiB | 3.31 ms |

On Couch, median savings were 187.17 ms and 26.84 MiB. Initial preparation ranged from 9.05 to 24.38 ms. The earlier engine already had Acoustic ready. The new first switch takes an additional 9.02–10.37 ms on the control thread. A batch of 10,000 repeated requests for the same mask added no measurable footprint. Playing all the kits eventually fills the bank. App launch, the time until a physical tap is heard, performance under load and iPhone timings have not been measured here.

## Concurrency and fidelity

The control thread computes a set of required slots, excluding imported samples. Dispatch distributes the nine strike variants across available cores and joins before a route is published. Previously prepared samples stay immutable for the lifetime of the engine. The render callback consumes the same command ring and never joins these jobs. The API rejects unprepared sounds at all three entry points, including guided surface routing. The eager C constructor remains available.

The offline waveform check compared **324 distinct stereo renders and 108 cycle repeats** against the fully prepared Round 17 engine. Every byte matched, including Felt. A separate Thread Sanitizer run loaded and played all 36 slots while a second thread rendered 945 blocks into memory. All 72 events arrived in order, with zero drops and no reported race. Unit tests also compare ringing tails across a switch, exercise invalid masks and custom samples, and verify that editing a duplicate assignment leaves unused instruments unloaded.

## Reproduction

```sh
mkdir -p build/r18
python3 eval/bank_startup.py --iterations 9
python3 eval/kit_waveforms.py --selective
clang -O1 -g -fsanitize=thread -I Sources/DrumDSP/include \
    Sources/DrumDSP/Detector.c Sources/DrumDSP/Engine.c eval/bank_stress.c -o build/r18/bank-stress
build/r18/bank-stress
swift test -c release
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/check_replay.py --tag r18
```

All 137 Release Swift tests and 36 Python tests passed. The app controller smoke check, Release Mac build and both unsigned iOS builds passed the bundle checks. Replay matched **140/140** [Round 13 conditions](r13/scores.csv), including 8 dense couch, 60 indoor, 40 generated and 32 private conditions. Native default / Ensemble correct and emitted counts stayed at 473/610 and 471/624 for generated scenes, and 61/108 and 62/112 for private tabletop footage. The startup change provides no new evidence about live recognition.
