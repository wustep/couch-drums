# Couch Drums

Play a couch, desk, stack of books or floor with sticks, hands or feet. The Mac and iPhone apps share a Swift package, a native audio engine, a polygon editor and the same setup files. Tap the illustrated pads to try the kits without enabling the camera.

[Round 2 results](eval/ROUND-2.md) compare the new detector with the [Round 1 baseline](eval/ROUND-1.md). The comparison includes the 524-hit fixture, per-zone errors, camera delay, synthetic rolls and chords, and 32-frame Mac audio timing.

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

The pad view, editor, JSON and mixer work independently of camera permission. Use a real iPhone for camera, mic, speaker and sensor timing checks. On the Round 1 host the SDK built successfully, but Xcode reported an older CoreSimulator service and a mismatched CoreDevice framework. A simulator launch remains unverified.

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
- Set **Soft** just above the quiet floor and **Hard** at a firm strike. Smaller curve values lift light hits. A single threshold controls mic sensitivity. For pillows and quiet kicks, select **Camera only** globally or for an individual zone. Broad movement can cause extra camera-only notes. The gear opens input, latency, calibration and sensor controls.
- With speakers at playing volume, run **Measure with a click** in a quiet room. This estimates acoustic delay and gain for the output-aware gate. Repeat after changing devices, volume or placement. Use **Test mic to output** for a live response time. The meter also updates on each normal mic hit.
- Set **Camera lag** to zero for automatic frame age or run **Calibrate with three claps**. Clap visibly over a zone three times, about a second apart. **Look-ahead** gives vision longer to select a zone and delays playback. Start at zero.
- **Virtual MIDI source** publishes General MIDI percussion notes on channel 10. Select Couch Drums as an input in your DAW. Local audio continues.
- Setups save automatically under Application Support/CouchDrums. Use **Save copy** for another layout or **Export JSON** for a portable copy including imported audio. Import makes a new setup. Only share samples you have rights to distribute.

### Mac Sensor Mode

Connect both devices to the same trusted Wi-Fi network. Select the same setup on both devices, using JSON export for custom zones. In Mac settings choose **Pair an iPhone**. Enter the six-digit code in iPhone settings and select **Connect to Mac**. Wait for **Paired**. Detection runs on the phone and sound plays on the Mac. Choose **Play on iPhone** to disconnect.

Bonjour discovers `_couchdrum._udp`. NWConnection sends versioned hit datagrams with sequence, zone ID, instrument and velocity. The receiver ignores repeated and out-of-order packets. It matches zone ID first and falls back to the instrument. The room code prevents accidental pairing. Packets are unencrypted. No camera frames, audio or custom samples travel over this link. A lost datagram loses a hit. The phone retains a local rendering envelope for bleed prediction, so use matching mixes and account for network and Mac speaker delay in the return setting.

## Evaluation

The CLI uses FFmpeg on PATH for movies and external audio. Label extraction also needs Python 3 with NumPy. Keep videos and personal recordings outside Git. The fixture is local and ignored.

```sh
swift build -c release --product couch-drums-eval
bin="$(swift build -c release --show-bin-path)/couch-drums-eval"
"$bin" fixture fixtures/couch-drums.mp4 --compare --matrix --pose
"$bin" fixture fixtures/couch-drums.mp4 --quantum 32 --delay 35 --lookahead 10
"$bin" synthetic --compare --save build/scenes
"$bin" synthetic --challenge --compare --matrix
"$bin" session build/scenes/scene-0.drumsession
"$bin" latency 32
"$bin" latency 64
```

`./scripts/evaluate.sh` runs Release tests, synthetic comparisons and the fixture comparison. Add `--matrix` to print the actual timing assignment by reference zone, including dropped labels, extra predictions and complete simultaneous groups. The additional `synthetic --challenge` scenes mix irregular intervals and kick-plus-hand pairs. The separate latency command uses the default mic and speakers, plays short clicks and responses, and saves no audio. Grant mic permission to the requesting process. Use a quiet room and an audible, comfortable volume. macOS buffer changes are device-wide. The app restores the prior size on normal stop if nobody else has changed it.

To regenerate the overlay labels, use the original 2560 × 1440, 60 fps file and the exact layout below. The script checks the decoded counter against the cumulative strike count through the last strike. It fails if that check fails.

```sh
python3 eval/extract.py fixtures/couch-drums.mp4 --output build/recheck.json
cmp build/recheck.json eval/labels/couch-drums-labels.json
```

Only the top-left 1534 × 718 crop, reduced to 320 × 150 luma, and the 48 kHz mono downmix enter the detector. The evaluation compares its output with the separate labels. The fixture contains a produced soundtrack. Its signal conditions differ from a raw room mic. The reference couch template was adjusted on this clip, so treat the results as a development baseline.

### Offscreen screenshots

After a Release Mac build, run `./scripts/render.sh`. Pass an optional measured latency in milliseconds to show the Mac badge, for example `./scripts/render.sh 3.73`. The renderer uses the shared SwiftUI views, an excerpt of the labeled velocities, and the iPhone portrait content area. It runs on Mac without a camera, user library or simulator. Both PNGs are local under `build/screenshots/` as `r2-mac.png` and `r2-ios.png`.

### Add a guided take

Select **Mic + camera**, go live and finish editing. Choose the record-circle **Guide** control, then play each prompt once as the marker fills. The standard sequence is eight snare hits, eight hi-hats and eight right kicks. The app saves a folder in Documents/Couch Drums. On iPhone, move the folder from Files or use Finder file sharing. The take contains private audio and low-resolution camera frames.

```sh
"$bin" session "$HOME/Documents/Couch Drums/Take-1234567890.drumsession" --compare
```

Each folder contains a `session.json` setup, frame and event timeline, `camera.gray` luma frames, `mic.f32` mono PCM, and `speaker.f32` time-aligned output envelope. New recordings also store the peak first difference in `slope.f32` to distinguish sharp taps from bass-heavy returns. Older bundles use the level gate alone. Synthetic bundles mark `speaker.f32` as raw monitor PCM. Float data is little-endian. Replay uses recorded frame arrivals and the detector block size by default. The CLI reports both original scheduled output and recomputed results when available. Prompt labels use a separate peak-rise search within 270 ms of each cue. Silent prompts are skipped. Review these approximate labels before treating them as reference data.

### Optional ENST-Drums adapter and rights

For an authorized local copy, supply one audio file and its matching text annotation file with seconds and an instrument code separated by whitespace. This adapter scores onset timing only and preserves simultaneous entries.

```sh
"$bin" enst /path/to/audio.wav /path/to/annotation.txt
```

Read the [Télécom Paris dataset page](https://adasp.telecom-paris.fr/resources/2009-11-25-enst-drums/) and [ENST-Drums user license](https://perso.telecom-paristech.fr/grichard/ENST-drums/ENST_Drums_License.pdf) before obtaining or using the data. The agreement requires signing and returning the license and limits use to personal scientific work. It requires confidentiality and attribution, restricts sharing and commercial use, and requires prior written permission for modification or derivatives. Keep the material local. This repository includes no ENST recordings or annotations.

Dataset citation — O. Gillet and G. Richard, *ENST-Drums: an extensive audio-visual database for drum signals processing*, ISMIR 2006, Victoria, Canada.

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
