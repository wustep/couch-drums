# Couch Drums

Play a couch, desk, stack of books or floor with sticks, hands or feet. The Mac and iPhone apps share a Swift package, a native audio engine, a polygon editor and the same setup files. Tap the illustrated pads to try the kits without enabling the camera.

[Round 3 results](eval/ROUND-3.md) cover vision-only zone selection, the chronological holdout, six synthetic scenes, the guided recorder and Mac audio timing. Earlier baselines are in [Round 1](eval/ROUND-1.md) and [Round 2](eval/ROUND-2.md).

## Build and launch

Use Apple Silicon, Xcode 27.2 with its macOS and iOS 27.2 SDKs, and Swift 6.4.2. The app deployment targets are macOS 26 and iOS 26. SwiftPM resolves the local package without downloading dependencies. Run commands from the repository root.

```sh
./scripts/build.sh
open build/Release/CouchDrums.app
swift test -c release
```

The script builds both shared schemes with `xcodebuild`, verifies the Mac ad-hoc signature, and places both bundles under `build/Release`. To build one target directly, use the matching command.

```sh
xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsMac \
  -configuration Release -derivedDataPath build/DerivedMac \
  -sdk macosx27.2 -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY=- build

xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsIOS \
  -configuration Release -derivedDataPath build/DerivedIOS \
  -sdk iphonesimulator27.2 -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

### iPhone Simulator

In Xcode, finish first-launch component installation, install a matching iOS Simulator runtime in Settings → Components, and boot an iPhone simulator. Run the CouchDrumsIOS scheme or install the simulator bundle after running the build script.

```sh
xcrun simctl install booted build/Release/CouchDrumsIOS.app
xcrun simctl launch booted com.wustep.couchdrums.ios
```

The pad view, editor, JSON and mixer work independently of camera permission. Use a real iPhone for camera, mic, speaker and sensor timing checks. On the Round 3 host the SDK built successfully, but Xcode reported an older CoreSimulator service and a mismatched CoreDevice framework. A simulator launch remains unverified.

### Physical iPhone

1. Open `CouchDrums.xcodeproj`. Add your Apple ID under Xcode Settings → Accounts.
2. Select the CouchDrumsIOS target, open Signing & Capabilities, enable automatic signing and choose your team. Use a unique bundle identifier for that team if Xcode requests one.
3. Connect and trust the iPhone. Enable Developer Mode in Privacy & Security if prompted. Choose the phone as the run destination and run the CouchDrumsIOS scheme.
4. Grant camera and microphone access for live playing. Grant Local Network access on both devices when pairing. The iPhone works on its own in portrait orientation.

## Play and calibrate

- Tap the illustrated pads or use **Q W E**, **A S D** and **Z X C** for the first three rows on Mac. Space toggles live play. The illuminated rim marks the latest pad. The history strip shows the latest velocity and recent hits.
- Choose **Couch** or **Tabletop** at top left. Set the camera on a steady surface with the strike areas in view. Choose **Go live**. On Mac, Automatic tries Continuity Camera first. The settings panel also lists individual cameras.
- Choose **Zones** to select and move a polygon. Drag a selected corner to reshape it. Choose **Add zone**, tap three or more corners, then **Close shape**. Select the zone name to rename, assign or remove it. **Re-anchor** keeps the tracked positions and learns fresh visual features. Texture helps. Reposition the corners manually after a large move.
- Switch sound settings at the top. Choose **Mix** on Mac or the sliders on iPhone for kit selection, per-zone assignments, tuning in semitones, level, pan and velocity controls. **Duplicate setting** creates a separate mix. **Import sample** decodes up to ten seconds of audio supported by AVAudioFile, using the first channel. Importing a new file briefly stops the graph. Switching prepared settings is live.
- Set **Soft** just above the quiet floor and **Hard** at a firm strike. Smaller curve values lift light hits. A single threshold controls mic sensitivity. Once the camera chooses the chord and the mic accepts a strike, a note below its soft floor plays at velocity 1. For pillows and quiet kicks, select **Camera only** globally or for an individual zone. Broad movement can cause extra camera-only notes. The gear opens input, latency, calibration and sensor controls.
- With speakers at playing volume, run **Measure with a click** in a quiet room. This estimates acoustic delay and gain for the output-aware gate. Repeat after changing devices, volume or placement. Use **Test DSP scheduling** to play a calibration click and a verification click. The DSP badge also updates on normal mic hits. The Audio timing section separates callback scheduling from hardware latency.
- Set **Camera lag** to zero for automatic frame age or run **Calibrate with three claps**. Clap visibly over a zone three times, about a second apart. **Look-ahead** gives vision longer to select a zone and delays playback. Start at zero.
- **Virtual MIDI source** publishes General MIDI percussion notes on channel 10. Select Couch Drums as an input in your DAW. Local audio continues.
- Setups save automatically under Application Support/CouchDrums. Use **Save copy** for another layout or **Export JSON** for a portable copy including imported audio. Import makes a new setup. Only share samples you have rights to distribute.

### Mac Sensor Mode

Connect both devices to the same trusted Wi-Fi network. Select the same setup on both devices, using JSON export for custom zones. In Mac settings choose **Pair an iPhone**. Enter the six-digit code in iPhone settings and select **Connect to Mac**. Wait for **Paired**. Detection runs on the phone and sound plays on the Mac. Choose **Play on iPhone** to disconnect.

Bonjour discovers `_couchdrum._udp`. NWConnection sends versioned hit datagrams with sequence, zone ID, instrument and velocity. The receiver ignores repeated and out-of-order packets. It matches zone ID first and falls back to the instrument. The room code prevents accidental pairing. Packets are unencrypted. No camera frames, audio or custom samples travel over this link. A lost datagram loses a hit. The phone retains a local rendering envelope for bleed prediction, so use matching mixes and account for network and Mac speaker delay in the return setting.

## Reading the latency numbers

- **DSP scheduling** measures the first threshold-crossing mic sample timestamp to the first output buffer scheduled with the voice. This includes callback timing, queue wait and any look-ahead. The input-to-output buffer interval starts at the beginning of the mic buffer and can be up to one quantum longer. Neither metric measures physical sound propagation.
- **Mac hardware** uses the active AUHAL device IDs. For each direction we sum `kAudioDevicePropertyLatency` and `kAudioStreamPropertyLatency` on the routed channels, then divide by that device’s sample rate. We read `kAudioDevicePropertySafetyOffset` separately. The input and output [HAL timestamps](https://developer.apple.com/documentation/coreaudio/audiodeviceioproc) already span the scheduling margins. **Estimated round trip = DSP scheduling + input hardware + output hardware**. Adding the safety offsets or the buffers again would double count them. Missing properties suppress the estimate. iPhone reports AVAudioSession I/O separately.
- **Acoustic return** measures the time from a scheduled speaker click to the peak recorded by the mic. This includes hardware, air travel and room response. It calibrates bleed rejection and stays separate from the estimate.

On the test Mac at 48 kHz, the two hardware paths totalled 46.15 ms, with another 2.00 ms of safety margins inside the DSP interval. Three verified 32-frame runs gave 2.94–3.60 ms median DSP scheduling and **49.08–49.74 ms estimated round trip**. Acoustic peaks were around 47.4–47.6 ms. Results depend on the route. Physical impact-to-sound timing requires an independent measurement.

## Evaluation

The CLI uses FFmpeg on PATH for movies and external audio. Label extraction also needs Python 3 with NumPy. Keep videos and personal recordings outside Git. The fixture is local and ignored.

```sh
swift build -c release --product couch-drums-eval
bin="$(swift build -c release --show-bin-path)/couch-drums-eval"
"$bin" fixture fixtures/couch-drums.mp4 --split dev --matrix
"$bin" fixture fixtures/couch-drums.mp4 --split heldout --model temporal --delay 50
"$bin" fixture fixtures/couch-drums.mp4 --split heldout --model flow --delay 50 --no-prediction
"$bin" fixture fixtures/couch-drums.mp4 --compare --matrix --pose
"$bin" fixture fixtures/couch-drums.mp4 --quantum 32 --delay 35 --lookahead 10
"$bin" synthetic --compare --save build/scenes
"$bin" synthetic --challenge --compare --matrix
"$bin" session build/scenes/scene-0.drumsession
"$bin" latency 32
"$bin" latency 64
```

`./scripts/evaluate.sh` runs Release tests, synthetic comparisons and the fixture comparison. Add `--matrix` to print the actual timing assignment by reference zone, including dropped labels, extra predictions and complete simultaneous groups. The additional `synthetic --challenge` scenes mix irregular intervals and kick-plus-hand pairs. The separate latency command uses the default mic and speakers and saves no audio. Five clicks calibrate the median return delay and level. The command checks all 12 triggered responses against that delay and exits with an error on missing or off-time responses. The drop count covers application queues. Grant mic permission to the requesting process. Use a quiet room and an audible, comfortable volume. macOS buffer changes are device-wide. The app restores the prior size on normal stop if nobody else has changed it.

For every model the camera alone chooses the complete chord. The mic supplies onset times and velocities. Neither the rendered drum timbre nor mic cadence enters routing. The default `temporal` model uses shared per-zone motion features, trained only on the first 314 strikes. `regional` retains the Round 2 pre-audio proposal. `flow` adds hand and foot separation plus visual repetition. Camera-only mode skips the microphone entirely for detection.

The [frozen protocol](eval/ROUND-3-PROTOCOL.md) documents training, the 38.766667 s cutoff and the selection rule. The dev command limits FFmpeg output at the cut. Held-out runs replay causally from the start and score only the last 210 strikes. `--sweep` produces CSV for each model at 0, 30, 50 and 80 ms, with and without prediction. Run the full comparison and recompute the summary with NumPy as follows.

```sh
./scripts/sweep.sh fixtures/couch-drums.mp4 build/r3/results
python3 eval/summarize.py build/r3/results
```

To regenerate the overlay labels, use the original 2560 × 1440, 60 fps file and the exact layout below. The script checks the decoded counter against the cumulative strike count through the last strike. It fails if that check fails.

```sh
python3 eval/extract.py fixtures/couch-drums.mp4 --output build/recheck.json
cmp build/recheck.json eval/labels/couch-drums-labels.json
```

Only the top-left 1534 × 718 crop, reduced to 320 × 150 luma, and the 48 kHz mono downmix enter the detector. The evaluation compares its output with the separate labels. The fixture contains a produced soundtrack. Its signal conditions differ from a raw room mic. The reference couch template was adjusted on this clip, so treat the results as a development baseline.

### Offscreen screenshots

After a Release Mac build, run `./scripts/render.sh`. Pass an optional measured DSP scheduling time in milliseconds to show the Mac badge, for example `./scripts/render.sh 3.597`. The renderer uses the shared SwiftUI views, an excerpt of the labeled velocities, and the iPhone portrait content area. It runs on Mac without a camera, user library or simulator. Both PNGs are local under `build/screenshots/` as `r3-mac.png` and `r3-ios.png`.

### Add a guided take

Select **Mic + camera**, go live and finish editing. Choose the record-circle **Guide** control, then play each prompt once as the marker fills. The standard sequence is eight snare hits, eight hi-hats and eight right kicks. The app saves a folder in Documents/Couch Drums. On iPhone, move the folder from Files or use Finder file sharing. The take contains private audio and low-resolution camera frames.

```sh
"$bin" session "$HOME/Documents/Couch Drums/Take-1234567890.drumsession" --compare
```

For a repeatable check without hardware, use a new output path. Generated frames and impulses pass through the shared tracker, mixer, recording rings, prompt labeller and replay. This check never opens the mic or camera.

```sh
"$bin" guided-check build/r3/check.drumsession
"$bin" session build/r3/check.drumsession --compare --matrix
```

Each folder contains a `session.json` setup, frame and event timeline, `camera.gray` luma frames, `mic.f32` mono PCM, and `speaker.f32` time-aligned output envelope. New recordings also store the peak first difference in `slope.f32` to distinguish sharp taps from bass-heavy returns. Older bundles use the level gate alone. Synthetic bundles mark `speaker.f32` as raw monitor PCM. Float data is little-endian. Replay uses recorded frame arrivals and the detector block size by default. The CLI reports both original scheduled output and recomputed results when available. Prompt labels use a separate peak-rise search within 270 ms of each cue. Silent prompts are skipped. Review these approximate labels before treating them as reference data.

### Optional ENST-Drums adapter and rights

Keep licensed material outside the repository. Pass explicit paths to one local audio mix and its matching annotation. Optionally supply the corresponding front or side video. This example assumes an extracted drummer folder. Replace the stem and video path with the names in your distribution.

```sh
root="$HOME/Datasets/ENST-Drums/drummer_1"
stem="your-take-stem"
"$bin" enst "$root/audio/wet_mix/$stem.wav" "$root/annotation/$stem.txt" \
    --video "$root/video/angle_1/$stem.avi"
