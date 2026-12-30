# Round 1 measurements

Measured on an Apple M5 Max with the built-in MacBook Pro microphone and speakers, macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. Builds and performance runs used Release optimization. See the [reproduction commands](../README.md#evaluation).

**The Mac audio path is fast enough to investigate playing accuracy next.** The fastest tested 32-frame configuration responded in 3.45 ms median on the Core Audio timeline. Only 49.2% of its time-matched fixture hits had the right zone. Zone selection and missed simultaneous hits are the main limitations.

## Hardware timing

The CLI plays five short probe pulses to measure the return, then twelve pulses that can trigger a snare through the actual mic callback. It records the input host timestamp plus the first threshold-crossing sample offset, and the output host timestamp of the first buffer containing the response. A response needs an actual detected input transient. The second measurement includes callback scheduling and the onset and mixer path. No extra look-ahead was set.

| Backend and observed render quantum | Median mic onset to output | p95 | Responses |
| --- | ---: | ---: | ---: |
| AVAudioEngine, 512 frames | 27.71 ms | 28.67 ms | 12 |
| AVAudioEngine after HAL reported 64, still rendering 512 | 27.67 ms | 28.52 ms | 12 |
| Direct AUHAL, 64 frames | 4.79 ms | 4.87 ms | 12 |
| Direct AUHAL, 32 frames | 3.55 ms | 3.59 ms | 12 |
| Direct AUHAL, 32 frames, repeat | 3.45 ms | 3.52 ms | 12 |

All runs used 48 kHz input and output and reported zero ring overflows. These short quiet-room checks do not establish long-session stability. Output-to-mic acoustic return on the last run measured **47.40 ms median and 47.61 ms p95** across five probes. It is the interval from the output timestamp to the strongest captured return in the probe window. This number includes the acoustic route, device processing and timestamp behavior. It informs bleed alignment. The 3.45 ms figure ends at the scheduled output buffer. An external recorder would be needed to establish physical impact-to-audible-speaker latency. No browser benchmark ran on this machine.

The Mac requests 32 frames and uses separate input and output AUHAL units. AVAudioEngine provides the fallback and iPhone path. iPhone requests 64 frames in measurement mode. Its actual callback quantum and latency still need device testing. The real-time code in [DrumDSP](../Sources/DrumDSP) uses fixed queues, pre-rendered samples, 40 preallocated voice slots and lock-free atomic indexes. Sample decoding, file writes, SwiftUI, Vision, MIDI and UDP run elsewhere. No allocation or lock calls are in the application render and capture paths. This is a source-level property. An Instruments allocation trace of the OS audio stack remains outstanding.

## Fixture and scoring

The fixture contains 3,748 video frames. The overlay extractor found 524 strikes at 419 distinct frames and checked every accumulated count through the last hit. The map brightened on 506 strikes. History entries resolved the 18 without a distinct map rise. Digit matching read velocities from 46 through 123. Regeneration compared byte-for-byte equal to the committed JSON. The time assigned to each hit is its first visible overlay frame at 60 Hz. Frame quantization and overlay synchronization limit what can be inferred from millisecond errors.

| Zone | Hits | Zone | Hits | Zone | Hits |
| --- | ---: | --- | ---: | --- | ---: |
| Left kick | 81 | Right kick | 142 | Snare | 106 |
| Rack tom | 28 | Floor tom | 24 | Hi-hat | 69 |
| Ride | 70 | Crash 1 | 1 | Crash 2 | 3 |

The CLI decodes only the camera quadrant and audio for prediction. It compares time-sorted predictions to the nearest unused label within ±35 ms, preferring the same zone on exact ties. Precision and recall count timing matches, including separate simultaneous events. Zone accuracy is conditional on a timing match. Zoned F1 requires both timing and zone. The couch polygons were tuned against this fixture. These numbers measure development progress on one clip.

| Condition | Predictions | Matches | Precision | Recall | F1 | Zone accuracy | Zoned F1 | Absolute error median / p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Audio-first, 64-frame baseline | 521 | 426 | .818 | .813 | .815 | 49.5% | .404 | 4.02 / 8.67 ms |
| Audio-first, Mac 32-frame default | 465 | 386 | .830 | .737 | .781 | 49.2% | .384 | 4.00 / 8.00 ms |
| 50 ms simulated camera delay, prediction off | 461 | 397 | .861 | .758 | .806 | 18.1% | .146 | 4.00 / 8.63 ms |
| 50 ms simulated camera delay, prediction on | 441 | 396 | .898 | .756 | .821 | 19.2% | .158 | 4.00 / 8.56 ms |
| 20 ms look-ahead | 511 | 413 | .808 | .788 | .798 | 56.4% | .450 | 19.33 / 26.77 ms |
| Camera only | 1,102 | 437 | .397 | .834 | .538 | 47.1% | .253 | 16.67 / 33.33 ms |
| Motion plus Vision hand pose every tenth frame | 520 | 427 | .821 | .815 | .818 | 48.2% | .395 | 4.00 / 8.67 ms |

Except for the 32-frame row, audio comparisons used the CLI's 64-frame default. Delay was zero unless explicitly injected. The baseline signed error was −0.70 ms. Velocity mean absolute error was 29.8 MIDI units at 64 frames and 28.9 at 32 frames. The mixed soundtrack does not provide a clean reference for the force of a physical tap. Velocity calibration needs more real takes.

| Processing path | Median | p95 | Samples |
| --- | ---: | ---: | ---: |
| Frame materialization, motion and periodic anchor updates | 0.0102 ms | 0.2801 ms | 3,748 |
| 64-frame onset block | 0.083 µs | 0.125 µs | 46,850 |
| Vision hand pose request | 4.2101 ms | 10.9583 ms | 375 |

These are per-call CPU wall times after FFmpeg decoding, excluding live capture, display and hardware buffering. Very small audio timings approach the clock resolution. The fixture has no separate monitor track, so these audio costs exclude replay of a speaker reference.

## Decisions

- **Trigger from audio by default.** Camera-only timing produced many extra strikes. Preserve it per zone for quiet surfaces. A strong hand and foot candidate can sound together, but the current detector shares one velocity estimate and cannot separate arbitrary simultaneous contacts.
- **Keep the fast visual path independent of audio.** Track luma changes, local motion floors and bounded centroid trajectories inside polygon masks. Sparse 5 × 5 patch matching votes for each object's small translation relative to an anchor. This handles small shifts. Rotation, perspective changes, textureless surfaces and major occlusions still require manual alignment.
- **Treat lag as a source of attribution error.** Moving the template onto visible approach areas and normalizing zone motion improved baseline attribution from 23.6% to 49.5%. At 50 ms simulated delay, trajectory extrapolation recovered only 1.1 percentage points. Camera processing cost alone cannot explain that drop. A 20 ms wait improves attribution but increases timing error, so the default remains zero. The injected delay is a sensitivity test. Continuity Camera latency has not been measured on a paired phone.
- **Keep Apple Vision optional in the harness.** Index fingertips were usable on 164 of 375 sampled frames. The hybrid improved onset F1 by .003 and reduced zone accuracy by 1.3 percentage points. A custom Core ML model needs more independently labeled viewpoints and examples of sticks and feet before training and validation would be meaningful. No custom model was benchmarked.
- **Send events from the phone.** A 320 × 180, 60 Hz raw luma stream alone would consume about 3.46 MB/s. A 150-byte hit packet at 20 hits/s would use about 3 KB/s before network headers. These are sizing calculations. Local detection avoids video encoding, transport buffering and clock alignment between raw camera and mic streams. Two-device network delay, losses and bleed still need measurement.

## Synthetic controls

Three deterministic CoreGraphics scenes each contain 64 labeled contacts, including 75 ms rolls and 62.5 ms alternating strikes. Shapes represent sticks, hands and feet over different objects, viewpoint shear and illumination. Synthesized monitor audio starts 50 ms after each strike and returns to the mic another 9 ms later, deliberately outside the 42 ms refractory window. Each run used 64-frame input blocks.

| Scene | Predictions | Matches | Precision | Recall | F1 | Zone accuracy | Median / p95 absolute error |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 60 | 60 | 1.000 | .938 | .968 | 90.0% | 0.021 / 1.000 ms |
| 1 | 62 | 61 | .984 | .953 | .968 | 85.2% | 0.021 / 1.000 ms |
| 2 | 56 | 56 | 1.000 | .875 | .933 | 96.4% | 0.021 / 1.000 ms |

With the reference disabled, every scene produced 91 predictions, .703 precision and .826 F1. With it enabled, there was one unmatched prediction across all three scenes, at the cost of 15 missed contacts. The gate uses the time-aligned rendered peak and calibrated gain as a dynamic threshold. It can suppress a legitimate soft strike under a loud return. The simple synthetic reflections are easier than rooms with multiple echoes.

## Verification boundary

- Twenty XCTest cases passed in Debug and Release. The saved synthetic scene replay reproduced the original evaluation. The ENST parser was smoke-tested with generated audio and matching text annotations. No licensed ENST media was used.
- Both Release app targets built. The Mac bundle is arm64 with a verified ad-hoc signature. The simulator bundle contains arm64 and x86_64 slices. An unsigned iPhone build also compiled. The Mac pad view was rendered offscreen.
- The local CoreSimulator service reported version 1051.55.0 while Xcode expected 1174.21.0. CoreDevice also reported a missing symbol. Simulator launch, physical iPhone installation, live camera and zone editing, two-device pairing and external DAW reception remain unverified.
- The next useful measurements are independent guided takes with different camera placements, a visible contact reference, and separate foot and stick sequences. The largest measured opportunities are attribution under camera lag, camera-only false triggers and velocity calibration.
