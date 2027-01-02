# Couch Drums

Play a couch, desk, stack of books or floor with sticks, hands or feet. The Mac and iPhone apps share a Swift package, a native audio engine, a polygon editor and the same setup files. Tap the illustrated pads to try the kits without enabling the camera.

### Try it

- **[Loop one bar](eval/ROUND-20.md)** on the pad screen. Your first hit starts the four beats. Play along when the bar repeats, or [save the loop as MIDI](eval/ROUND-37.md).
- **[Pair check](eval/ROUND-35.md)** under **Settings → Practice** to see which pads get confused. Relearn one pad and repeat the same check.
- **[Record MIDI](eval/ROUND-17.md)** saves pad performances for a DAW. During live play, **[Record MIDI only](eval/ROUND-44.md)** saves the triggered notes without storing audio or video.
- Try the softer **[Felt kit](eval/ROUND-16.md)** and **[position-sensitive pads](eval/ROUND-14.md)**. The **[beat guide](eval/ROUND-15.md)** shows when strikes land against the metronome.

**[Summary of the Opus rounds](eval/OPUS.md)** and what to try first on a real device.

**[Camera accuracy on unfamiliar tabletops](eval/ROUND-46.md) still blocks release.** Across nine real excerpts, the default camera got 108 of 277 notes right with 64-frame audio blocks and 103 with 32-frame blocks, up from 90 and 85 in Round 28. All 18 gains at each size came from two exercises used in development, board edges and wood. Tile stayed at 3 of 10. Four of the nine recordings never finished their guide, which the live app would require. The five that did scored 87 of 168, and [the other four scored 21 of 109](eval/OPUS-4.md). Relearn both pads on older setups, check the [guide warnings](eval/ROUND-23.md) and try [Pair check](eval/ROUND-35.md) in your room.

