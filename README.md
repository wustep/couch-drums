# Couch Drums

Play a couch, desk, stack of books or floor with sticks, hands or feet. The Mac and iPhone apps share a Swift package, a native audio engine, a polygon editor and the same setup files. Tap the illustrated pads to try the kits without enabling the camera.

**[Round 5 results](eval/ROUND-5.md) · release blocked.** The local prototype recovered 34 of 40 held-out snare hits and 19 of 24 chords at zero camera lag. It still plays extra notes, missed the only Crash 1 and loses chords with late frames. The [release checks](eval/ROUND-5-PROTOCOL.md) run on every supported zone. Earlier reports cover [hardware and external data](eval/ROUND-4.md), [vision isolation](eval/ROUND-3.md), [fusion](eval/ROUND-2.md) and the [first baseline](eval/ROUND-1.md).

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

The pad view, editor, JSON and mixer work independently of camera permission. Use a real iPhone for camera, mic, speaker and sensor timing checks. On the Round 4 host the SDK built successfully, but Xcode reported an older CoreSimulator service and a mismatched CoreDevice framework. A simulator launch remains unverified.

### Physical iPhone

1. Open `CouchDrums.xcodeproj`. Add your Apple ID under Xcode Settings → Accounts.
2. Select the CouchDrumsIOS target, open Signing & Capabilities, enable automatic signing and choose your team. Use a unique bundle identifier for that team if Xcode requests one.
3. Connect and trust the iPhone. Enable Developer Mode in Privacy & Security if prompted. Choose the phone as the run destination and run the CouchDrumsIOS scheme.
4. Grant camera and microphone access for live playing. Grant Local Network access on both devices when pairing. The iPhone works independently in portrait or either landscape orientation. Prop the phone up in landscape before drawing zones. Changing frame dimensions ends a guided take.

## Play and calibrate

