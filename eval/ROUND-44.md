# Round 44 · Live MIDI recording

Choose **Go live → Record → Record MIDI only**, play, then choose **Finish MIDI**. The notes save locally while play continues. Use **Show in Finder** on Mac or the share button on iPhone. The file lives in Documents / Couch Drums on Mac and Files / On My iPhone / Couch Drums on iPhone.

Live MIDI uses the current camera and mic settings, including camera-only fallback. It creates a single `.mid` file without storing sound or pictures. It does not open a second input, start a guided playtest, generate a movie or turn on virtual MIDI. **Record camera and mic** still starts the guided playtest when a microphone is connected. **Record pair** has its own consent step. The existing pads-only recorder works offline without device access.

## What goes in the file

- The assigned drum notes, input times and velocities of played strikes, including chords and taps on the live image. Each manual tap enters once. Loop echoes and click sounds stay out.
- The tempo and note assignments at the start of the take. The first strike is tick zero. The file uses General MIDI percussion on channel 10. The rendered kit, imported samples and damping are local playback settings.
- Notes from the moment recording starts up to, but excluding, the instant **Finish MIDI** is pressed. A pre-recording note still waiting for output stays out. A delayed hit from inside the window stays in.

Finish first checks the input clock, including any incomplete 5 ms surface signature. When camera strikes are enabled it also waits for a frame captured at or beyond the cutoff. Once the last eligible surface and camera commands have been submitted, the recorder snapshots the positions of the two output queues. It checks those positions before collecting the final batch of notes. Later play cannot extend the recording or keep moving the queue targets.

If a route stalls for half a second, the app saves the available notes as **Partial MIDI**. Interruptions, queue loss and the existing 50,000-hit or four-hour limit also produce a partial file. No notes means no file. If storage fails, the take stays frozen in memory for **Retry MIDI**. Retry before quitting.

## Generated queue tests

The [offline test](r44/midi_finish.py) runs the Round 43 mixer from `5e4193e` and the current one on the same input. The reference is the entire Round 43 performance filtered by input time. Round 43 had no live MIDI file recorder. The immediate column models a recorder that would stop polling as soon as the user pressed Finish.

| Generated stream | Already delivered at Finish | Retained through final poll | Reference |
| --- | ---: | ---: | ---: |
| Camera and manual | 1 | 3 | 3 |
| Mic chord and camera, 0 ms wait | 5 | 9 | 9 |
| Mic chord and camera, 150 ms wait | 3 | 9 | 9 |
| Surface chord and camera, 0 ms wait | 5 | 9 | 9 |
| Surface chord and camera, 150 ms wait | 3 | 9 | 9 |
| **Total per buffer size** | **17** | **39** | **39** |

At both 64f and 32f, all eligible strikes survived and all outside the recording window were excluded. Stereo samples and deterministic event fields matched the previous engine in all ten [paired runs](r44/generated.csv). The two wall-clock profiling timestamps are omitted. These are deliberately delayed test cases. The wait in this test is a file finalization delay, not a measure of hardware playback latency.

## Default detection and verification

The private tabletop excerpts stayed at **68/160** at 64f and **63/160** at 32f. The separate generated six-pad rooms stayed at **480/573** and **478/573**. Both default replay grids matched all 78 baselines. No real-clip detection gain is claimed.

All 244 Swift tests and 136 Python tests passed. The [live MIDI tests](../Tests/CouchDrumsCoreTests/LiveMIDITests.swift) verify the encoded file, note remapping, delayed chords, simultaneous notes, mixed input, interrupted output and retry. The offscreen app controller wrote only the expected MIDI file, continued live play and preserved a second interrupted take. The compact portrait, landscape and Mac controls were checked offscreen. No speaker probes or live camera sessions were used.

```sh
python3 -B eval/r44/midi_finish.py build/astra44/generated.csv
cmp eval/r44/generated.csv build/astra44/generated.csv
swift test -c release
python3 -B -m unittest discover -s eval -p 'test_*.py'
```