[Round 21](eval/ROUND-21.md) tracks missed attacks and false triggers on scratches. The [Round 13 comparison](eval/ROUND-13.md) covers the edited couch clip, 15 indoor recordings, multi-limb scenes and the opt-in Ensemble tracker. Ensemble can recover quieter chords at the cost of stray notes. [Test in your own room](#check-accuracy-and-record-a-playtest) with a six-tap guide. R11 guides still work.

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

The checked-in Xcode project and shared schemes come from `project.yml`. Run `xcodegen generate` (tested with 2.49.1) after changing targets or app resources. The Swift package remains local.

### iOS privacy and packaging

`Apps/PrivacyInfo.xcprivacy` is an iOS app resource. `Studio` uses app-only defaults for preferences, the selected setup and welcome state (CA92.1). The audio engine, replay measurements and sensor timeout use monotonic clocks for local timing (35F9.1). Sensor messages carry no boot times. The app does not query file timestamps, disk capacity or the active keyboard list. The manifest declares no tracking or developer data collection.

To check an unsigned device build before signing, run the following from the repository root.

```sh
plutil -lint Apps/PrivacyInfo.xcprivacy
xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsIOS -configuration Release \
  -derivedDataPath build/DerivedPhone -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
cmp Apps/PrivacyInfo.xcprivacy build/DerivedPhone/Build/Products/Release-iphoneos/CouchDrumsIOS.app/PrivacyInfo.xcprivacy
```

After building both apps and the Release evaluator, run `python3 eval/check_bundles.py --device-app build/DerivedPhone/Build/Products/Release-iphoneos/CouchDrumsIOS.app` to check the device and simulator identifiers, privacy manifests and export key alongside the Mac build.

### iPhone Simulator

In Xcode, finish first-launch component installation, install a matching iOS Simulator runtime in Settings → Components, and boot an iPhone simulator. Run the CouchDrumsIOS scheme or install the simulator bundle after running the build script.

```sh
xcrun simctl install booted build/Release/CouchDrumsIOS.app
xcrun simctl launch booted com.wustep.couchdrums.ios
```

The pad view, editor, JSON and mixer work independently of camera permission. Use a real iPhone for camera, mic, speaker and sensor timing checks. On the Round 8 host the SDK built successfully, but Xcode reported an older CoreSimulator service and a mismatched CoreDevice framework. A simulator launch remains unverified.

### Physical iPhone

1. Open `CouchDrums.xcodeproj`. Add your Apple ID under Xcode Settings → Accounts.
2. Select the CouchDrumsIOS target, open Signing & Capabilities, enable automatic signing and choose your team. Use a unique bundle identifier for that team if Xcode requests one.
3. Connect and trust the iPhone. Enable Developer Mode in Privacy & Security if prompted. Choose the phone as the run destination and run the CouchDrumsIOS scheme.
4. Grant camera and microphone access for live playing. Grant Local Network access on both devices when pairing. The iPhone works independently in portrait or either landscape orientation. Prop the phone up in landscape before drawing outlines. Changing frame dimensions ends a guided take.

## Play and calibrate

- Tap the illustrated pads or use **Q W E**, **A S D** and **Z X C** for the first three rows on Mac. Space toggles live play. The illuminated rim marks the latest pad. The history strip shows the latest velocity and recent hits.
- Set a tempo in **Settings → Practice**, then tap **Loop** (the repeat arrows on small screens). The first pad or key starts one bar. The 16 lights show progress over four beats. Play freely on top when the bar repeats. The metronome can switch on and off without moving beat one. When the bar repeats, **[Save MIDI](eval/ROUND-37.md)** saves exactly four beats, including the quiet tail. Choose **Show MIDI** on Mac or **Share MIDI** on iPhone. Only the first 128 pad strikes in the original bar repeat and export. **Clear loop** stops playback and leaves saved files intact.
- Choose **Record MIDI**, play the pads or keyboard, then choose **Finish MIDI**. The file starts at the first strike and keeps the timing and velocity of each hit. Set the tempo in **Settings → Practice** before starting. The metronome can be on or off. On Mac use **Show in Finder** for the file in **Documents → Couch Drums**. On iPhone use the share button or look in **Files → On My iPhone → Couch Drums**.
- During live play, choose **Record → [Record MIDI only](eval/ROUND-44.md)**. Play freely, then choose **Finish MIDI**. The camera and mic keep working as before. Only a MIDI file is saved. This also works in camera-only mode. A partial file is labeled if live play is interrupted or events are lost.
- Choose **Fixed**, **Height** or **Center** beside the pad history or under **Settings → Playing → On-screen pads**. Fixed sends 100. Height gets louder toward the top. Center gets softer toward the rim. On iPhone a new finger can strike a pad while another is still touching it. On Mac, hold **Option** with a pad key for a soft hit or **Shift** for an accent. VoiceOver offers both actions on each pad. The setting stays on this device and leaves live strike calibration alone.
- Choose **Couch** (nine zones), **Starter** (five) or **Tabletop** at top left. Every layout is under **Setups → New**. Starter groups both foot positions into one sound. It scored lower on the existing couch performance. Set the camera on a steady surface with the strike areas in view. Choose **Go live**. On Mac, Automatic tries Continuity Camera first. The settings panel also lists individual cameras.
- Choose **Outlines** to select and move one. Drag a selected corner to reshape it. Choose **Add pad**, tap three or more corners, then **Close shape**. Select the pad name to rename, assign or delete it. **Re-anchor** keeps the tracked positions and learns fresh visual features. Texture helps. After a large camera move, choose **Move all** and drag once. Every outline moves along with what the camera learned for it.
- Switch kits at the top. Choose **Sounds** on Mac or the sliders on iPhone, then tap a pad to hear it and change its drum, volume, left and right, pitch in semitones and damping. The **…** menu beside the kit renames, duplicates or deletes it. **Drum → Use your own audio** decodes up to ten seconds of audio supported by AVAudioFile, using the first channel. Audio no pad uses is removed from the setup. Importing a new file briefly stops the graph. The engine prepares just the assigned instruments on first use and keeps them ready until the app quits. [Round 18 measurements](eval/ROUND-18.md) include initial setup and first kit switches. If an older setup has no **Felt** kit, add it from the kit list in **Sounds**. Your saved kits stay as they are.
- To shorten a ringing pad, select it in **Sounds** and raise **[Damping](eval/ROUND-43.md)**. The first 5 ms stay intact. Tap the pad again to hear it. Each pad and kit remembers its own value, including for imported audio. **Off** keeps the original sound.
- In **Settings → Playing**, four taps set a pad's soft and hard levels. To set them by hand, open **Advanced**. Put soft just above the quiet floor and hard at a firm strike. Smaller curve values lift light hits. Sensitivity sets the base mic threshold. Six-tap guides also set a minimum attack level, which drops briefly when a pad shows a fresh burst of motion. Once the camera chooses the chord and the mic accepts a strike, a note below its soft floor plays at velocity 1. For pillows and quiet kicks, select **Camera only** globally or for an individual pad. Broad movement can cause extra camera-only notes. The gear opens input, latency, calibration and sensor controls.
- On first launch, choose 2, 5 or 9 pads. **Set up live play** asks for the camera and mic, then walks through three steps you can skip: place the outlines, check the speaker and learn each pad. It ends at **Ready to play**, or says how many pads still need taps. **Try the pads first** needs neither permission. Return through **Quick start** in Settings, under Connect on iPhone. Denying camera access leaves the pads available. Denying the mic keeps camera play available without changing your preferred trigger. Use **Open Settings** to grant access, then restart live play.
- **Audio** selects a Mac input and output by persistent device ID or follows the system defaults. **Advanced** holds the buffer size (32, 64, 128 or 256 requested frames) and the speaker level and delay. Hardware may negotiate a different size. While live, Advanced shows the actual one. Adjust the volume and choose whether to **Ignore the app’s own sound**. Run **Check the speaker** at playing volume after any change of speaker, device or placement. It plays [3 to 12 clicks](eval/OPUS-14.md) until it recognizes them. **Test** plays two short audible clicks to check the return and scheduling. Move the speakers away from the mic if it retriggers.
- **Camera** selects a device, mirrors the preview and toggles outlines and following the camera if it gets knocked. If it moved too far to follow, a card says so. Mirroring keeps saved coordinates and touch targets aligned. Play and editing show the full camera frame. In portrait, a wide feed leaves room for tactile pads below it. Camera lag, under **Advanced**, is automatic and uses each frame’s own delay. If a camera doesn’t report when its frames were taken, you can clap over a pad three times instead. In [our replay test](eval/OPUS-9.md), claps rarely helped and sometimes hurt when frame times were available. Changing layout keeps the speaker result. A disconnected or stalled camera, audio interruption or route loss stops capture. Reconnect or choose a working device, then tap **Go live**.
- **[Live camera](eval/ROUND-38.md)** in **Settings → Camera** shows how many frames finish analysis per second, the average age of the latest available picture and the longest gap between updates. On Mac, click the frame rate above the preview. The target beside the camera name is the requested rate. Compare cameras under the same lighting and framing, then check the pads with real taps. These numbers measure image delivery only.
- **Playing** controls the trigger and sensitivity, and teaches or tunes one pad at a time. **Advanced** has the mic threshold, repeat guard, **Wait for camera**, velocity curve and surface audio. Sensitivity is the inverse log scale of the same threshold. The default guard is 16 ms. Hits within 60 ms also need a fresh attack above the decaying sound. Increase the guard if rebounds retrigger. **Wait for camera** starts at zero. More delay buys fresher camera frames. Choose a pad and play two soft and two firm taps to learn its velocity range. This does not train timbre or change zone selection.
- **Learn pads** appears above the live camera in Mic + camera mode. It is also the last step of first-run setup. Tap the highlighted surface six times, about half a second apart. After a clean pad, the guide [moves on by itself](eval/OPUS-11.md) after two seconds. If the guide stops hearing you, choose **[Hear softer taps](eval/OPUS-7.md)**. Check the advice, then choose **Next**, **Retry** or **Skip**. Learn at least two pads. The app can flag overlapping outlines, poor or similar motion and similar sounds. Once both pads in a two-pad setup have learned camera profiles, [**Check pair**](eval/ROUND-32.md) starts eight prompts with switches and repeats, even if the guide went well. On a larger kit, a warning can offer the same check for two pads that look alike. **Learn pads** resumes at the first unlearned pad. For a single pad use **Playing → Learn with six taps**. **Forget this surface** clears both profiles and its mic level. Saving or forgetting a guide clears the previous check score. Repeat after moving the camera, changing microphones, adjusting gain or replacing a surface. Older layouts still open. Repeat pre-R11 guides to enable the learned mic floor.
- **[Retry a guide](eval/ROUND-42.md)** if the camera misses your hand. The six progress bars count mic taps. When fewer taps have usable camera motion, the guide shows that count separately. If a retake can’t build a new camera profile, your existing guide stays intact. Check the framing and light, then tap **Retry**.
- **[Use surface audio](eval/ROUND-26.md)** starts off. On [four real tabletop excerpts](eval/ROUND-31.md), turning it on changed the score from 68 to 67 of 160 at 64 frames. Both settings scored 63 at 32 frames, with different errors. After learning two pads, [try both choices on the same strikes](eval/ROUND-36.md). Two or more calibrated mic pads are required. The first 5 ms of an impact can revise an uncertain camera choice when the guides sound distinct. Highly repeatable setups can recover two voices together. Direct contacts, existing visual chords and attacks dominated by the speaker reference retain the camera decision. This adds the capture window and a control queue wait. Quick check and Record honor this switch. The default CLI replay uses vision. Local setups store numerical features. Import clears the profiles and consent.
- **Practice** sets a 30–300 BPM metronome, click volume and optional four-beat count-in. The transport metronome works with the pads too. Use **Quick check** for live scores and **Record → Record camera and mic** for a local playtest. **Connect** controls Mac Sensor Mode and **Send MIDI to other apps**, a virtual CoreMIDI source on channel 10. Select Couch Drums in your DAW. The switch means the virtual endpoint was created. DAW reception is separate.
- **Fast check** in Practice tests the same two pads at playing speed. Play eight taps taking turns, then eight in doubles. The grid shows where each note went. It gives a score only when all eight taps were heard. A good pair check offers it too.
- **Record pair → Record slow and fast taps** saves a [complete test take](eval/OPUS-6.md) on this device, with six guide taps per pad and both fast phrases. Score them all with `couch-drums-eval takes`. [What to record](eval/OPUS-17.md#what-to-record).
- **Pair check** in Practice starts with four alternating taps, then asks for two taps on each pad in turn. Follow **Tap** on the highlighted pad, then rest for two seconds. The list button next to either check’s result opens the per-pad breakdown. A miss means no hit was detected in that prompt window. A wrong result means the first hit triggered another pad or multiple pads. **Relearn** takes you through just that pad’s six taps. Choose **Check again** to repeat the original prompts. Checks stay in memory and save no recording.
- **[Recheck a pair](eval/ROUND-41.md)** after turning on earlier motion or surface audio. With two mic pads, Ensemble and extra wait off, run **Pair check** again. You hear your current setting. With eight single replies and a quiet rest, the results show which choices it fixed or made worse compared with the camera on the same taps. **Done** keeps the setting. You can turn it off in the results.
- **[Scrape check](eval/ROUND-40.md)** in **Settings → Practice** checks two mic pads without recording. Play four light taps, four regular taps, rest, then gently slide a finger across the surface. If you get extra notes during the slide, try the suggested sensitivity and repeat. Both settings listen to the same repeat. Only **Save sensitivity** changes the setup, including its other pads.
- **[Record pair](eval/ROUND-39.md)** in **Settings → Practice** saves eight prompted taps and two seconds of rest. Choose two pads and confirm **Record camera and mic**. The click pauses during the take. The result shows the first correct replies and any extra notes, including those during rest. Standard pair checks and trial repeats still save no recording.
- **[Try earlier motion](eval/ROUND-28.md)** can help when two mic pads keep triggering each other. Use **Table pair** or another two-pad setup with Ensemble, surface audio and extra wait off. Complete a **Pair check** and repeat if offered. The [repeat compares both camera choices on the same eight taps](eval/ROUND-29.md). To offer **Use earlier motion**, the check requires an improvement on both pads with at least three correct taps each. [Repeats and switches](eval/ROUND-35.md) must each improve on the repeat check. Turn it off in the camera bar. Stopping, editing the setup or recording clears it. Saving a sensitivity trial keeps the timing used during that check.
- **[Try surface audio](eval/ROUND-36.md)** can appear after a two-pad check with eight single replies, at least two wrong pads and a clean rest. Repeat to hear the assisted route with its 5 ms capture and processing wait. The app compares it with the camera at each impact. Saving requires two fixes with no spoiled choices, at least three correct taps per pad and a better score than the first check without losing ground on either pad. **Done** leaves it off.
- **[Try a different sensitivity](eval/ROUND-34.md)** in the per-pad results after a completed Quick check or Pair check. If you missed taps or picked up stray hits, the app may offer one repeat at a different mic threshold. Both settings listen to the same repeat. Only the trial plays notes. The previous setting returns automatically. Saving requires an improvement in both the mic comparison and the per-pad results. If the two settings heard a tap more than 5 ms apart, the app asks whether [the notes followed your taps](eval/OPUS-5.md). Choose **Yes, save for all pads** only if they did, or **Try again** to repeat with the same setting. **Done** keeps the previous sensitivity. Saving affects every pad in this setup.
- **Tap tempo** at least twice in Practice, then turn on the metronome. The four numbered lights follow the click clock. Choose **1/4**, **1/8** or **1/16** on the strip to measure timing against that grid. The latest strike is orange, earlier strikes sit left of center and later ones sit right. The history holds 16 strikes. Timing compares input timestamps to the output clock and includes no estimate of speaker travel time. Hide the strip under **Settings → Practice → Show beat guide**.
- The screen stays on during live play, loops, the click and phone pairing.
- Device choices, preview controls, buffer request, volumes, BPM and count-in are local preferences. Detection and pad calibration travel with each setup. Live capture, network pairing, MIDI and audible clicks start off. **Reset to Defaults** stops the session and resets device choices, detection and calibration for the current setup while preserving saved kits, samples and polygons.
- Setups save automatically under Application Support/CouchDrums. In **Setups**, each one has a **…** menu to rename, duplicate, export or delete it. An exported file includes imported audio. **Import a file** makes a new setup. Only share samples you have rights to distribute.

### Mac Sensor Mode

1. Join the same Wi-Fi network and allow Local Network access on both devices. Choose matching setups. To copy custom pads, export the setup on one device and import it on the other.
2. On Mac, open **Settings → Connect → Pair an iPhone**. Keep the QR code private. Starting the receiver stops Mac camera capture.
3. On iPhone, open **Settings → Connect → Scan Mac QR code**. Point the camera at the Mac. If scanning is unavailable, choose **Copy pairing key** on Mac, transfer the 32-character key privately, paste it into the iPhone field and tap **Connect to Mac**.
4. Check for **Paired** on both screens. Until the Mac replies, sound stays on iPhone. A lost heartbeat restores local sound while the phone reconnects. Choose **Play on iPhone** to leave. **Stop receiving** on Mac revokes the invitation. Start a new invitation to pair again.

Bonjour discovers `_couchdrum._udp` endpoints. A fresh 128-bit invitation authenticates the handshake. Each direction then uses its own session key. HMAC-SHA256 covers every hit and control packet, including its sequence number. The Mac rejects unauthenticated, altered, repeated and out-of-order datagrams. Hit metadata is visible to anyone who can observe traffic. No camera frames, audio or custom samples travel over the link. A lost packet loses a hit. The Mac maps zone ID first and instrument second. Keep mixes consistent for the phone’s speaker-bleed estimate.

Run `.build/release/couch-drums-eval sensor-check` for 32 quiet authenticated hits. The [localhost trials](eval/r6/sensor.txt) use Bonjour discovery and a loopback connection to the discovered port. They exclude Wi-Fi, phone capture, phone polling and physical speaker delay. Verify those on a physical iPhone.

## Reading the latency numbers

- **DSP scheduling** measures the first threshold-crossing mic sample timestamp to the first output buffer scheduled with the voice. This includes callback timing, queue wait and any look-ahead. The input-to-output buffer interval starts at the beginning of the mic buffer and can be up to one quantum longer. Neither metric measures physical sound propagation.
- **Mac hardware** uses the active AUHAL device IDs. For each direction we sum `kAudioDevicePropertyLatency` and `kAudioStreamPropertyLatency` on the routed channels, then divide by that device’s sample rate. We read `kAudioDevicePropertySafetyOffset` separately. The input and output [HAL timestamps](https://developer.apple.com/documentation/coreaudio/audiodeviceioproc) already span the scheduling margins. **Estimated round trip = DSP scheduling + input hardware + output hardware**. Adding the safety offsets or the buffers again would double count them. Missing properties suppress the estimate. On iPhone the estimate uses the active AVAudioSession input and output latency reports. Physical iPhone timing remains unverified.
- **Acoustic return** measures the time from a scheduled speaker click to the peak recorded by the mic. This includes hardware, air travel and room response. It calibrates bleed rejection and stays separate from the estimate.

The live waveform badge shows estimated **total** delay on verified mic hits. On the built-in Mac route, the verified [Round 8 trial](eval/r8/audio.txt) measured 3.54 ms median scheduling and 49.69 ms estimated total at 32 frames. Three other 32-frame trials missed or mistimed responses. This does not establish a reliable improvement over [Round 7](eval/ROUND-7.md). Hardware safety margins are already reflected in the callback timestamps. Camera lag and optional surface classification are separate.

## Evaluation

The CLI uses FFmpeg on PATH for movies and external audio. Label extraction also needs Python 3 with NumPy. Keep videos and personal recordings outside Git. The fixture is local and ignored.

```sh
swift build -c release --product couch-drums-eval
bin="$(swift build -c release --show-bin-path)/couch-drums-eval"
"$bin" fixture fixtures/couch-drums.mp4 --split dev --matrix
"$bin" fixture fixtures/couch-drums.mp4 --split validation --model automatic --delay 50
"$bin" fixture fixtures/couch-drums.mp4 --split validation --model flow --delay 50 --no-prediction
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

In fixture and session replay, camera motion supplies the pad choices. The soundtrack supplies onset timing and velocity. On two learned pads the previous onset also limits how far back the tracker can look for a [descending hand](eval/ROUND-31.md). The shared `automatic` tracker compares current and preceding motion with each guided surface. An extra guided voice needs movement in the current frame. Sparse scenes retain geometric tip tracking. Zoned precision divides correctly timed, correctly assigned voices by **all emissions**. Zoned recall divides by **all reference strikes**. Per-zone recall includes misses. Raw onset F1 compares detected times with distinct impact groups.

### Round 13 multi-limb evaluation

For the experimental chord tracker, choose **Mic + camera**, learn at least two separate pads and enable **Settings → Playing → Chords → Ensemble**. Start with Balanced. Try Strict when one motion plays twice or Open when a soft partner disappears. The mode and response are saved per setup. Existing setups keep their original setting.

The [paired report](eval/ROUND-13.md) separates the dense couch video, all 15 indoor controls, five generated rooms and four private excerpts. It compares the archived R11 and R12 engines with both Round 13 modes. [Round 22](eval/ROUND-22.md) adds the current camera scores and two separate rapid exercises. The checked-in scores can be audited without any media. To generate just the new synthetic inputs and replay them, run the following with Python 3.11+, NumPy and Pillow.

```sh
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/r13_synthetic.py
python3 eval/round13.py --parts synthetic
```

### Round 12 camera delay and chords

The [report](eval/ROUND-12.md) includes all 24 chord assignments and a changing-delay replay with a fixed guide. With the local evaluation media, run `python3 eval/round12.py` to compare the R11 squash with the working tree. The Python tests below check the saved tables without media.

### Round 11 continuous evaluation

The [report](eval/ROUND-11.md) covers the 14 disputed demo notes, all gaps after calibration, six separate confirmation takes and the dense couch comparison. To check the saved results without recordings, run the following from the repository root.

```sh
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/round11_summary.py eval/r11
```

### Round 10 indoor evaluation

The [report](eval/ROUND-10.md) covers the visual audit, guide-only screen, frozen network, primary comparison and limits of the dataset. The weights compile into the app. No training downloads are needed. To check the archived comparison without media, install NumPy and Pillow and run the following from the repository root.

```sh
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/round10_summary.py eval/r10
```

The summary regenerates three CSVs and prints performance veto counts. See [reproduction instructions](eval/ROUND-10.md#reproduction) for a fresh build of the historical engines and replay of these now-spent takes.

### Round 9 paired evaluation

The [protocol](eval/ROUND-9-PROTOCOL.md) gives the freeze order, source credits, training recipe, guide rules and scoring matrix. All 38 evaluated recordings are now spent. The checked-in weights are compiled into the shared Swift package. No training downloads are needed to build the apps. To check the archived results without media, run the following commands. The gate returns 1 for the documented performance failures.

```sh
python3 -m unittest discover -s eval -p 'test_*.py'
python3 eval/round9_gate.py eval/r9
```

For the original R9 replay, use a separate checkout of `0822572`. Keep the local fixture and all archive members in their ignored paths. The comparison needs the R7 and R8 commits, SwiftPM, Python 3, FFmpeg and curl. Training also needs NumPy and the guide viewer needs Pillow.

```sh
python3 eval/greatest_hits.py --scenes --fresh
python3 eval/r9_data.py play
shasum -a 256 -c eval/r7/media.sha256 eval/r8/media.sha256 eval/r9/play.sha256
python3 eval/round9.py build/r9/results
python3 eval/round9_summary.py build/r9/results
python3 eval/round9_gate.py build/r9/results
```

After building both apps and the Release CLI, run `python3 eval/check_bundles.py` to verify the Mac signature, simulator SDK, architecture and tracker symbols. To check a real iPhone build without signing it, build with `xcodebuild -project CouchDrums.xcodeproj -scheme CouchDrumsIOS -configuration Release -derivedDataPath build/DerivedDevice -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`, then add `--device-app build/DerivedDevice/Build/Products/Release-iphoneos/CouchDrumsIOS.app`. The [previous release script](scripts/release-check.sh) runs the Round 8 matrix. Use `python3 eval/release.py --round8` or `python3 eval/release.py` for the archived R8 and R7 scores.

### Historical Round 6 experiments

The [Round 6 protocol](eval/ROUND-6-PROTOCOL.md) used 314 training labels and 210 validation strikes from the same performance. Use commit `99762fe` to reproduce the original detector and model. The current `--model round6` comparator runs the former vision algorithm on current microphone crossings. Check the archived Round 6 tables with `python3 eval/round6_release.py`.

The separate real-microphone benchmark downloads nine archive members from [Greatest Hits](https://andrewowens.com/vis/) into ignored storage. See [attribution, source files and label selection](eval/ROUND-6.md#sources-and-reproduction).

```sh
python3 eval/greatest_hits.py
shasum -a 256 -c eval/r6/media.sha256
.build/release/couch-drums-eval greatest-hits build/eval-media/vis-data
```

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

Use commit `ea7def6` to rerun the original Round 5 model, 42 ms retrigger guard and checks. The present `round5` comparator runs the earlier visual decision on the current detector. `python3 eval/round5_summary.py` reads the archived tables. The separate `surfaces` experiment takes no recording as input.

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

Run `./scripts/render.sh` after the Release Mac build with the fixture present. It crops frame 971 to remove the source caption and transforms the original polygons into preview coordinates. The shared SwiftUI views draw `r10-mac-*` and `r10-ios-*` previews under `build/screenshots/`, including Starter, Learn pads, Quick check, results, Record, free play, saved takes and pairing. The example responses and counts are simulated. Add `RENDER_TEXT=large` to draw the iPhone screens at the largest standard text size, as `r10-iosxl-*`. These are offscreen Mac renders. They use an example invitation and an empty placeholder for the secure field. The desktop preview defaults to the [Round 6 timing example](eval/r6/audio.txt). The iPhone layout leaves device timing unavailable.

### Check accuracy and record a playtest

1. Pick **Mic + camera**, choose a layout, draw the outlines and **Go live**. Keep the camera fixed, finish the first-run checks and use **Learn pads**. Repeat Learn pads for pre-R11 setups. Leave Sensor Mode off on the recording device.
2. Choose **Quick check** above the live image or in **Settings → Practice**. Hit the highlighted object once when **Tap** appears. Each pad gets two prompts. The score counts prompts where the first response was the right pad alone. Missed prompts, wrong pads and extra notes are listed beside it. No recording is written. A missed cue can reflect the player's timing too.
3. Choose **Record → Record camera and mic** in the transport for six prompts per pad and 30 seconds of free play. The record-circle icon is in the right column on a landscape phone. Try singles, doubles, simultaneous hand and foot hits, and a few seconds of silence. **Finish** saves early. Keep the app open until the movie finishes exporting.
4. Use **Show in Finder** on Mac or open **Files → On My iPhone → Couch Drums** on iPhone. Look in the **Couch Drums** folder in the app's Documents directory for `Playtest-*.drumsession` or `Pair-*.drumsession`. Keep the whole folder together. It includes private mic and camera data. The app never uploads it.

Open `Review.mov` to inspect the grayscale camera and microphone together. If export is interrupted, the raw files still support replay. The metadata includes the full setup, cue times, suggested labels, event input and output times, levels, the free-play boundary and queue drops. The CLI scores only the prompted portion of new takes. Replace the example path with the saved folder.

```sh
"$bin" session "$HOME/Documents/Couch Drums/Playtest-EXAMPLE.drumsession" --compare --matrix
```

For a repeatable check without hardware, use a new output path. Generated frames and impulses pass through the shared tracker, mixer, recording rings, prompt labeller and replay. This check never opens the mic or camera.

```sh
"$bin" guided-check build/r3/check.drumsession
"$bin" session build/r3/check.drumsession --compare --matrix
"$bin" pair-check build/r39/pair.drumsession --quantum 64
"$bin" session build/r39/pair.drumsession --compare
```

Each folder contains a `session.json` setup, frame and event timeline, `camera.gray` luma frames, `mic.f32` mono PCM, and `speaker.f32` time-aligned output envelope. New recordings also store the peak first difference in `slope.f32` to distinguish sharp taps from bass-heavy returns. Older bundles use the level gate alone. Synthetic bundles mark `speaker.f32` as raw monitor PCM. Float data is little-endian. Replay uses recorded frame arrivals and the detector block size by default. The CLI reports both original scheduled output and recomputed results when available. Suggested labels use a separate microphone peak-rise search within 340 ms of each cue (300 ms for pairs and 270 ms for legacy takes), shortened at fast tempos. Silent prompts are skipped. Review these approximate labels before treating them as reference data.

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

Metal, Acoustic, Electronic and Felt use original procedural percussion in `Sources/DrumDSP/Engine.c`. Each kit has nine voices, three velocity layers and three alternates per layer. The sounds use decaying modal oscillators, filtered noise and inharmonic partials. No third-party samples or recordings are embedded. The original inspiration video and its soundtrack remain with their respective owners.

## Source map

| Path | Responsibility |
| --- | --- |
| `Sources/CouchDrumsCore` | Swift setup models, camera, motion and pose, audio control, MIDI, networking, sessions and evaluation |
| `Sources/DrumDSP` | C onset detector, speaker reference, mixer and HAL callbacks plus AVAudioEngine node blocks |
| `Apps` | Shared SwiftUI controls, platform preview layers and app lifecycle |
| `Sources/DrumsEval` | CLI, FFmpeg adapter and acoustic benchmark |
| `eval` | Overlay extractor, reference labels and measurement reports |
| `Tests/CouchDrumsCoreTests` | DSP, geometry, motion, persistence, packet, session and end-to-end tests |