- Tap the illustrated pads or use **Q W E**, **A S D** and **Z X C** for the first three rows on Mac. Space toggles live play. The illuminated rim marks the latest pad. The history strip shows the latest velocity and recent hits.
- Choose **Couch** or **Tabletop** at top left. Set the camera on a steady surface with the strike areas in view. Choose **Go live**. On Mac, Automatic tries Continuity Camera first. The settings panel also lists individual cameras.
- Choose **Zones** to select and move a polygon. Drag a selected corner to reshape it. Choose **Add zone**, tap three or more corners, then **Close shape**. Select the zone name to rename, assign or remove it. **Re-anchor** keeps the tracked positions and learns fresh visual features. Texture helps. Reposition the corners manually after a large move.
- Switch sound settings at the top. Choose **Mix** on Mac or the sliders on iPhone for kit selection, per-zone assignments, tuning in semitones, level, pan and velocity controls. **Duplicate setting** creates a separate mix. **Import sample** decodes up to ten seconds of audio supported by AVAudioFile, using the first channel. Importing a new file briefly stops the graph. Switching prepared settings is live.
- Set **Soft** just above the quiet floor and **Hard** at a firm strike. Smaller curve values lift light hits. A single threshold controls mic sensitivity. Once the camera chooses the chord and the mic accepts a strike, a note below its soft floor plays at velocity 1. For pillows and quiet kicks, select **Camera only** globally or for an individual zone. Broad movement can cause extra camera-only notes. The gear opens input, latency, calibration and sensor controls.
- On first launch, **Set up live play** explains permissions and starts three optional calibration steps. **Try the pads first** needs neither permission. Return through **Quick start** in Settings, under Connect on iPhone. Denying camera access leaves the pads available. Denying the mic keeps camera play available without changing your preferred trigger. Use **Open Settings** to grant access, then restart live play.
- **Audio** selects a Mac input and output by persistent device ID or follows the system defaults. Choose 32, 64, 128 or 256 requested frames. Hardware may negotiate a different size. The active route shows the actual render quantum. Adjust master volume, toggle speaker rejection and set its strength. Run **Measure return** in a quiet room at playing volume after any change of speaker, device or placement. **Test** plays two short audible clicks to check the return and scheduling. Move the speakers away from the mic if it retriggers.
- **Camera** selects a device, mirrors the preview and toggles polygons and anchoring. Mirroring keeps saved coordinates and touch targets aligned. Play and editing show the full camera frame. In portrait, a wide feed leaves room for tactile pads below it. Set camera lag to zero for measured frame age or clap visibly over a zone three times, about a second apart. A disconnected or stalled camera, audio interruption or route loss stops capture. Reconnect or choose a working device, then tap **Go live**.
- **Playing** controls the trigger, sensitivity, threshold, retrigger guard and look-ahead. Sensitivity is the inverse log scale of the same threshold. A shorter guard allows closer hits and may admit echoes. Look-ahead starts at zero. More delay buys fresher camera frames. Choose a zone and play two soft and two firm taps to learn its velocity range. This does not train timbre or change zone selection.
- **Learn a surface** in Playing uses the selected zone. Go live with the mic, choose **Six taps**, then play six separated strikes in view. The setup remembers a motion template and a mic signature. Repeat per surface. A missing visual window leaves the mic profile available. **Forget this surface** clears both. Repeat after moving the camera, changing the mic or replacing an object.
- **Use surface audio** starts off. It requires at least two learned, mic-enabled zones. It collects 5 ms of attack and can change a single uncertain route, adding the capture window and a control queue wait. It leaves visual chords intact. Guided recording and all offline replay bypass this classifier. A JSON import clears mic profiles and consent so a new device needs its own calibration. Local calibration stores numerical features only.
- **Practice** sets a 30–300 BPM metronome, click volume and optional four-beat count-in. The transport metronome works with the pads too. Use **Guide** for recording. **Connect** controls Mac Sensor Mode and a virtual CoreMIDI source on channel 10. Select Couch Drums in your DAW. Source active means the virtual endpoint was created. DAW reception is separate.
- Device choices, preview controls, buffer request, volumes, BPM and count-in are local preferences. Detection and zone calibration travel with each setup. Live capture, network pairing, MIDI and audible clicks start off. **Reset to Defaults** stops the session and resets device choices, detection and calibration for the current setup while preserving saved kits, samples and polygons.
- Setups save automatically under Application Support/CouchDrums. Use **Save copy** for another layout or **Export JSON** for a portable copy including imported audio. Import makes a new setup. Only share samples you have rights to distribute.

### Mac Sensor Mode

Connect both devices to the same trusted Wi-Fi network. Select the same setup on both devices, using JSON export for custom zones. In Mac settings choose **Pair an iPhone**. Enter the six-digit code in iPhone settings and select **Connect to Mac**. Wait for **Paired** on both screens. The phone keeps local sound until acknowledgement, then sends its detected hits to the Mac and mutes its speaker. A lost heartbeat returns it to local sound during reconnection. Check the code and Local Network permissions if pairing stalls. Choose **Play on iPhone** to disconnect. Starting Mac camera capture stops Mac receiver mode.

Run `.build/release/couch-drums-eval sensor-check` to advertise and discover a local service and send 32 quiet hits to the Mac output. The process uses the discovered port on loopback for its own service. A remote device uses the Bonjour endpoint directly. The [local measurements](eval/r5/sensor.txt) exclude Wi-Fi, phone capture, phone polling and the physical speaker delay. Verify those on a physical iPhone.

Bonjour discovers `_couchdrum._udp`. NWConnection sends versioned hit datagrams with sequence, zone ID, instrument and velocity. The receiver ignores repeated and out-of-order packets. It matches zone ID first and falls back to the instrument. The room code prevents accidental pairing. Packets are unencrypted. No camera frames, audio or custom samples travel over this link. A lost datagram loses a hit. The phone retains a local rendering envelope for bleed prediction, so use matching mixes and account for network and Mac speaker delay in the return setting.

## Reading the latency numbers