./scripts/check-enst.sh   # generated test data only
```

The [original paper, §2.4 and Table 2](https://perso.telecom-paristech.fr/grichard/Publications/ISMIR2006_Gillet.pdf#page=2) describes one time/event pair per entry. The loader accepts whitespace-separated seconds and code, such as `0.125 bd` or `0.125 rc3`, and preserves simultaneous hits and numbered cymbals. Blank lines and `#` comments are allowed. Malformed entries fail with a line number. FFmpeg reads the first audio stream as 48 kHz mono and checks that the optional video’s first frame decodes. Only onset timing is scored. Camera angles lack a shared pad layout, and one mic onset can match only one member of a simultaneous group. Round 3 tested generated annotations, clicks and blank video. No ENST copy was available locally.

Use the terms for the release you acquired.

- [Zenodo v2, July 23, 2026](https://zenodo.org/records/21506051) identifies the release as **CC BY-NC-ND 4.0** and asks for research use only, no commercial use, and citation of the dataset and paper. The [full license](https://creativecommons.org/licenses/by-nc-nd/4.0/legalcode.en) allows noncommercial copying and sharing with attribution, the license link and applicable notices, including indications of modifications. Adaptations may be made privately for noncommercial purposes but cannot be shared under that license. Retain all required notices and impose no additional legal or technical restrictions.
- The [legacy Télécom Paris distribution](https://perso.telecom-paristech.fr/grichard/ENST-drums/) has a separate [user agreement](https://perso.telecom-paristech.fr/grichard/ENST-drums/ENST_Drums_License.pdf). Sign and return it for acceptance. Use is personal, nonexclusive and scientific. Protect credentials and confidentiality, prevent third-party access and redistribution, obtain prior consent for commercial use and prior written consent for modifications or derivatives, and include the Article 8-2 reference in public work. French law governs that agreement.

Cite [ENST-Drums](https://doi.org/10.5281/zenodo.21506051) and Olivier Gillet and Gaël Richard, *ENST-Drums: an extensive audio-visual database for drum signals processing*, Proceedings of the 7th International Conference on Music Information Retrieval, ISMIR 2006, Victoria, Canada. This repository includes no ENST recordings or annotations.

### Kit rights

Metal, Acoustic and Electronic use original procedural percussion in `Sources/DrumDSP/Engine.c`. Each kit has nine voices, three velocity layers and three alternates per layer. The sounds use decaying modal oscillators, filtered noise and inharmonic partials. No third-party samples or recordings are embedded. The original inspiration video and its soundtrack remain with their respective owners.

## Source map

| Path | Responsibility |
| --- | --- |
| `Sources/CouchDrumsCore` | Swift setup models, camera, motion and pose, audio control, MIDI, networking, sessions and evaluation |
| `Sources/DrumDSP` | C onset detector, speaker reference, mixer and HAL callbacks plus AVAudioEngine node blocks |
| `Apps` | Shared SwiftUI controls, platform preview layers and app lifecycle |
| `Sources/DrumsEval` | CLI, FFmpeg adapter and acoustic benchmark |
| `eval` | Overlay extractor, reference labels and measurement reports |
| `Tests/CouchDrumsCoreTests` | DSP, geometry, motion, persistence, packet, session and end-to-end tests |