- **DSP scheduling** measures the first threshold-crossing mic sample timestamp to the first output buffer scheduled with the voice. This includes callback timing, queue wait and any look-ahead. The input-to-output buffer interval starts at the beginning of the mic buffer and can be up to one quantum longer. Neither metric measures physical sound propagation.
- **Mac hardware** uses the active AUHAL device IDs. For each direction we sum `kAudioDevicePropertyLatency` and `kAudioStreamPropertyLatency` on the routed channels, then divide by that device’s sample rate. We read `kAudioDevicePropertySafetyOffset` separately. The input and output [HAL timestamps](https://developer.apple.com/documentation/coreaudio/audiodeviceioproc) already span the scheduling margins. **Estimated round trip = DSP scheduling + input hardware + output hardware**. Adding the safety offsets or the buffers again would double count them. Missing properties suppress the estimate. On iPhone the estimate uses the active AVAudioSession input and output latency reports. Physical iPhone timing remains unverified.
- **Acoustic return** measures the time from a scheduled speaker click to the peak recorded by the mic. This includes hardware, air travel and room response. It calibrates bleed rejection and stays separate from the estimate.

The live waveform badge shows the estimated **total** on verified mic hits. A camera icon shows frame age when no round trip is known. On the test Mac at 48 kHz, input contributed 30.52 ms and output 15.63 ms. Two 32-frame trials measured 3.14 and 3.63 ms median scheduling, **49.29 and 49.78 ms estimated total**, and about 47.6 ms acoustic return. The 2.00 ms safety margins are already reflected in scheduling. A temporary private aggregate did not shorten the hardware path. See the [trial log](eval/r4/audio.txt). Physical impact-to-sound timing requires an independent measurement.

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
"$bin" latency 32 --aggregate
```

`./scripts/evaluate.sh` runs Release tests, synthetic comparisons and the fixture comparison. Add `--matrix` to print the actual timing assignment by reference zone, including dropped labels, extra predictions and complete simultaneous groups. The additional `synthetic --challenge` scenes mix irregular intervals and kick-plus-hand pairs. The separate latency command uses the default mic and speakers and saves no audio. Five clicks calibrate the median return delay and level. The command checks all 12 triggered responses against that delay and exits with an error on missing or off-time responses. The drop count covers application queues. Grant mic permission to the requesting process. Use a quiet room and an audible, comfortable volume. macOS buffer changes are device-wide. The app restores the prior size on normal stop if nobody else has changed it. The aggregate comparison uses distinct default input and output devices, creates a private aggregate, destroys it on exit and checks the default routes and buffer sizes. It does not set a new default device or change microphone mode.

In replay the camera alone routes notes. The rendered soundtrack supplies onset timing and velocity. The `automatic` tracker combines local directional fields at multiple times with separate hand and pedal scores. It retains geometric tracking for isolated tips. The `round4` switch is available as a control. A separate onset F1 compares raw detector times against distinct strike groups. Note F1 counts emitted voices and can vary with camera lag. Macro accuracy averages correct notes divided by all reference notes per supported zone. A silent pad scores zero. See [Round 5](eval/ROUND-5.md) for the full scoring definitions and limits.

### Round 5 development and release checks

Use Python 3 and NumPy for training. The following development exports stop at 38.766667 s with no PCM. The trainer writes the generated Swift coefficients, CV table and local setup templates. Rebuild after fitting. The contact sheets are diagnostics and need ImageMagick, FFmpeg and the local movie.

```sh
mkdir -p build/r5
bin=.build/release/couch-drums-eval
movie=fixtures/couch-drums.mp4
"$bin" training "$movie" build/r5/dev.json
"$bin" fields "$movie" build/r5/dev.f32
"$bin" landmarks "$movie"
python3 eval/limbs.py
swift build -c release
"$bin" surfaces
"$bin" fixture "$movie" --audit build/r5/audit.csv
./scripts/contacts.sh "$movie"
python3 eval/polygons.py
```

Freeze before scoring. Run `./scripts/release-check.sh` on a candidate to test and evaluate the automatic route on the held-out fixture and six synthetic scenes at four delays. It exits nonzero on missing results or failed floors. For the archived Round 5 scores, run `python3 eval/release.py` and expect `RELEASE BLOCKED`. `python3 eval/round5_summary.py` reproduces the report tables. To include the guided challenger in a final sweep, use `"$bin" fixture "$movie" --split all --sweep --r5 --profiles build/r5/profiles.json`. The separate `surfaces` experiment takes no recording as input.

### Historical comparisons

Use commit `4c0ce77` to reproduce the original Round 4 matcher and dispatch policy. The current matcher prioritizes correct simultaneous voices before assigning substitutions.

The [frozen Round 4 protocol](eval/ROUND-4-PROTOCOL.md) uses five time blocks within the first 314 strikes. Development decoding ends at 38.766667 s. Final scoring preserves causal pre-roll and partitions the last 210 strikes before matching. The offline experiment can see the future and never routes live audio. Reproduce the comparisons from the repository root.

```sh
mkdir -p build/r4
movie=fixtures/couch-drums.mp4
"$bin" training "$movie" build/r4/dev.json
python3 -m unittest discover -s eval -p test_validation.py
python3 eval/validate.py build/r4/dev.json --output build/r4/weights.swift
cmp build/r4/weights.swift Sources/CouchDrumsCore/MotionWeights.swift
./scripts/sweep.sh "$movie" build/r4/results
python3 eval/gate.py build/r4/results
python3 eval/round4_summary.py build/r4/results
"$bin" vision-trace "$movie" build/r4/trace.json
python3 eval/offline.py build/r4/dev.json build/r4/trace.json build/r4/routes.json
"$bin" ceiling "$movie" build/r4/routes.json
```

To regenerate the overlay labels, use the original 2560 × 1440, 60 fps file and the exact layout below. The script checks the decoded counter against the cumulative strike count through the last strike. It fails if that check fails.

```sh
python3 eval/extract.py fixtures/couch-drums.mp4 --output build/recheck.json
cmp build/recheck.json eval/labels/couch-drums-labels.json
```

Only the top-left 1534 × 718 crop, reduced to 320 × 150 luma, and the 48 kHz mono downmix enter the detector. The evaluation compares its output with the separate labels. The fixture contains a produced soundtrack. Its signal conditions differ from a raw room mic. The reference couch template was adjusted on this clip, so treat the results as a development baseline.

### Open surface-tapping footage

We used 70–110 s of Chiara ASMR’s [ASMR 1H of TAPPING NO TALKING](https://commons.wikimedia.org/wiki/File%3AASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm) on Wikimedia Commons. The file page lists [CC BY 3.0 Unported](https://creativecommons.org/licenses/by/3.0/) and flags external license review as pending. Credit Chiara ASMR, link the work and license, indicate edits and retain notices when reusing the material. No media is distributed here. The local test decodes the 480p transcode to 320 × 180 grayscale and 48 kHz mono. Only derived weak attack times are in Git.

```sh
mkdir -p build/eval-media
taps=build/eval-media/taps.webm
curl -L --fail --max-filesize 33554432 --range 0-16777215 \
  'https://upload.wikimedia.org/wikipedia/commons/transcoded/c/ce/ASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm/ASMR_1H_of_TAPPING_NO_TALKING_-_to_STUDY%2C_WORK%2C_SLEEP.webm.480p.vp9.webm' -o "$taps"
python3 eval/paper_taps.py "$taps" build/eval-media/labels.json
"$bin" tapping "$taps" build/eval-media/labels.json
```

The range fetch avoids downloading an hour of video. FFmpeg may warn about the truncated container after the excerpt. Positive spectral flux on the audio supplies weak labels independently of the live detector. This one-surface test scores timing only. See the [protocol and limitations](eval/ROUND-4.md#real-paper-taps).

### Offscreen screenshots

Run `./scripts/render.sh` after the Release Mac build with the fixture present. It extracts frame 971, removes the source caption by cropping the camera area, and transforms the original polygons into preview coordinates. Shared SwiftUI views draw `r5-mac-live.png`, `r5-ios-live.png`, `r5-ios-landscape.png`, `r5-mac-settings.png` and `r5-ios-settings.png` under `build/screenshots/`. These are Mac-hosted offscreen previews. The desktop uses the measured [Round 5 Mac trial](eval/r5/audio.txt) and the iPhone layout leaves device timing unavailable.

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
